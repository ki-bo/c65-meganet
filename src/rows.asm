; -----------------------------------------------------------------------------
; Rows gadgets (list boxes, text views, edit areas): drawing, scrolling, and the cheap
; redraw of what changed.
; Positions are 16-bit (a text view may hold thousands of lines); lists and edit areas
; keep their high byte 0. g_scr / g_scrh = the top row, counted from the oldest kept.
; Drawn state (lists and text views): what the screen shows since the last draw, so a
; redraw can move the rows that stay with a DMA copy and draw only the new ones.
; -----------------------------------------------------------------------------

; per gadget (GMAX bytes each), in bank 0 outside the program (see mem.asm); gad_new sets
; g_scrh, g_dok and g_c0, the others are read only while g_dok = 1
g_scrh  = $0c80                 ; top row, high byte
g_dok   = $0cbf                 ; 1: the drawn state below is valid
g_dtl   = $0cfe                 ; drawn: the top row, absolute (lo + scr)
g_dth   = $0d3d
g_dn    = $0d7c                 ; drawn: rows with text
g_dsel  = $0dbb                 ; drawn: the selected list row ($FF none); up to $0DF9
g_c0    = $0f06                 ; list rows changed since (first, last; $FF none)
g_c1    = $0f45
g_dtb   = $0f84                 ; drawn: the thumb's y in the bar ($FF none); up to $0FC2

rv_st   !byte 0                 ; rv_info: store ($FF none)
rv_vis  !byte 0                 ; visible rows
rv_cnt  !word 0                 ; rows held
rv_lo   !word 0                 ; absolute number of row 0 (text views)
rv_scr  !word 0                 ; top row
rv_max  !word 0                 ; highest top row
rv_r    !word 0                 ; a row (rv_row)

