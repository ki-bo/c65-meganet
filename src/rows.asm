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
g_dth   = $0d3d                 ; drawn: top row, high byte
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
        sta rv_vis              ; rv_vis = visible rows
        ldx gi
        lda g_scr,x             ; scroll position of the gadget (low, high)
        sta rv_scr
        lda g_scrh,x
        sta rv_scr+1
        lda #0                  ; counts and the oldest number start at 0
        sta rv_cnt
        sta rv_cnt+1
        sta rv_lo
        sta rv_lo+1
        lda g_st,x              ; its store
        sta rv_st
        tay
        cpy #$ff                ; no store: nothing is held
        beq ri_max
        lda g_kind,x            ; a text view has a ring, others a row count
        cmp #K_TEXTVIEW
        beq +
        lda st_count,y          ; list / edit area / drop-down: rows held
        sta rv_cnt
        bra ri_max              ; go compute the maximum top row
+       tya                     ; text view: its ring
        tax
        jsr ring_load           ; load the ring record into cr
        sec                     ; rows held = hi - lo
        lda cr_hi
        sbc cr_lo
        sta rv_cnt
        lda cr_hi+1
        sbc cr_lo+1
        sta rv_cnt+1
        lda cr_lo               ; rv_lo = the oldest kept line number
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
        bcs +                   ; held >= visible: keep
        lda #0                  ; fewer than a page: max = 0
        sta rv_max
        sta rv_max+1
+       rts

; rv_setscr: rv_scr, at most rv_max, as gi's top row. Uses A, X.
rv_setscr
        lda rv_max              ; max < scr? (16 bit compare)
        cmp rv_scr
        lda rv_max+1
        sbc rv_scr+1
        bcs +                   ; scr <= max: keep
        lda rv_max              ; else scr = max
        sta rv_scr
        lda rv_max+1
        sta rv_scr+1
+       ldx gi                  ; store it in the gadget
        lda rv_scr              ; g_scr low, high
        sta g_scr,x
        lda rv_scr+1
        sta g_scrh,x
        rts

; rv_row: row rv_r of gi (after rv_info) -> LBUF. Uses A, X, Y.
rv_row
        ldx gi                  ; which gadget kind?
        lda g_kind,x
        cmp #K_TEXTVIEW
        beq +                   ; text view: from its ring
        ldx rv_st               ; list / edit area: from its store
        lda rv_r                ; row number rv_r
        jmp st_get              ; st_get gives LBUF, returns to the caller
+       clc                     ; line number = oldest + row
        lda rv_lo
        adc rv_r
        sta cr_l
        lda rv_lo+1
        adc rv_r+1
        sta cr_l+1
        jmp rv_line             ; rv_line reads it into LBUF

; ---- text views ----------------------------------------------------------------------------
; view_clear: text view or edit area gi empty (drawn whole next time). Uses A, X, Y.
view_clear
        ldx gi                  ; gadget
        lda #0                  ; top row 0, nothing drawn yet
        sta g_scr,x
        sta g_scrh,x
        sta g_dok,x
        ldy g_st,x              ; its store
        cpy #$ff
        beq +                   ; none: done
        sta st_count,y          ; nothing held
        lda g_kind,x
        cmp #K_TEXTVIEW         ; text views also empty their ring
        bne +
        tya                     ; X = the store
        tax
        jmp ring_clear          ; clear its ring and return
+       rts

; dirty2: gadget X to be drawn again at the next quiet moment, the cheap way if nothing
; asked for a whole draw already. Uses A.
dirty2
        lda g_dirty,x           ; already marked: leave it
        bne +
        lda #2                  ; 2 = the cheap redraw may do
        sta g_dirty,x
+       rts                     ; return

; rows_redraw: list or text view gi drawn again after a move, a selection change or new
; rows: the cheap way if it can be (rows_fast), else whole. Uses everything.
rows_redraw
        jsr rows_fast           ; try the cheap redraw; C = 1 if it could not
        bcc +
        rts                     ; done
+       jmp g_redraw            ; too much changed: draw whole

; view_append: append the length-prefixed text at sptr to text view gi, wrapped. A view
; that showed its last line follows (unless GF_TOP); one scrolled up keeps its lines in place. Marks it
; for a redraw (2: the cheap one may do). Uses everything but gi.
view_append
        ldx gi                  ; gadget's store
        lda g_st,x
        cmp #$ff                ; none: nothing shown, nothing to do
        bne +                   ; has one: go on
        rts
+       jsr rv_info             ; rv_info of the view
        lda rv_scr              ; following: scr >= max
        cmp rv_max
        lda rv_scr+1
        sbc rv_max+1
        lda #0                  ; A = 1 if scr >= max (carry from the compare)
        rol
        sta va_fol              ; va_fol = 1: was showing the last line
        ldx gi                  ; GF_TOP: a page read from the top never follows
        lda g_fl,x
        and #GF_TOP
        beq +
        lda #1
        trb va_fol
+
        clc                     ; the top as an absolute line
        lda rv_lo
        adc rv_scr
        sta va_abs
        lda rv_lo+1
        adc rv_scr+1
        sta va_abs+1
        jsr view_cols           ; columns of the view
        sta wcols               ; wrap width
        ldy #0                  ; string at sptr: length byte, then text
        lda (sptr),y
        sta wrem                ; wrem = characters left
        clc                     ; wsrc = the text (sptr + 1)
        lda sptr
        adc #1
        sta wsrc
        lda sptr+1
        adc #0
        sta wsrc+1
        lda wrem                ; empty string: one empty line
        bne va_loop             ; text: wrap it into lines
        lda #0                  ; an empty line
        sta wlen
        jsr va_line             ; add the empty line
        bra va_done             ; done
va_loop jsr wrap_next           ; next piece (wpiece / wlen), wrem decreases
        jsr va_line             ; add it as a line
        lda wrem                ; more text?
        bne va_loop
va_done jsr rv_info             ; new counts: lo may have moved, cnt grew
        lda va_fol              ; was it following?
        beq +                   ; no: keep the same top line
        lda rv_max              ; follow: the last page
        sta rv_scr
        lda rv_max+1
        sta rv_scr+1
        bra ++                  ; to set it
+       sec                     ; stay: the same absolute top, at least the oldest
        lda va_abs
        sbc rv_lo
        sta rv_scr
        lda va_abs+1
        sbc rv_lo+1
        sta rv_scr+1
        bcs ++                  ; still inside: keep
        lda #0                  ; the top line fell off: take the oldest
        sta rv_scr
        sta rv_scr+1
++      jsr rv_setscr           ; limit by max, store in the gadget
        ldx gi
        jmp dirty2              ; redraw soon and return
va_fol  !byte 0                 ; the view was following (1) or not
va_abs  !word 0                 ; absolute number of the top line

; va_line: the piece wpiece / wlen as the newest line of gi's ring. Uses A, X, Y.
va_line
        ldy wlen                ; Y = length of the piece
        cpy #80                 ; LBUF holds 79 characters at most
        bcc +
        ldy #79
+       sty LBUF
        cpy #0                  ; (STY sets no flags)
        beq +
-       dey                     ; copy the text, last character first
        lda (wpiece),y
        sta LBUF+1,y
        tya
        bne -
+       ldx gi                  ; X = the gadget
        lda g_st,x              ; its store
        tax
        jsr ring_load           ; load the ring
        jmp ring_put            ; append LBUF as the newest line and return

; ---- drawing ---------------------------------------------------------------------------------
; Sunken white, the rows (8 pixels each) from 3 pixels in, a scroll bar 11 wide inside the
; right edge: an up box (10 high) at the top, a down box at the bottom, a thumb between.
; A list's selected row is navy with white text.
gd_rows
        lda clip_x0             ; drawn whole? (the clip is R: nothing cut off)
        cmp rx                  ; compare to R's left edge (16 bit)
        bne +
        lda clip_x0+1
        cmp rx+1
        bne +
        lda clip_y0             ; top edge
        cmp ry
        bne +
        sec                     ; clip height = rh?
        lda clip_y1
        sbc ry
        cmp rh
        bne +
        sec                     ; clip width = rw (16 bit)
        lda clip_x1
        sbc rx
        cmp rw
        bne +
        lda clip_x1+1
        sbc rx+1
        cmp rw+1
        bne +
        lda #1                  ; whole: 1
        bra ++
+       lda #0                  ; partly clipped: 0
++      sta gr_whole            ; remember it for rows_mark
        lda #C_BLACK            ; black frame, white inside
        ldx #C_WHITE
        jsr r_frame             ; draw the frame
        jsr r_inset             ; shrink R to the inside
        lda #C_WHITE
        jsr r_fill              ; white fill of the box
        jsr r_save              ; the inner rectangle
        jsr rv_info             ; rows held, scroll position
        jsr r_text              ; the text area
        jsr clip_push           ; clip to it
        jsr clip_to_r           ; nothing visible (C = 1): skip the rows
        bcs gr_bar
        lda #0                  ; screen row 0
        sta v3
-       lda v3                  ; screen row v3
        jsr row_has             ; does it show a row? C = 1
        bcc gr_end              ; no: all rows drawn
        jsr row_draw            ; draw the row
        inc v3                  ; next row
        bra -
gr_end  ldx gi                  ; an edit area: its caret
        lda g_kind,x
        cmp #K_EDIT
        bne gr_bar
        jsr edit_caret          ; draw it
gr_bar  jsr clip_pop            ; back to the whole clip
        jsr r_restore           ; the scroll bar
        jsr sb_draw             ; scroll bar with up, down and thumb
        jsr rows_mark           ; remember what is now drawn
        jmp gd_out              ; done
gr_whole !byte 0                ; 1 = the gadget was drawn whole

; r_text: R = the text area of the inner rectangle R (the scroll bar off). Uses A.
r_text
        sec
        lda rw                  ; R width minus the scroll bar (11 pixels)
        sbc #11
        sta rw                  ; rw -= 11
        bcs +
        dec rw+1
+       rts                     ; return

; row_has: A = screen row -> C = 1 if it shows a row (below rv_vis and rv_cnt); rv_r =
; its row number. Uses A.
row_has
        cmp rv_vis              ; screen row below the visible rows?
        bcs rh_no               ; yes: no row
        clc
        adc rv_scr              ; row number = screen row + top row
        sta rv_r
        lda rv_scr+1
        adc #0
        sta rv_r+1
        lda rv_r                ; rv_r < rv_cnt? (16 bit)
        cmp rv_cnt
        lda rv_r+1
        sbc rv_cnt+1
        bcs rh_no               ; no: past the held rows
        sec                     ; C = 1: it shows a row
        rts
rh_no   clc                     ; C = 0: empty row
        rts

; row_band: R = screen row v3's band across the text area (inner R on the R stack).
; Uses A, X.
row_band
        jsr r_restore_keep      ; R = the inner rectangle (kept on the stack)
        jsr r_text              ; minus the scroll bar
        lda v3                  ; screen row v3 * 8
        asl
        asl
        asl
        clc                     ; y = inner top + row * 8 + 2
        adc ry
        adc #2
        sta ry
        lda #8                  ; band height 8
        sta rh
        rts