; rv_info: gadget gi -> the rv_ variables (a text view's ring loaded). Uses A, X, Y.
rv_info
        jsr rows_vis
        sta rv_vis
        ldx gi
        lda g_scr,x
        sta rv_scr
        lda g_scrh,x
        sta rv_scr+1
        lda #0
        sta rv_cnt
        sta rv_cnt+1
        sta rv_lo
        sta rv_lo+1
        lda g_st,x
        sta rv_st
        tay
        cpy #$ff
        beq ri_max
        lda g_kind,x
        cmp #K_TEXTVIEW
        beq +
        lda st_count,y
        sta rv_cnt
        bra ri_max
+       tya
        tax
        jsr ring_load
        sec
        lda cr_hi
        sbc cr_lo
        sta rv_cnt
        lda cr_hi+1
        sbc cr_lo+1
        sta rv_cnt+1
        lda cr_lo
        sta rv_lo
        lda cr_lo+1
        sta rv_lo+1
ri_max  sec                     ; max = cnt - vis, at least 0
        lda rv_cnt
        sbc rv_vis
        sta rv_max
        lda rv_cnt+1
        sbc #0
        sta rv_max+1
        bcs +
        lda #0
        sta rv_max
        sta rv_max+1
+       rts

; rv_setscr: rv_scr, at most rv_max, as gi's top row. Uses A, X.
rv_setscr
        lda rv_max
        cmp rv_scr
        lda rv_max+1
        sbc rv_scr+1
        bcs +
        lda rv_max
        sta rv_scr
        lda rv_max+1
        sta rv_scr+1
+       ldx gi
        lda rv_scr
        sta g_scr,x
        lda rv_scr+1
        sta g_scrh,x
        rts

; rv_row: row rv_r of gi (after rv_info) -> LBUF. Uses A, X, Y.
rv_row
        ldx gi
        lda g_kind,x
        cmp #K_TEXTVIEW
        beq +
        ldx rv_st
        lda rv_r
        jmp st_get
+       clc
        lda rv_lo
        adc rv_r
        sta cr_l
        lda rv_lo+1
        adc rv_r+1
        sta cr_l+1
        jmp rv_line

; ---- text views ----------------------------------------------------------------------------
; view_clear: text view or edit area gi empty (drawn whole next time). Uses A, X, Y.
view_clear
        ldx gi
        lda #0
        sta g_scr,x
        sta g_scrh,x
        sta g_dok,x
        ldy g_st,x
        cpy #$ff
        beq +
        sta st_count,y
        lda g_kind,x
        cmp #K_TEXTVIEW
        bne +
        tya
        tax
        jmp ring_clear
+       rts

; dirty2: gadget X to be drawn again at the next quiet moment, the cheap way if nothing
; asked for a whole draw already. Uses A.
dirty2
        lda g_dirty,x
        bne +
        lda #2
        sta g_dirty,x
+       rts

; rows_redraw: list or text view gi drawn again after a move, a selection change or new
; rows: the cheap way if it can be (rows_fast), else whole. Uses everything.
rows_redraw
        jsr rows_fast
        bcc +
        rts
+       jmp g_redraw

; view_append: append the length-prefixed text at sptr to text view gi, wrapped. A view
; that showed its last line follows; one scrolled up keeps its lines in place. Marks it
; for a redraw (2: the cheap one may do). Uses everything but gi.
view_append
        ldx gi
        lda g_st,x
        cmp #$ff
        bne +
        rts
+       jsr rv_info
        lda rv_scr              ; following: scr >= max
        cmp rv_max
        lda rv_scr+1
        sbc rv_max+1
        lda #0
        rol
        sta va_fol
        clc                     ; the top as an absolute line
        lda rv_lo
        adc rv_scr
        sta va_abs
        lda rv_lo+1
        adc rv_scr+1
        sta va_abs+1
        jsr view_cols
        sta wcols
        ldy #0
        lda (sptr),y
        sta wrem
        clc
        lda sptr
        adc #1
        sta wsrc
        lda sptr+1
        adc #0
        sta wsrc+1
        lda wrem
        bne va_loop
        lda #0                  ; an empty line
        sta wlen
        jsr va_line
        bra va_done
va_loop jsr wrap_next
        jsr va_line
        lda wrem
        bne va_loop
va_done jsr rv_info
        lda va_fol
        beq +
        lda rv_max              ; follow: the last page
        sta rv_scr
        lda rv_max+1
        sta rv_scr+1
        bra ++
+       sec                     ; stay: the same absolute top, at least the oldest
        lda va_abs
        sbc rv_lo
        sta rv_scr
        lda va_abs+1
        sbc rv_lo+1
        sta rv_scr+1
        bcs ++
        lda #0
        sta rv_scr
        sta rv_scr+1
++      jsr rv_setscr
        ldx gi
        jmp dirty2
va_fol  !byte 0
va_abs  !word 0

; va_line: the piece wpiece / wlen as the newest line of gi's ring. Uses A, X, Y.
va_line
        ldy wlen
        cpy #80
        bcc +
        ldy #79
+       sty LBUF
        cpy #0                  ; (STY sets no flags)
        beq +
-       dey
        lda (wpiece),y
        sta LBUF+1,y
        tya
        bne -
+       ldx gi
        lda g_st,x
        tax
        jsr ring_load
        jmp ring_put

; ---- drawing ---------------------------------------------------------------------------------
; Sunken white, the rows (8 pixels each) from 3 pixels in, a scroll bar 11 wide inside the
; right edge: an up box (10 high) at the top, a down box at the bottom, a thumb between.
; A list's selected row is navy with white text.
gd_rows
        lda clip_x0             ; drawn whole? (the clip is R: nothing cut off)
        cmp rx
        bne +
        lda clip_x0+1
        cmp rx+1
        bne +
        lda clip_y0
        cmp ry
        bne +
        sec
        lda clip_y1
        sbc ry
        cmp rh
        bne +
        sec
        lda clip_x1
        sbc rx
        cmp rw
        bne +
        lda clip_x1+1
        sbc rx+1
        cmp rw+1
        bne +
        lda #1
        bra ++
+       lda #0
++      sta gr_whole
        lda #C_BLACK
        ldx #C_WHITE
        jsr r_frame
        jsr r_inset
        lda #C_WHITE
        jsr r_fill
        jsr r_save              ; the inner rectangle
        jsr rv_info
        jsr r_text              ; the text area
        jsr clip_push
        jsr clip_to_r
        bcs gr_bar
        lda #0
        sta v3
-       lda v3
        jsr row_has
        bcc gr_end
        jsr row_draw
        inc v3
        bra -
gr_end  ldx gi                  ; an edit area: its caret
        lda g_kind,x
        cmp #K_EDIT
        bne gr_bar
        jsr edit_caret
gr_bar  jsr clip_pop
        jsr r_restore           ; the scroll bar
        jsr sb_draw
        jsr rows_mark
        jmp gd_out
gr_whole !byte 0

; r_text: R = the text area of the inner rectangle R (the scroll bar off). Uses A.
r_text
        sec
        lda rw
        sbc #11
        sta rw
        bcs +
        dec rw+1
+       rts

; row_has: A = screen row -> C = 1 if it shows a row (below rv_vis and rv_cnt); rv_r =
; its row number. Uses A.
row_has
        cmp rv_vis
        bcs rh_no
        clc
        adc rv_scr
        sta rv_r
        lda rv_scr+1
        adc #0
        sta rv_r+1
        lda rv_r
        cmp rv_cnt
        lda rv_r+1
        sbc rv_cnt+1
        bcs rh_no
        sec
        rts
rh_no   clc
        rts

; row_band: R = screen row v3's band across the text area (inner R on the R stack).
; Uses A, X.
row_band
        jsr r_restore_keep
        jsr r_text
        lda v3
        asl
        asl
        asl
        clc
        adc ry
        adc #2
        sta ry
        lda #8
        sta rh
        rts

; row_draw: screen row v3 (row rv_r, row_has said yes): a list's selection navy, the text.
; The band must be white already. Uses everything but v-registers and gi.
row_draw
        jsr rv_row
        jsr row_band
        lda ry
        sta ty
        lda #C_BLACK
        sta fgc
        lda #C_WHITE
        sta bgc
        ldx gi
        lda g_kind,x
        cmp #K_LISTBOX
        bne +
        lda g_vh,x
        bne +
        lda rv_r+1
        bne +
        lda g_vl,x
        cmp rv_r
        bne +
        lda #C_NAVY
        jsr r_fill
        lda #C_WHITE
        sta fgc
        lda #C_NAVY
        sta bgc
+       clc
        lda rx
        adc #2
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        lda #<(LBUF+1)
        sta sptr
        lda #>(LBUF+1)
        sta sptr+1
        lda LBUF
        sta tlen
        lda #0
        sta tflags
        lda bgc                 ; black on white: plane 1 is 0 there and stays 0
        cmp #C_WHITE
        bne +
        lda #1
        sta fplanes
+       jsr draw_text
        lda #3
        sta fplanes
        rts

; rows_mark: after a draw of gi (rv_ variables current, sb_at = the thumb as drawn): the
; drawn state. A whole draw sets it. A draw that was cut off (another window, a toast) keeps
; it only while it still describes the screen: nothing waiting, the same top, rows, selection
; and thumb; else it is no longer valid and the next redraw is whole. Uses A, X.
rows_mark
        clc                     ; what was just drawn: the top (absolute), rows, selection
        lda rv_lo
        adc rv_scr
        sta rm_tl
        lda rv_lo+1
        adc rv_scr+1
        sta rm_th
        sec                     ; rows with text: cnt - scr, at most vis
        lda rv_cnt
        sbc rv_scr
        sta rm_n
        lda rv_cnt+1
        sbc rv_scr+1
        bcs +
        lda #0                  ; (cnt < scr: none)
        sta rm_n
        bra ++
+       bne +
        lda rm_n
        cmp rv_vis
        bcc ++
+       lda rv_vis
        sta rm_n
++      ldx gi
        lda #$ff
        sta rm_sel
        lda g_kind,x
        cmp #K_LISTBOX
        bne +
        lda g_vh,x
        bne +
        lda g_vl,x
        sta rm_sel
+       lda gr_whole
        bne rm_set
        lda g_dok,x
        beq rm_out
        lda g_dirty,x
        bne rm_bad
        lda g_c0,x
        cmp #$ff
        bne rm_bad
        lda rm_tl
        cmp g_dtl,x
        bne rm_bad
        lda rm_th
        cmp g_dth,x
        bne rm_bad
        lda rm_n
        cmp g_dn,x
        bne rm_bad
        lda rm_sel
        cmp g_dsel,x
        bne rm_bad
        lda sb_at
        cmp g_dtb,x
        bne rm_bad
rm_out  rts
rm_bad  lda #0
        sta g_dok,x
        rts
rm_set  lda rm_tl
        sta g_dtl,x
        lda rm_th
        sta g_dth,x
        lda rm_n
        sta g_dn,x
        lda rm_sel
        sta g_dsel,x
        lda sb_at
        sta g_dtb,x
        lda #$ff
        sta g_c0,x
        lda #1
        sta g_dok,x
        rts
rm_tl   !byte 0
rm_th   !byte 0
rm_n    !byte 0
rm_sel  !byte 0

; rows_chg: list gi's rows A..X changed (for the cheap redraw). Uses A.
rows_chg
        phy
        ldy gi
        cmp g_c0,y
        bcs +
        sta g_c0,y
+       txa
        cmp g_c1,y
        bcc +
        sta g_c1,y
+       lda g_c0,y              ; (none before: c0 = $FF, c1 may be stale)
        cmp #$ff
        bne +
        txa
        sta g_c1,y
+       ply
        rts

; ---- scroll bar -----------------------------------------------------------------------------
; sb_rect: R = the scroll bar of the inner rectangle R. Uses A.
sb_rect
        clc
        lda rx
        adc rw
        sta rx
        lda rx+1
        adc rw+1
        sta rx+1
        sec
        lda rx
        sbc #11
        sta rx
        bcs +
        dec rx+1
+       lda #11
        sta rw
        lda #0
        sta rw+1
        rts

; sb_draw: the scroll bar in the inner rectangle R (rv_ variables current). R unchanged.
sb_draw
        jsr r_save
        jsr sb_rect
        jsr r_save
        lda #10                 ; up box
        sta rh
        lda #G_UP
        jsr sb_box
        jsr r_restore_keep      ; down box
        lda ry
        clc
        adc rh
        sec
        sbc #10
        sta ry
        lda #10
        sta rh
        lda #G_DOWN
        jsr sb_box
        jsr r_restore
        jsr sb_thumb
        jmp r_restore

; sb_thumb: the track (grey) and the thumb of the scroll bar R; sb_at = the thumb's y in
; the bar ($FF none). Uses everything but R and the v-registers.
sb_thumb
        lda #$ff
        sta sb_at
        jsr r_save
        lda ry
        clc
        adc #10
        sta ry
        lda rh
        sec
        sbc #20
        bcc +
        sta rh
        lda #C_GREY
        jsr r_fill
        jsr r_restore_keep
        jsr sb_pos
        bcs +
        sta sb_at
        jsr sb_tbox
+       jmp r_restore

; sb_tbox: the thumb box at y A in the bar R. R unchanged. Uses everything but v-registers.
sb_tbox
        pha
        jsr r_save
        pla
        clc
        adc ry
        sta ry
        lda #10
        sta rh
        lda #0
        jsr sb_box
        jmp r_restore

; sb_move: only the thumb of the bar R: if it moved, its old place grey, the new box drawn
; (gi's g_dtb = the thumb as drawn). sb_at = the new place. Uses everything but R and the
; v-registers.
sb_move
        lda #$ff
        sta sb_at
        jsr sb_pos
        bcs +
        sta sb_at
+       ldx gi
        lda sb_at
        cmp g_dtb,x
        beq sm_out
        lda g_dtb,x             ; the old place: track grey
        cmp #$ff
        beq +
        jsr r_save
        ldx gi
        lda g_dtb,x
        clc
        adc ry
        sta ry
        lda #10
        sta rh
        lda #C_GREY
        jsr r_fill
        jsr r_restore
+       lda sb_at
        cmp #$ff
        beq sm_out
        jmp sb_tbox
sm_out  rts
sb_at   !byte $ff

; sb_pos: the thumb's y in the bar R (from its top): A = 10 + scr * track / max, C = 1 if
; there is no thumb (no more than a page, or no room). sb_trk = track. Uses A, X, Y, t0-t2.
sb_pos
        lda rv_max
        ora rv_max+1
        beq sp_no
        lda rh                  ; track = h - 30
        sec
        sbc #30
        bcc sp_no
        sta sb_trk
        lda rv_max
        sta sb_m
        lda rv_max+1
        sta sb_m+1
        lda rv_scr
        sta sb_s
        lda rv_scr+1
        sta sb_s+1
-       lda sb_m+1              ; both scaled below 256
        beq +
        lsr sb_m+1
        ror sb_m
        lsr sb_s+1
        ror sb_s
        bra -
+       lda sb_m
        bne +
        inc sb_m
+       lda sb_s
        cmp sb_m
        bcc +
        lda sb_m
+       ldx sb_trk
        jsr mul8
        ldx sb_m
        jsr div16_8
        clc
        adc #10
        clc
        rts
sp_no   sec
        rts
sb_trk  !byte 0
sb_m    !word 0
sb_s    !word 0

; ---- input -----------------------------------------------------------------------------------
; rows_click: a press on list, view or edit area gi (R = its rectangle): the scroll bar's
; arrows (held: repeat), the track above or below the thumb (a page), the thumb (dragged),
; or a row.
rows_click
        jsr r_inset
        jsr rv_info
        sec                     ; on the scroll bar? (x >= right - 11)
        lda rx
        adc rw
        sta u0
        lda rx+1
        adc rw+1
        sta u1                  ; u1:u0 = right edge + 1
        sec
        lda u0
        sbc #12
        sta u0
        bcs +
        dec u1
+       lda mouse_x
        cmp u0
        lda mouse_x+1
        sbc u1
        lbcc rc_row
        lda mouse_y             ; y in the bar
        sec
        sbc ry
        sta u2
        cmp #10
        bcc rc_up
        lda rh
        sec
        sbc #10
        cmp u2
        bcc rc_down
        beq rc_down
        jsr sb_rect
        jsr sb_pos
        bcs rc_none             ; no thumb: the track does nothing
        sta u3
        lda u2
        cmp u3
        bcc rc_pgup
        sec
        sbc u3
        cmp #10
        bcs rc_pgdn
        sta sb_grab             ; on the thumb: dragged from here
        lda mouse_y
        sta sb_ly
        lda gi
        sta sb_g
        lda #3
        sta sb_mode
rc_none rts
rc_pgdn lda rv_vis
        bra rc_by
rc_pgup lda rv_vis
        neg
        bra rc_by
rc_down lda #2
        bra +
rc_up   lda #1
+       sta sb_mode             ; an arrow: held, it repeats
        lda gi
        sta sb_g
        clc
        lda frames
        adc #KB_DELAY
        sta sb_t
        lda sb_mode
        cmp #1
        beq +
        lda #1
        bra rc_by
+       lda #$ff
        ; fall through
; rc_by: scroll gi by A rows (signed), kept in 0..max, drawn. Uses everything.
rc_by
        sta u3
        jsr rv_info
        clc
        lda rv_scr
        adc u3
        sta rv_scr
        lda u3
        and #$80
        beq +
        lda #$ff
+       adc rv_scr+1
        sta rv_scr+1
        bpl +                   ; below 0 (never above 32767)
        lda #0
        sta rv_scr
        sta rv_scr+1
+       jsr rv_setscr
        jmp rows_redraw
rc_row  ldx gi                  ; a row (lists only): row = top + (y - inner y - 2) / 8
        lda g_kind,x
        cmp #K_EDIT
        bne +
        jmp edit_click
+       cmp #K_LISTBOX
        beq +
        rts
+       lda mouse_y
        sec
        sbc ry
        sec
        sbc #2
        bcs +
        lda #0
+       lsr
        lsr
        lsr
        clc
        adc g_scr,x
        ldy g_st,x
        cpy #$ff
        beq +
        cmp st_count,y
        bcc ++
+       rts
++      jmp list_row_click

sb_g    !byte $ff               ; scroll bar held: gadget
sb_mode !byte 0                 ; 0 none, 1 up arrow, 2 down arrow, 3 thumb
sb_t    !byte 0                 ; arrows: frame of the next repeat
sb_grab !byte 0                 ; thumb: y of the press inside it

; sb_tick: from the main loop: a held arrow repeats, a held thumb follows the pointer.
sb_tick
        lda sb_mode
        bne +
        rts
+       lda mouse_btn
        and #1
        bne +
        lda #0                  ; let go
        sta sb_mode
        rts
+       lda sb_g
        sta gi
        ldx gi
        lda g_win,x
        cmp #$ff
        bne +
        lda #0                  ; the gadget went
        sta sb_mode
        rts
+       lda sb_mode
        cmp #3
        beq st_drag
        lda frames
        cmp sb_t
        beq +
        rts
+       clc
        adc #KB_RATE
        sta sb_t
        lda sb_mode
        cmp #1
        beq +
        lda #1
        jmp rc_by
+       lda #$ff
        jmp rc_by
st_drag lda mouse_y             ; the same y as last time: nothing
        cmp sb_ly
        bne +
        rts
+       sta sb_ly
        jsr g_rect
        jsr r_inset
        jsr rv_info
        jsr sb_rect
        lda rh                  ; track = h - 30
        sec
        sbc #30
        beq sd_out
        bcs +
sd_out  rts
+       sta sb_trk
        lda mouse_y             ; thumb y from the track's top = y - ry - 10 - grab
        sec
        sbc ry
        bcc sd_0
        sec
        sbc #10
        bcc sd_0
        sec
        sbc sb_grab
        bcs +
sd_0    lda #0
+       cmp sb_trk
        bcc +
        lda sb_trk
+       ldx rv_max              ; scr = pos * max / track (pos * max: 24 bits)
        ldy rv_max+1
        jsr mul8_16
        ldx sb_trk
        jsr div24_8
        jsr rv_setscr
        jmp rows_redraw
sb_ly   !byte $ff

; mul8_16: A * Y:X -> m24 (3 bytes). Uses A, X, Y, t0-t2.
mul8_16
        sta m8
        sty m8h
        jsr mul8                ; A * lo
        lda t0
        sta m24
        lda t1
        sta m24+1
        lda #0
        sta m24+2
        lda m8
        ldx m8h
        jsr mul8                ; A * hi, << 8
        clc
        lda m24+1
        adc t0
        sta m24+1
        lda m24+2
        adc t1
        sta m24+2
        rts
m8      !byte 0
m8h     !byte 0
m24     !byte 0, 0, 0

; div24_8: m24 / X -> rv_scr (16 bits; the quotient fits). Uses A, Y.
div24_8
        stx m8
        lda #0
        ldy #24
-       asl m24
        rol m24+1
        rol m24+2
        rol
        bcs +                   ; (9-bit remainder)
        cmp m8
        bcc ++
+       sbc m8
        inc m24
++      dey
        bne -
        lda m24
        sta rv_scr
        lda m24+1
        sta rv_scr+1
        rts

; view_key: A = key for text view gi: UP / DOWN a row, PGUP / PGDN a page, HOME / CLR the
; first / last row. C = 1 if used.
view_key
        sta u2
        jsr rv_info
        lda u2
        cmp #K_UP
        bne +
        lda #$ff
        bra vk_by
+       cmp #K_DOWN
        bne +
        lda #1
        bra vk_by
+       cmp #K_PGUP
        bne +
        lda rv_vis
        neg
        bra vk_by
+       cmp #K_PGDN
        bne +
        lda rv_vis
        bra vk_by
+       cmp #K_HOME
        bne +
        lda #0
        sta rv_scr
        sta rv_scr+1
        bra vk_set
+       cmp #K_CLR
        bne vk_no
        lda #$ff
        sta rv_scr
        sta rv_scr+1
vk_set  jsr rv_setscr
        jsr rows_redraw
        sec
        rts
vk_by   jsr rc_by
        sec
        rts
vk_no   clc
        rts

; ---- the cheap redraw ------------------------------------------------------------------------
; rows_fast: redraw list or text view gi by moving the rows that stay (a DMA copy) and
; drawing only the others, the thumb and a changed selection. Only for a gadget wholly on
; the screen in the top window, nothing over it (no menu, no toast), a valid drawn state
; and a move of less than a page. C = 1 if done, C = 0: draw it whole. Uses everything.
rows_fast
        lda rows_whole          ; (a desk-check switch: every redraw whole)
        lbne rf_no
        ldx gi
        lda g_dok,x
        lbeq rf_no
        lda g_dirty,x           ; a whole draw asked for
        cmp #1
        lbeq rf_no
        lda g_kind,x
        cmp #K_LISTBOX
        beq +
        cmp #K_TEXTVIEW
        lbne rf_no
+       lda menu_open
        lbpl rf_no
        jsr g_rect              ; wi = its window: shown, on top
        ldx wi
        lda w_done,x
        lbeq rf_no
        ldx zcount
        lbeq rf_no
        lda zlist-1,x
        cmp wi
        lbne rf_no
        lda ry                  ; on the screen, below the bar?
        cmp #MENU_H
        bcc rf_no
        clc
        adc rh
        bcs rf_no
        cmp #SCR_H+1
        bcs rf_no
        ldx toast_t             ; a toast up: not where it may be
        bne +
        ldx toast_t+1
        beq ++
+       cmp #SCR_H-18
        bcs rf_no
++      clc
        lda rx
        adc rw
        tax
        lda rx+1
        adc rw+1
        cpx #<(SCR_W+1)
        sbc #>(SCR_W+1)
        bcs rf_no
        jsr r_inset
        jsr r_save              ; the inner rectangle
        jsr rv_info
        ldx gi                  ; d = new top - drawn top (rows; signed)
        clc
        lda rv_lo
        adc rv_scr
        sta rf_top
        lda rv_lo+1
        adc rv_scr+1
        sta rf_top+1
        sec
        lda rf_top
        sbc g_dtl,x
        sta rf_d
        lda rf_top+1
        sbc g_dth,x
        beq rf_pos              ; 0..255
        cmp #$ff
        bne rf_out              ; a page or more
        lda rf_d                ; -1..-256
        neg
        beq rf_out
        cmp rv_vis
        bcc rf_go
        bra rf_out
rf_pos  lda rf_d
        cmp rv_vis
        bcc rf_go
rf_out  jsr r_restore
rf_no   clc
        rts
rf_go   jsr rf_plan
        jsr rf_copy
        jsr clip_push           ; the rows marked
        jsr clip_full
        jsr r_restore_keep
        jsr r_text
        jsr clip_to_r
        lda #0
        sta v3
-       ldx v3
        lda rf_need,x
        beq +
        jsr rf_row
+       inc v3
        lda v3
        cmp rv_vis
        bcc -
        jsr clip_pop
        jsr clip_push           ; the thumb, if it moved
        jsr clip_full
        jsr r_restore_keep
        jsr sb_rect
        jsr sb_move
        jsr clip_pop
        jsr r_restore
        lda #1
        sta gr_whole
        jsr rows_mark
        sec
        rts

; rf_plan: which screen rows to draw (rf_need), after a move by rf_d rows (|d| < vis).
; Kept: the rows whose text the copy brings into place (lo..hi-1: they had text before and
; have it now). A row outside that is drawn if it has text now or had text before. A list adds the rows of
; the old and the new selection and its changed rows. Uses A, X, Y.
rf_plan
        ldx gi
        lda g_dn,x
        sta rf_on               ; rows with text before
        ldx #0                  ; newn = rows with text now
        lda #0
        sta rf_nn
-       txa
        jsr row_has
        bcc +
        inx
        bra -
+       stx rf_nn
        lda #0
        sta rf_klo
        lda rf_d                ; kept: d >= 0: 0 .. on - d; d < 0: -d .. on - d (at most vis)
        bmi +
        lda rf_on
        sec
        sbc rf_d
        bcs ++
        lda #0
        bra ++
+       neg
        sta rf_klo
        clc
        adc rf_on
++      cmp rv_vis
        bcc +
        lda rv_vis
+       cmp rf_nn               ; and only rows that still have text
        bcc +
        lda rf_nn
+       cmp rf_klo
        bcs +
        lda rf_klo
+       sta rf_khi
        ldy #0                  ; each row
rp_row  lda #0
        sta rf_need,y
        cpy rf_klo
        bcc rp_out
        cpy rf_khi
        bcc rp_next             ; kept
rp_out  cpy rf_nn               ; text now
        bcc rp_yes
        cpy rf_on               ; or text before (the copy wrote only kept rows)
        bcs rp_next
rp_yes  lda #1
        sta rf_need,y
rp_next iny
        cpy rv_vis
        bcc rp_row
        ldx gi                  ; a list: selection and changed rows
        lda g_kind,x
        cmp #K_LISTBOX
        bne rp_done
        lda g_dsel,x            ; the old selection: its plane-1 bar stayed (row s - old top),
        cmp #$ff                ; its plane-0 bar moved with the copy (row s - new top)
        beq +
        sec
        sbc g_dtl,x
        jsr rf_mark
        lda g_dsel,x
        sec
        sbc rf_top
        jsr rf_mark
+       lda g_vh,x              ; the new selection
        bne +
        lda g_vl,x
        sec
        sbc rf_top
        jsr rf_mark
+       lda g_c0,x              ; rows changed
        cmp #$ff
        beq rp_done
        sta rf_c
-       lda rf_c
        sec
        sbc rf_top
        jsr rf_mark
        lda rf_c
        cmp g_c1,x
        bcs rp_done
        inc rf_c
        bra -
rp_done rts
rf_c    !byte 0

; rf_mark: screen row A (may be out of range: then nothing) to be drawn. Keeps X, Y.
rf_mark
        cmp rv_vis
        bcs +
        phx
        tax
        lda #1
        sta rf_need,x
        plx
+       rts

; rf_copy: move the text area's rows by rf_d (d > 0: up) if any stay. Plane 0 only: in
; the white text area of a list or text view only black (0) and white (1) occur, so plane
; 1 is 0 there, except under a list's navy selection, whose rows rf_plan draws again.
; Uses everything but the v-registers.
rf_copy
        lda rf_d
        beq +
        lda rf_khi
        cmp rf_klo
        beq +
        jsr r_restore_keep      ; text area: x .. x + w - 11, rows from y + 2
        lda rx
        sta bl_x0
        lda rx+1
        sta bl_x0+1
        clc
        lda rx
        adc rw
        sta bl_x1
        lda rx+1
        adc rw+1
        sta bl_x1+1
        sec
        lda bl_x1
        sbc #11
        sta bl_x1
        bcs ++
        dec bl_x1+1
++      lda rf_klo              ; destination: the kept rows klo .. khi - 1
        asl
        asl
        asl
        clc
        adc ry
        adc #2
        sta bl_y
        lda rf_khi
        sec
        sbc rf_klo
        asl
        asl
        asl
        sta bl_h
        lda rf_d                ; from d rows further down (d < 0: up)
        asl
        asl
        asl
        sta bl_s
        jmp blit_v
+       rts

; rf_row: screen row v3: its band white (a text view: plane 0 only, see rf_copy; a list
; both planes, its selection may have been there), then its text if it has one.
rf_row
        jsr row_band
        ldx gi
        lda g_kind,x
        cmp #K_TEXTVIEW
        bne +
        lda #1
        sta fplanes
+       lda #C_WHITE
        jsr r_fill
        lda #3
        sta fplanes
        lda v3
        jsr row_has
        bcc +
        jmp row_draw
+       rts

rows_whole !byte 0
rf_top  !word 0                 ; the new top row, absolute
rf_d    !byte 0                 ; rows moved (signed)
rf_on   !byte 0                 ; rows with text before
rf_nn   !byte 0                 ; and now
rf_klo  !byte 0                 ; rows kept by the copy
rf_khi  !byte 0
rf_need !fill 32, 0