; row_draw: screen row v3 (row rv_r, row_has said yes): a list's selection navy, the text. The band
; need not be cleared: the text carries its own background (draw_text paints every pixel of its
; cells), so only the 2 pixels left of the text and the rest of the band right of it are filled,
; first, and then the text replaces the old row in one go. Uses everything but v-registers and gi.
row_draw
        jsr rv_row              ; the row's text into LBUF
        jsr row_band            ; R = its band
        lda ry                  ; text y = band top
        sta ty
        lda #C_BLACK            ; black on white
        sta fgc
        lda #C_WHITE
        sta bgc
        lda #1                  ; plane 0 only: plane 1 is 0 in a text area and stays 0
        sta fplanes
        ldx gi                  ; a list box?
        lda g_kind,x
        cmp #K_LISTBOX
        bne +
        lda #3                  ; a list: both planes (a selection bar may have been here)
        sta fplanes
        lda g_vh,x              ; selected row = g_v of the gadget (16 bit)
        bne +
        lda rv_r+1
        bne +
        lda g_vl,x
        cmp rv_r
        bne +
        lda #C_WHITE            ; white on navy
        sta fgc
        lda #C_NAVY
        sta bgc
+       clc                     ; text x = left edge + 2
        lda rx
        adc #2
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        clc                     ; rd_end = the band's right end
        lda rx
        adc rw
        sta rd_end
        lda rx+1
        adc rw+1
        sta rd_end+1
        lda #2                  ; the 2 pixels left of the text in the band's colour
        sta rw
        lda #0
        sta rw+1
        lda bgc
        jsr r_fill
        lda #<(LBUF+1)          ; sptr = LBUF text (after the length byte)
        sta sptr
        lda #>(LBUF+1)
        sta sptr+1
        lda LBUF                ; tlen = its length
        sta tlen
        lda #0                  ; no text flags
        sta tflags
        jsr mk_conv             ; the server's marks out: tlen = the cells
        lda tlen                ; the text's width: 8 * cells
        jsr dt_x8
        clc                     ; right strip from tx + 8 * length to the band's end
        lda tx
        adc t0
        sta rx
        lda tx+1
        adc t1
        sta rx+1
        sec
        lda rd_end
        sbc rx
        sta rw
        lda rd_end+1
        sbc rx+1
        sta rw+1
        bcc +                   ; the text reaches past the band: no strip
        ora rw
        beq +                   ; nothing left
        lda bgc
        jsr r_fill
+       jsr draw_text           ; draw it: its background is part of the line
        lda #3                  ; both planes again
        sta fplanes
        rts                     ; return
rd_end  !word 0                 ; the band's right end (row_draw)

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
        bcs +                   ; cnt >= scr: go on
        lda #0                  ; (cnt < scr: none)
        sta rm_n
        bra ++
+       bne +                   ; more than 255 rows: use vis
        lda rm_n                ; low byte
        cmp rv_vis
        bcc ++                  ; less than vis: keep
+       lda rv_vis              ; vis
        sta rm_n
++      ldx gi                  ; X = the gadget
        lda #$ff                ; no selected row
        sta rm_sel
        lda g_kind,x            ; only a list box has one
        cmp #K_LISTBOX
        bne +
        lda g_vh,x
        bne +
        lda g_vl,x              ; the selection (low byte)
        sta rm_sel
+       lda gr_whole            ; drawn whole: the state is simply set
        bne rm_set
        lda g_dok,x             ; no valid drawn state: nothing to keep
        beq rm_out
        lda g_dirty,x           ; a redraw waiting?
        bne rm_bad
        lda g_c0,x              ; changed rows waiting?
        cmp #$ff
        bne rm_bad
        lda rm_tl               ; top row same as drawn?
        cmp g_dtl,x
        bne rm_bad
        lda rm_th
        cmp g_dth,x
        bne rm_bad
        lda rm_n                ; rows with text same?
        cmp g_dn,x
        bne rm_bad
        lda rm_sel              ; selection same?
        cmp g_dsel,x
        bne rm_bad
        lda sb_at               ; thumb same?
        cmp g_dtb,x
        bne rm_bad
rm_out  rts                     ; still valid: leave it
rm_bad  lda #0                  ; no longer valid: next redraw whole
        sta g_dok,x
        rts
rm_set  lda rm_tl               ; store the drawn state
        sta g_dtl,x
        lda rm_th
        sta g_dth,x
        lda rm_n
        sta g_dn,x
        lda rm_sel
        sta g_dsel,x
        lda sb_at
        sta g_dtb,x
        lda #$ff                ; no changed rows
        sta g_c0,x
        lda #1                  ; the state is valid
        sta g_dok,x
        rts                     ; return
rm_tl   !byte 0                 ; top as drawn, low byte
rm_th   !byte 0                 ; top as drawn, high byte
rm_n    !byte 0                 ; rows with text
rm_sel  !byte 0                 ; selected row ($FF none)

; rows_chg: list gi's rows A..X changed (for the cheap redraw). Uses A.
rows_chg
        phy                     ; keep Y
        ldy gi                  ; Y = the gadget
        cmp g_c0,y              ; first changed row: the lower of old and A
        bcs +
        sta g_c0,y
+       txa                     ; last changed row: the higher of old and X
        cmp g_c1,y
        bcc +
        sta g_c1,y
+       lda g_c0,y              ; (none before: c0 = $FF, c1 may be stale)
        cmp #$ff
        bne +
        txa
        sta g_c1,y
+       ply                     ; restore Y
        rts                     ; return

; ---- scroll bar -----------------------------------------------------------------------------
; sb_rect: R = the scroll bar of the inner rectangle R. Uses A.
sb_rect
        clc
        lda rx                  ; R's right edge = x + w
        adc rw
        sta rx
        lda rx+1
        adc rw+1
        sta rx+1
        sec
        lda rx                  ; minus 11: the bar's left edge
        sbc #11
        sta rx
        bcs +
        dec rx+1
+       lda #11                 ; bar width 11
        sta rw
        lda #0
        sta rw+1
        rts                     ; return

; sb_draw: the scroll bar in the inner rectangle R (rv_ variables current). R unchanged.
sb_draw
        jsr r_save              ; save the inner rectangle
        jsr sb_rect             ; R = the scroll bar
        jsr r_save              ; save it too
        lda #10                 ; up box
        sta rh
        lda #G_UP               ; up arrow symbol
        jsr sb_box              ; draw the box with the symbol
        jsr r_restore_keep      ; down box
        lda ry                  ; y = top + h - 10
        clc
        adc rh
        sec
        sbc #10
        sta ry
        lda #10                 ; 10 high
        sta rh
        lda #G_DOWN             ; down arrow symbol
        jsr sb_box
        jsr r_restore           ; R = the bar again
        jsr sb_thumb            ; track and thumb
        jmp r_restore           ; restore the inner rectangle and return

; sb_thumb: the track (grey) and the thumb of the scroll bar R; sb_at = the thumb's y in
; the bar ($FF none). Uses everything but R and the v-registers.
sb_thumb
        lda #$ff                ; no thumb drawn yet
        sta sb_at
        jsr r_save              ; keep the bar
        lda ry                  ; track starts below the up box
        clc
        adc #10
        sta ry
        lda rh                  ; height minus both boxes (20)
        sec
        sbc #20
        bcc +                   ; no room: no track
        sta rh
        lda #C_GREY             ; grey track
        jsr r_fill
        jsr r_restore_keep      ; R = the bar
        jsr sb_pos              ; A = thumb y
        bcs +                   ; no thumb: done
        sta sb_at               ; remember where it is
        jsr sb_tbox             ; draw it
+       jmp r_restore           ; back to the bar and return

; sb_tbox: the thumb box at y A in the bar R. R unchanged. Uses everything but v-registers.
sb_tbox
        pha                     ; keep the y
        jsr r_save              ; keep R
        pla                     ; A = y
        clc
        adc ry
        sta ry
        lda #10                 ; box 10 high
        sta rh
        lda #0                  ; no symbol
        jsr sb_box              ; draw it
        jmp r_restore           ; restore R and return

; sb_move: only the thumb of the bar R: if it moved, its old place grey, the new box drawn
; (gi's g_dtb = the thumb as drawn). sb_at = the new place. Uses everything but R and the
; v-registers.
sb_move
        lda #$ff                ; no thumb known yet
        sta sb_at
        jsr sb_pos              ; new thumb place
        bcs +                   ; none
        sta sb_at
+       ldx gi                  ; X = the gadget
        lda sb_at
        cmp g_dtb,x             ; unchanged since the last draw?
        beq sm_out              ; yes: nothing to do
        lda g_dtb,x             ; the old place: track grey
        cmp #$ff
        beq +                   ; none was drawn
        jsr r_save
        ldx gi                  ; X = the gadget again
        lda g_dtb,x             ; old thumb y
        clc
        adc ry
        sta ry
        lda #10                 ; 10 high
        sta rh
        lda #C_GREY
        jsr r_fill              ; grey over the old box
        jsr r_restore
+       lda sb_at               ; new place
        cmp #$ff
        beq sm_out              ; none: done
        jmp sb_tbox             ; draw the new box and return
sm_out  rts
sb_at   !byte $ff               ; the thumb's y in the bar as drawn ($FF none)

; sb_pos: the thumb's y in the bar R (from its top): A = 10 + scr * track / max, C = 1 if
; there is no thumb (no more than a page, or no room). sb_trk = track. Uses A, X, Y, t0-t2.
sb_pos
        lda rv_max
        ora rv_max+1
        beq sp_no
        lda rh                  ; track = h - 30
        sec                     ; h - 30 = the track length
        sbc #30
        bcc sp_no               ; no room: no thumb
        sta sb_trk              ; sb_trk = track length
        lda rv_max              ; sb_m = rv_max, sb_s = rv_scr (to be scaled)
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
+       lda sb_m                ; max at least 1
        bne +
        inc sb_m
+       lda sb_s                ; scr at most max
        cmp sb_m
        bcc +
        lda sb_m
+       ldx sb_trk              ; X = track
        jsr mul8                ; A * track
        ldx sb_m                ; X = scaled max
        jsr div16_8             ; / max: A = position in the track
        clc                     ; plus the up box (10)
        adc #10
        clc                     ; C = 0: there is a thumb
        rts                     ; return
sp_no   sec                     ; C = 1: no thumb
        rts
sb_trk  !byte 0                 ; track length
sb_m    !word 0                 ; scaled max
sb_s    !word 0                 ; scaled scr

; ---- input -----------------------------------------------------------------------------------
; rows_click: a press on list, view or edit area gi (R = its rectangle): the scroll bar's
; arrows (held: repeat), the track above or below the thumb (a page), the thumb (dragged),
; or a row.
rows_click
        jsr r_inset             ; R = the inner rectangle
        jsr rv_info             ; rows held, scroll position
        sec                     ; on the scroll bar? (x >= right - 11)
        lda rx
        adc rw
        sta u0
        lda rx+1
        adc rw+1
        sta u1                  ; u1:u0 = right edge + 1
        sec
        lda u0                  ; minus 12: the bar's left edge - 1
        sbc #12
        sta u0
        bcs +
        dec u1
+       lda mouse_x             ; mouse x >= bar's left edge?
        cmp u0
        lda mouse_x+1
        sbc u1
        lbcc rc_row             ; left of the bar: a row
        lda mouse_y             ; y in the bar
        sec
        sbc ry
        sta u2                  ; u2 = y relative to the bar's top
        cmp #10                 ; in the up box?
        bcc rc_up
        lda rh                  ; bar height - 10: the down box starts here
        sec
        sbc #10
        cmp u2
        bcc rc_down             ; in the down box
        beq rc_down             ; (also the last pixel row)
        jsr sb_rect             ; R = the bar
        jsr sb_pos              ; A = thumb y
        bcs rc_none             ; no thumb: the track does nothing
        sta u3                  ; u3 = thumb y
        lda u2                  ; press y vs thumb y
        cmp u3
        bcc rc_pgup             ; above the thumb: page up
        sec
        sbc u3                  ; offset inside the thumb
        cmp #10                 ; past the box (10): below it
        bcs rc_pgdn
        sta sb_grab             ; on the thumb: dragged from here
        lda mouse_y             ; the pointer's y at the start
        sta sb_ly
        lda gi                  ; the gadget
        sta sb_g
        lda #3                  ; mode 3: dragging
        sta sb_mode
rc_none rts                     ; return
rc_pgdn lda rv_vis              ; page down: +visible rows
        bra rc_by
rc_pgup lda rv_vis              ; page up
        neg                     ; negative
        bra rc_by
rc_down lda #2                  ; down arrow: mode 2
        bra +
rc_up   lda #1                  ; up arrow: mode 1
+       sta sb_mode             ; an arrow: held, it repeats
        lda gi                  ; the gadget being held
        sta sb_g
        clc                     ; the next repeat after KB_DELAY frames
        lda frames
        adc #KB_DELAY
        sta sb_t
        lda sb_mode             ; up: -1, down: +1
        cmp #1
        beq +
        lda #1
        bra rc_by
+       lda #$ff                ; -1 for up
        ; fall through
; rc_by: scroll gi by A rows (signed), kept in 0..max, drawn. Uses everything.
rc_by
        sta u3                  ; u3 = the step (signed)
        jsr rv_info
        clc                     ; scr += step (16 bit, the step sign-extended)
        lda rv_scr
        adc u3
        sta rv_scr
        lda u3
        and #$80                ; sign of the step
        beq +
        lda #$ff                ; high byte of the step: $FF if negative
+       adc rv_scr+1            ; add with the carry of the low byte
        sta rv_scr+1
        bpl +                   ; below 0 (never above 32767)
        lda #0                  ; below 0: top row 0
        sta rv_scr
        sta rv_scr+1
+       jsr rv_setscr           ; limit by max and store
        jmp rows_redraw         ; redraw and return
rc_row  ldx gi                  ; a row (lists only): row = top + (y - inner y - 2) / 8
        lda g_kind,x
        cmp #K_EDIT             ; an edit area?
        lbeq edit_click
        cmp #K_TEXTVIEW         ; a text view: a link?
        beq view_click
        cmp #K_LISTBOX          ; list box?
        beq +
        rts                     ; other kinds: nothing
+       lda mouse_y             ; pointer y - inner top - 2
        sec
        sbc ry
        sec
        sbc #2
        bcs +
        lda #0                  ; above the first row: row 0
+       lsr                     ; divide by 8
        lsr
        lsr
        clc                     ; plus the top row
        adc g_scr,x
        ldy g_st,x              ; row number past the rows held: nothing
        cpy #$ff
        beq +
        cmp st_count,y          ; row < rows held?
        bcc ++
+       rts
++      jmp list_row_click      ; select it

; view_click: a press on text view gi's text (R = the inner rectangle, rv_ current). On a link's
; cell it sends SELECT with line * 128 + cell, as the server counts them: the line from the first
; of the last 128 lines (the server keeps the view's lines as sent; our lines are the same while
; it wraps them, as it does where it puts links), the cell without the marks. Elsewhere nothing.
; Uses everything.
view_click
        lda mouse_y             ; screen row = (y - inner top - 2) / 8
        sec
        sbc ry
        sec
        sbc #2
        lbcc vk_out
        lsr
        lsr
        lsr
        jsr row_has             ; a line there? rv_r = its row
        lbcc vk_out
        sec                     ; cell = (x - inner left - 2) / 8
        lda mouse_x
        sbc rx
        sta u0
        lda mouse_x+1
        sbc rx+1
        sta u1
        sec
        lda u0
        sbc #2
        sta u0
        lda u1
        sbc #0
        lbcc vk_out              ; left of the text
        lsr
        ror u0
        lsr
        ror u0
        lsr
        ror u0
        tax                     ; (flags from the high part)
        lbne vk_out             ; far right: no cell
        jsr rv_row              ; the line into LBUF
        ldx #0                  ; X = characters read, Y = cells, u2 = inside a link
        ldy #0
        stx u2
vk_lp   cpx LBUF                ; past the end: no link
        beq vk_out
        inx
        lda LBUF,x
        jsr mk_is
        bcc vk_chr
        cmp #$02                ; link on
        bne +
        sta u2
+       cmp #$82                ; link off
        bne vk_lp
        lda #0
        sta u2
        bra vk_lp
vk_chr  cpy u0                  ; the cell pressed?
        beq +
        iny
        bra vk_lp
+       lda u2                  ; not a link's: nothing
        beq vk_out
        clc                     ; u4:u3 = the newest line + 1 - 128 (absolute), at least 0
        lda rv_lo
        adc rv_cnt
        sta u3
        lda rv_lo+1
        adc rv_cnt+1
        sta u4
        sec
        lda u3
        sbc #128
        sta u3
        lda u4
        sbc #0
        sta u4
        bcs +
        lda #0
        sta u3
        sta u4
+       clc                     ; the line's index = its absolute number - u4:u3
        lda rv_lo
        adc rv_r
        sta u5
        lda rv_lo+1
        adc rv_r+1
        sta u6
        sec
        lda u5
        sbc u3
        sta u5
        lda u6
        sbc u4
        bcc vk_out              ; older than the last 128 lines: the server cannot tell
        lda u5                  ; value = index * 128 + cell
        lsr
        sta u1
        lda #0
        ror
        ora u0
        sta u0
        jmp net_select_u        ; SELECT
vk_out  rts

sb_g    !byte $ff               ; scroll bar held: gadget
sb_mode !byte 0                 ; 0 none, 1 up arrow, 2 down arrow, 3 thumb
sb_t    !byte 0                 ; arrows: frame of the next repeat
sb_grab !byte 0                 ; thumb: y of the press inside it

; sb_tick: from the main loop: a held arrow repeats, a held thumb follows the pointer.
sb_tick
        lda sb_mode             ; nothing held?
        bne +
        rts
+       lda mouse_btn           ; mouse button 1 still down?
        and #1
        bne +
        lda #0                  ; let go
        sta sb_mode
        rts
+       lda sb_g                ; the held gadget
        sta gi
        ldx gi
        lda g_win,x             ; still in a window?
        cmp #$ff
        bne +
        lda #0                  ; the gadget went
        sta sb_mode
        rts
+       lda sb_mode             ; thumb: follow the pointer
        cmp #3
        beq st_drag
        lda frames              ; arrow: time for the next repeat?
        cmp sb_t
        beq +
        rts
+       clc                     ; next repeat KB_RATE frames later
        adc #KB_RATE
        sta sb_t
        lda sb_mode             ; up: -1, down: +1
        cmp #1
        beq +
        lda #1
        jmp rc_by               ; scroll and return
+       lda #$ff
        jmp rc_by
st_drag lda mouse_y             ; the same y as last time: nothing
        cmp sb_ly
        bne +
        rts
+       sta sb_ly               ; remember the y
        jsr g_rect              ; R = the gadget
        jsr r_inset
        jsr rv_info
        jsr sb_rect
        lda rh                  ; track = h - 30
        sec
        sbc #30
        beq sd_out              ; no track: nothing
        bcs +
sd_out  rts
+       sta sb_trk              ; sb_trk = track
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
sd_0    lda #0                  ; above the track: 0
+       cmp sb_trk              ; at most the track
        bcc +
        lda sb_trk
+       ldx rv_max              ; scr = pos * max / track (pos * max: 24 bits)
        ldy rv_max+1
        jsr mul8_16
        ldx sb_trk
        jsr div24_8
        jsr rv_setscr           ; limit and store
        jmp rows_redraw         ; redraw and return
sb_ly   !byte $ff               ; the last pointer y while dragging

; mul8_16: A * Y:X -> m24 (3 bytes). Uses A, X, Y, t0-t2.
mul8_16
        sta m8                  ; m8 = A, m8h = Y (the factor, low and high)
        sty m8h
        jsr mul8                ; A * lo
        lda t0
        sta m24                 ; m24 = result
        lda t1
        sta m24+1
        lda #0                  ; high byte 0
        sta m24+2
        lda m8
        ldx m8h
        jsr mul8                ; A * hi, << 8
        clc                     ; add to m24
        lda m24+1
        adc t0
        sta m24+1
        lda m24+2
        adc t1
        sta m24+2
        rts
m8      !byte 0                 ; factor
m8h     !byte 0                 ; factor high byte
m24     !byte 0, 0, 0           ; 24 bit product / dividend

; div24_8: m24 / X -> rv_scr (16 bits; the quotient fits). Uses A, Y.
div24_8
        stx m8                  ; m8 = the divisor
        lda #0                  ; remainder A = 0
        ldy #24                 ; 24 bits
-       asl m24                 ; next dividend bit into the remainder
        rol m24+1
        rol m24+2
        rol
        bcs +                   ; (9-bit remainder)
        cmp m8                  ; remainder >= divisor?
        bcc ++
+       sbc m8
        inc m24                 ; quotient bit 1 in m24 (low)
++      dey                     ; next bit
        bne -
        lda m24                 ; the quotient
        sta rv_scr
        lda m24+1
        sta rv_scr+1
        rts

; view_key: A = key for text view gi: UP / DOWN a row, PGUP / PGDN a page, HOME / CLR the
; first / last row. C = 1 if used.
view_key
        sta u2                  ; u2 = key
        jsr rv_info             ; rows held, scroll position
        lda u2
        cmp #K_UP               ; UP: one row back
        bne +
        lda #$ff
        bra vk_by
+       cmp #K_DOWN             ; DOWN: one row on
        bne +
        lda #1
        bra vk_by
+       cmp #K_PGUP             ; PGUP: a page back
        bne +
        lda rv_vis
        neg
        bra vk_by
+       cmp #K_PGDN             ; PGDN: a page on
        bne +
        lda rv_vis
        bra vk_by
+       cmp #K_HOME             ; HOME: the first row
        bne +
        lda #0
        sta rv_scr              ; scr = 0
        sta rv_scr+1
        bra vk_set
+       cmp #K_CLR              ; CLR: the last row
        bne vk_no               ; other key: not used
        lda #$ff                ; scr = $FFFF, limited to max below
        sta rv_scr
        sta rv_scr+1
vk_set  jsr rv_setscr           ; limit by max and store
        jsr rows_redraw         ; redraw
        sec                     ; C = 1: key used
        rts
vk_by   jsr rc_by               ; scroll by A rows
        sec                     ; C = 1: key used
        rts
vk_no   clc                     ; C = 0: not used
        rts

; ---- the cheap redraw ------------------------------------------------------------------------
; rows_fast: redraw list or text view gi by moving the rows that stay (a DMA copy) and
; drawing only the others, the thumb and a changed selection. Only for a gadget wholly on
; the screen in the top window, nothing over it (no menu, no toast), a valid drawn state
; and a move of less than a page. C = 1 if done, C = 0: draw it whole. Uses everything.
rows_fast
        lda rows_whole          ; (a desk-check switch: every redraw whole)
        lbne rf_no              ; switched to whole draws only: no cheap way
        ldx gi                  ; X = the gadget
        lda g_dok,x             ; no valid drawn state: whole
        lbeq rf_no
        lda g_dirty,x           ; a whole draw asked for
        cmp #1
        lbeq rf_no
        lda g_kind,x            ; only list boxes and text views
        cmp #K_LISTBOX
        beq +
        cmp #K_TEXTVIEW
        lbne rf_no
+       lda menu_open           ; a menu open (bit 7 set)? then whole
        lbpl rf_no
        jsr g_rect              ; wi = its window: shown, on top
        ldx wi
        lda w_done,x            ; window drawn completely?
        lbeq rf_no
        ldx zcount              ; the window stack
        lbeq rf_no
        lda zlist-1,x           ; top window of the stack?
        cmp wi
        lbne rf_no
        lda ry                  ; on the screen, below the bar?
        cmp #MENU_H
        bcc rf_no
        clc                     ; bottom edge = y + h
        adc rh
        bcs rf_no               ; wrapped: off screen
        cmp #SCR_H+1            ; beyond the screen's last line
        bcs rf_no
        ldx toast_t             ; a toast up: not where it may be
        bne +
        ldx toast_t+1
        beq ++
+       cmp #SCR_H-18           ; then not where it may be (bottom 18 lines)
        bcs rf_no
++      clc                     ; right edge = x + w
        lda rx
        adc rw
        tax
        lda rx+1
        adc rw+1
        cpx #<(SCR_W+1)         ; beyond the screen's width?
        sbc #>(SCR_W+1)
        bcs rf_no
        jsr r_inset             ; R = the inner rectangle
        jsr r_save              ; the inner rectangle
        jsr rv_info             ; rows held, scroll position
        ldx gi                  ; d = new top - drawn top (rows; signed)
        clc
        lda rv_lo               ; new top (absolute) = lo + scr
        adc rv_scr
        sta rf_top
        lda rv_lo+1
        adc rv_scr+1
        sta rf_top+1
        sec                     ; difference to the drawn top (16 bit)
        lda rf_top
        sbc g_dtl,x
        sta rf_d
        lda rf_top+1
        sbc g_dth,x
        beq rf_pos              ; 0..255
        cmp #$ff
        bne rf_out              ; a page or more
        lda rf_d                ; -1..-256
        neg                     ; d negative: |d|
        beq rf_out              ; no move: whole
        cmp #16                 ; (the copy's line offset d * 8 is a signed byte)
        bcs rf_out              ; too far for the copy
        cmp rv_vis              ; less than a page: go
        bcc rf_go
        bra rf_out              ; a page or more
rf_pos  lda rf_d                ; d >= 0
        cmp #16
        bcs rf_out
        cmp rv_vis
        bcc rf_go
rf_out  jsr r_restore           ; back to the saved rectangle
rf_no   clc                     ; C = 0: draw it whole
        rts
rf_go   jsr rf_plan             ; plan which rows to draw
        jsr rf_copy             ; move the kept rows by DMA
        jsr clip_push           ; the rows marked
        jsr clip_full
        jsr r_restore_keep
        jsr r_text
        jsr clip_to_r
        lda #0                  ; row 0
        sta v3
-       ldx v3                  ; needed?
        lda rf_need,x
        beq +
        jsr rf_row              ; draw it
+       inc v3                  ; next screen row
        lda v3
        cmp rv_vis
        bcc -
        jsr clip_pop            ; back to the old clip
        jsr clip_push           ; the thumb, if it moved
        jsr clip_full
        jsr r_restore_keep
        jsr sb_rect
        jsr sb_move
        jsr clip_pop
        jsr r_restore           ; back to the inner rectangle
        lda #1                  ; the drawn state is now exactly right
        sta gr_whole
        jsr rows_mark           ; remember it
        sec                     ; C = 1: done
        rts

; rf_plan: which screen rows to draw (rf_need), after a move by rf_d rows (|d| < vis).
; Kept: the rows whose text the copy brings into place (lo..hi-1: they had text before and
; have it now). A row outside that is drawn if it has text now or had text before. A list adds the rows of
; the old and the new selection and its changed rows. Uses A, X, Y.
rf_plan
        ldx gi                  ; X = the gadget
        lda g_dn,x
        sta rf_on               ; rows with text before
        ldx #0                  ; newn = rows with text now
        lda #0
        sta rf_nn
-       txa
        jsr row_has             ; does screen row X show a row?
        bcc +
        inx                     ; next row
        bra -
+       stx rf_nn             
        lda #0                  ; kept rows start at 0 unless d < 0
        sta rf_klo
        lda rf_d                ; kept: d >= 0: 0 .. on - d; d < 0: -d .. on - d (at most vis)
        bmi +                   ; d < 0
        lda rf_on
        sec
        sbc rf_d
        bcs ++
        lda #0
        bra ++
+       neg                     ; -d
        sta rf_klo              ; klo = -d
        clc
        adc rf_on
++      cmp rv_vis              ; khi limit: at most the visible rows
        bcc +
        lda rv_vis
+       cmp rf_nn               ; and only rows that still have text
        bcc +
        lda rf_nn
+       cmp rf_klo              ; and at least klo
        bcs +
        lda rf_klo
+       sta rf_khi            
        ldy #0                  ; each row
rp_row  lda #0                  ; row not needed yet
        sta rf_need,y
        cpy rf_klo              ; below the kept range: maybe draw
        bcc rp_out
        cpy rf_khi              ; inside the kept range: leave
        bcc rp_next             ; kept
rp_out  cpy rf_nn               ; text now
        bcc rp_yes              ; has text now: draw
        cpy rf_on               ; or text before (the copy wrote only kept rows)
        bcs rp_next
rp_yes  lda #1                  ; needed
        sta rf_need,y
rp_next iny                     ; next row
        cpy rv_vis
        bcc rp_row
        ldx gi                  ; a list: selection and changed rows
        lda g_kind,x
        cmp #K_LISTBOX
        bne rp_done
        lda g_dsel,x            ; the old selection: its plane-1 bar stayed (row s - old top),
        cmp #$ff                ; its plane-0 bar moved with the copy (row s - new top)
        beq +                   ; none selected before
        sec                     ; the old selection's screen row (old top)
        sbc g_dtl,x
        jsr rf_mark
        lda g_dsel,x            ; ... and (new top)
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
        cmp #$ff                ; none
        beq rp_done
        sta rf_c                ; rf_c = the first changed row
-       lda rf_c                ; mark each changed row (screen row = row - top)
        sec
        sbc rf_top
        jsr rf_mark
        lda rf_c
        cmp g_c1,x              ; up to the last
        bcs rp_done
        inc rf_c                ; next
        bra -
rp_done rts                     ; return
rf_c    !byte 0                 ; loop counter of changed rows

; rf_mark: screen row A (may be out of range: then nothing) to be drawn. Keeps X, Y.
rf_mark
        cmp rv_vis              ; outside the visible rows: nothing
        bcs +
        phx                     ; keep X
        tax                     ; X = the screen row
        lda #1                  ; mark it
        sta rf_need,x
        plx                     ; restore X
+       rts                     ; return

; rf_copy: move the text area's rows by rf_d (d > 0: up) if any stay. Plane 0 only: in
; the white text area of a list or text view only black (0) and white (1) occur, so plane
; 1 is 0 there, except under a list's navy selection, whose rows rf_plan draws again.
; Uses everything but the v-registers.
rf_copy
        lda rf_d                ; no move: nothing to copy
        beq +
        lda rf_khi              ; no kept rows: nothing to copy
        cmp rf_klo
        beq +
        jsr r_restore_keep      ; text area: x .. x + w - 11, rows from y + 2
        lda rx
        sta bl_x0               ; bl_x0 = left edge
        lda rx+1
        sta bl_x0+1
        clc
        lda rx                  ; bl_x1 = x + w
        adc rw
        sta bl_x1
        lda rx+1
        adc rw+1
        sta bl_x1+1
        sec                     ; minus the scroll bar (11)
        lda bl_x1
        sbc #11
        sta bl_x1
        bcs ++
        dec bl_x1+1
++      lda rf_klo              ; destination: the kept rows klo .. khi - 1
        asl                     ; times 8 lines
        asl
        asl
        clc
        adc ry                  ; plus y and 2
        adc #2
        sta bl_y                ; bl_y = first line
        lda rf_khi              ; height = (khi - klo) * 8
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
        sta bl_s                ; bl_s = the source shift in lines (signed)
        jmp blit_v              ; the vertical block copy, then return
+       rts                     ; return

; rf_row: screen row v3: its text if it has one (row_draw: its background comes with it, so
; the old row turns into the new one in one go), else the band white (a text view: plane 0 only,
; see rf_copy; a list both planes, its selection may have been there).
rf_row
        lda v3                  ; screen row
        jsr row_has             ; does it show a row?
        lbcs row_draw
        jsr row_band            ; R = the row's band
        ldx gi
        lda g_kind,x            ; a text view: only plane 0
        cmp #K_TEXTVIEW
        bne +
        lda #1                  ; plane 0 only
        sta fplanes
+       lda #C_WHITE            ; band white
        jsr r_fill
        lda #3                  ; both planes again
        sta fplanes
        rts                     ; return

rows_whole !byte 0              ; 1: every redraw is whole (switch for tests)
rf_top  !word 0                 ; the new top row, absolute
rf_d    !byte 0                 ; rows moved (signed)
rf_on   !byte 0                 ; rows with text before
rf_nn   !byte 0                 ; and now
rf_klo  !byte 0                 ; rows kept by the copy
rf_khi  !byte 0                 ; last kept row + 1
