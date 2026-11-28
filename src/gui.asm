; -----------------------------------------------------------------------------
; Windows and gadgets: tables, drawing in z-order, mouse and keyboard handling.
; Window ids $01-$EF are the server's, $F0-$FF the client's own (handled by
; app_click / app_key / app_select instead of being sent to the server).
; Window frame as the protocol counts it: the client area (w x h) at (x + 4, y + 14),
; outer size (w + 8) x (h + 18): a 1-pixel bevel, grey, a navy title bar at
; (x + 3, y + 3), w + 2 wide and 10 high.
; Text buffers are length-prefixed (byte 0 = length, then the characters).
; -----------------------------------------------------------------------------

WMAX    = 8
GMAX    = 63

; gadget kinds and flags (protocol values)
K_LABEL    = 1
K_BUTTON   = 2
K_TEXTBOX  = 3
K_PASSWORD = 4
K_LISTBOX  = 5
K_CHECKBOX = 6
K_RADIO    = 7
K_TEXTVIEW = 8
K_PROGRESS = 9
K_IMAGE    = 10
K_GROUP    = 11
K_DROPDOWN = 12
K_EDIT     = 13

GF_DEFAULT  = $01
GF_DISABLED = $02
GF_CENTRE   = $10
GF_BOLD     = $40
GF_LONG     = $80
WF_CLOSE    = $01
WF_MODAL    = $02

; window table (slot 0-7)
w_used  = $c000
w_id    = $c008
w_xl    = $c010
w_xh    = $c018
w_y     = $c020
w_wl    = $c028
w_wh    = $c030
w_h     = $c038
w_fl    = $c040
w_done  = $c048
zlist   = $c050                 ; slots bottom to top
zcount  = $c058
w_title = $c100                 ; slot n at w_title + n * 64 (length-prefixed, 63 at most)
; gadget table (0-62); g_win = $FF: free
g_win   = $c300
g_id    = $c340
g_kind  = $c380
g_xl    = $c3c0
g_xh    = $c400
g_y     = $c440
g_wl    = $c480
g_wh    = $c4c0
g_h     = $c500
g_fl    = $c540
g_vl    = $c580                 ; value (check box state ...)
g_vh    = $c5c0
g_scr   = $c600                 ; text box: first character shown
g_car   = $c640                 ; text box: caret position

; parameters of win_new / gad_new
p_id    !byte 0
p_x     !word 0
p_y     !byte 0
p_w     !word 0
p_h     !byte 0
p_fl    !byte 0
p_kind  !byte 0

focus_g !byte $ff               ; gadget with the keyboard focus, $FF none
press_g !byte $ff               ; button held down with the mouse, $FF none
mouse_was !byte 0               ; buttons seen last time (main side)

stars   !fill 128, '*'

; gui_init: empty tables. Uses A, X.
gui_init
        ldx #WMAX-1
        lda #0
-       sta w_used,x
        dex
        bpl -
        sta zcount
        ldx #GMAX-1
        lda #$ff
-       sta g_win,x
        dex
        bpl -
        sta focus_g
        sta press_g
        rts

; ---- tables ------------------------------------------------------------------------
; win_find: A = window id -> X = slot, C = 1 if found. Uses A, X.
win_find
        ldx #WMAX-1
-       ldy w_used,x
        beq +
        cmp w_id,x
        beq ++
+       dex
        bpl -
        clc
        rts
++      sec
        rts

; win_new: a window from p_id, p_x, p_y, p_w, p_h, p_fl (a window with the same id is
; replaced: its gadgets go). X = slot, C = 1 if no slot is free. Not shown yet.
; Uses A, X, Y.
win_new
        lda p_id
        jsr win_find
        bcc +
        stx wi
        jsr win_unlink          ; the old one off the screen list, its gadgets freed
        ldx wi
        bra wn_set
+       ldx #0
-       lda w_used,x
        beq wn_set
        inx
        cpx #WMAX
        bne -
        sec
        rts
wn_set  lda #1
        sta w_used,x
        lda #0
        sta w_done,x
        lda p_id
        sta w_id,x
        lda p_x
        sta w_xl,x
        lda p_x+1
        sta w_xh,x
        lda p_y
        sta w_y,x
        lda p_w
        sta w_wl,x
        lda p_w+1
        sta w_wh,x
        lda p_h
        sta w_h,x
        lda p_fl
        sta w_fl,x
        stx wi
        jsr w_title_ptr         ; empty title
        lda #0
        tay
        sta (gptr),y
        ldx wi
        clc
        rts

; w_title_ptr: wi -> gptr = its title buffer. Uses A.
w_title_ptr
        lda wi
        lsr
        lsr
        clc
        adc #>w_title
        sta gptr+1
        lda wi
        and #3
        lsr
        ror
        ror
        sta gptr                ; (slot & 3) * 64
        rts

; win_unlink: take slot wi off the z-list and free its gadgets (focus and press too).
; The table entry stays used. Uses A, X, Y.
win_unlink
        ldx #0                  ; z-list without wi
        ldy #0
-       cpx zcount
        beq +
        lda zlist,x
        inx
        cmp wi
        beq -
        sta zlist,y
        iny
        bra -
+       sty zcount
        ldx #GMAX-1
-       lda g_win,x
        cmp wi
        bne +
        jsr gad_free
+       dex
        bpl -
        rts

; gad_free: free gadget X (its store, the focus and press on it). Keeps X. Uses A, Y.
gad_free
        lda #$ff
        sta g_win,x
        cpx focus_g
        bne +
        sta focus_g
+       cpx press_g
        bne +
        sta press_g
+       lda #0
        sta g_dirty,x
        jmp st_free

; win_hide: take window wi off the screen but keep it (and its gadgets). Uses everything.
win_hide
        jsr w_rect
        jsr r_save
        jsr win_unz
        ldx wi
        lda #0
        sta w_done,x
        jsr r_restore
        jmp redraw_r

; win_unz: window wi off the z-list. Uses A, X, Y.
win_unz
        ldx #0                  ; z-list without wi
        ldy #0
-       cpx zcount
        beq +
        lda zlist,x
        inx
        cmp wi
        beq -
        sta zlist,y
        iny
        bra -
+       sty zcount
        rts

; gad_new: a gadget in slot wi from p_id, p_kind, p_x, p_y, p_w, p_h, p_fl, empty text,
; value 0. X = gadget index (also in gi), C = 1 if none is free. Uses A, X, Y.
gad_new
        ldx #0
-       lda g_win,x
        cmp #$ff
        beq +
        inx
        cpx #GMAX
        bne -
        sec
        rts
+       lda wi
        sta g_win,x
        lda p_id
        sta g_id,x
        lda p_kind
        sta g_kind,x
        lda p_x
        sta g_xl,x
        lda p_x+1
        sta g_xh,x
        lda p_y
        sta g_y,x
        lda p_w
        sta g_wl,x
        lda p_w+1
        sta g_wh,x
        lda p_h
        sta g_h,x
        lda p_fl
        sta g_fl,x
        lda #0
        sta g_vl,x
        sta g_vh,x
        sta g_scr,x
        sta g_car,x
        sta g_dirty,x
        sta g_scrh,x
        sta g_dok,x
        lda #$ff
        sta g_st,x
        sta g_c0,x
        stx gi
        jsr g_buf
        lda #0
        tay
        sta (gptr),y
        ldx gi
        clc
        rts

; gad_find: slot wi, A = gadget id -> X = gadget index, C = 1 if found. Uses A, X.
gad_find
        sta u7
        ldx #GMAX-1
-       lda g_win,x
        cmp wi
        bne +
        lda g_id,x
        cmp u7
        beq ++
+       dex
        bpl -
        clc
        rts
++      sec
        rts

; g_buf: gi -> gptr = its text buffer (GTEXT + gi * 128). Uses A.
g_buf
        lda gi
        lsr
        pha
        lda #0
        ror
        sta gptr
        pla
        clc
        adc #>GTEXT
        sta gptr+1
        rts

; set_ps: copy the length-prefixed string at sptr to gptr, at most A characters.
; Uses A, Y, u6.
set_ps
        sta u6
        ldy #0
        lda (sptr),y
        cmp u6
        bcc +
        lda u6
+       sta (gptr),y
        tay
        beq +
-       lda (sptr),y
        sta (gptr),y
        dey
        bne -
+       rts

; ---- geometry --------------------------------------------------------------------------
; w_rect: wi -> R = the window's outer rectangle. Uses A, X.
w_rect
        ldx wi
        lda w_xl,x
        sta rx
        lda w_xh,x
        sta rx+1
        lda w_y,x
        sta ry
        clc
        lda w_wl,x
        adc #8
        sta rw
        lda w_wh,x
        adc #0
        sta rw+1
        lda w_h,x
        clc
        adc #18
        sta rh
        rts

; w_org: wi -> ax, ay = the client area's origin. Uses A, X.
w_org
        ldx wi
        clc
        lda w_xl,x
        adc #4
        sta ax
        lda w_xh,x
        adc #0
        sta ax+1
        lda w_y,x
        clc
        adc #14
        sta ay
        rts

; g_rect: gi -> wi = its window, ax/ay, R = the gadget's screen rectangle. Uses A, X.
g_rect
        ldx gi
        lda g_win,x
        sta wi
        jsr w_org
        ldx gi
        clc
        lda ax
        adc g_xl,x
        sta rx
        lda ax+1
        adc g_xh,x
        sta rx+1
        lda ay
        clc
        adc g_y,x
        sta ry
        lda g_wl,x
        sta rw
        lda g_wh,x
        sta rw+1
        lda g_h,x
        sta rh
        rts

; in_r: is the mouse (mouse_x, mouse_y) inside R? C = 1 yes. Uses A.
in_r
        lda mouse_x
        cmp rx
        lda mouse_x+1
        sbc rx+1
        bcc in_no               ; left of R
        clc
        lda rx
        adc rw
        sta u6
        lda rx+1
        adc rw+1
        sta u7
        lda mouse_x
        cmp u6
        lda mouse_x+1
        sbc u7
        bcs in_no               ; at or right of the right edge
        lda mouse_y
        cmp ry
        bcc in_no
        sec
        sbc ry
        cmp rh
        bcs in_no
        sec
        rts
in_no   clc
        rts

; ---- drawing ------------------------------------------------------------------------------
; desktop_draw: the backdrop (black, the logo) inside the clip rectangle.
desktop_draw
        lda #0
        sta rx
        sta rx+1
        sta ry
        lda #<SCR_W
        sta rw
        lda #>SCR_W
        sta rw+1
        lda #SCR_H
        sta rh
        lda #C_BLACK
        jsr r_fill
        lda signed              ; the logo only before sign-on
        beq +
        rts
+       lda #<(320 - 11 * 16)   ; "C65 MegaNet", 32 px a character, centred
        sta tx
        lda #>(320 - 11 * 16)
        sta tx+1
        lda #18
        sta ty
        lda #<s_logo
        sta sptr
        lda #>s_logo
        sta sptr+1
        lda #11
        sta tlen
        lda #C_NAVY
        sta fgc
        jsr big_text
        lda #<(320 - 11 * 16 - 2)
        sta tx
        lda #>(320 - 11 * 16 - 2)
        sta tx+1
        lda #16
        sta ty
        lda #C_WHITE
        sta fgc
        lda #<s_logo
        sta sptr
        lda #>s_logo
        sta sptr+1
        jmp big_text
s_logo  !text "C65 MegaNet"

; redraw_r: draw everything (desktop, windows bottom to top) inside R. Uses everything.
redraw_r
        jsr clip_push
        jsr clip_to_r
        bcs +
        jsr desktop_draw
        lda #0
        sta u5
-       lda u5
        cmp zcount
        beq +
        tax
        lda zlist,x
        sta wi
        jsr win_draw
        inc u5
        bra -
+       jsr toast_paint
        lda signed
        beq +
        jsr bar_paint
+       jmp clip_pop

; redraw_all: the whole screen.
redraw_all
        lda #0
        sta rx
        sta rx+1
        sta ry
        lda #<SCR_W
        sta rw
        lda #>SCR_W
        sta rw+1
        lda #SCR_H
        sta rh
        jmp redraw_r

; win_draw: draw window wi (frame, title, gadgets) inside the clip rectangle.
; Uses everything but wi and u5.
win_draw
        jsr w_rect
        lda #C_WHITE
        ldx #C_BLACK
        jsr r_frame
        jsr r_inset
        lda #C_GREY
        jsr r_fill
        jsr w_rect              ; title bar (x + 3, y + 3, w + 2, 10)
        clc
        lda rx
        adc #3
        sta rx
        bcc +
        inc rx+1
+       lda ry
        clc
        adc #3
        sta ry
        sec
        lda rw
        sbc #6
        sta rw
        bcs +
        dec rw+1
+       lda #10
        sta rh
        lda #C_NAVY
        jsr r_fill
        jsr r_save              ; the title, clipped to the bar
        jsr clip_push
        jsr clip_to_r
        bcs wd_notitle
        clc
        lda rx
        adc #2
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        lda ry
        inc
        sta ty
        jsr w_title_ptr
        lda gptr
        sta sptr
        lda gptr+1
        sta sptr+1
        lda #C_WHITE
        sta fgc
        lda #C_NAVY
        sta bgc
        lda #1
        sta tflags
        jsr text_ps
        lda #0
        sta tflags
wd_notitle
        jsr clip_pop
        jsr r_restore
        ldx wi                  ; close box at the right end of the bar
        lda w_fl,x
        and #WF_CLOSE
        beq wd_gads
        jsr close_rect
        jsr close_draw
wd_gads lda #0                  ; the gadgets, in table order
        sta u4
-       ldx u4
        lda g_win,x
        cmp wi
        bne +
        stx gi
        jsr g_draw
+       inc u4
        lda u4
        cmp #GMAX
        bne -
        rts

; close_rect: wi -> R = its close box (12 x 8 at the right end of the title bar). Uses A, X.
close_rect
        ldx wi
        clc
        lda w_xl,x
        adc w_wl,x
        sta rx
        lda w_xh,x
        adc w_wh,x
        sta rx+1
        sec                     ; x + w + 8 - 3 - 1 - 12
        lda rx
        sbc #8
        sta rx
        bcs +
        dec rx+1
+       lda w_y,x
        clc
        adc #4
        sta ry
        lda #12
        sta rw
        lda #0
        sta rw+1
        lda #8
        sta rh
        rts

close_draw
        lda #C_WHITE
        ldx #C_BLACK
        jsr r_frame
        jsr r_save
        jsr r_inset
        lda #C_GREY
        jsr r_fill
        jsr clip_push
        jsr clip_to_r
        bcs +
        clc
        lda rx
        adc #1
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        lda ry
        dec
        sta ty
        lda #<s_closeg
        sta sptr
        lda #>s_closeg
        sta sptr+1
        lda #1
        sta tlen
        lda #C_BLACK
        sta fgc
        lda #C_GREY
        sta bgc
        jsr draw_text
+       jsr clip_pop
        jmp r_restore
s_closeg !byte G_CLOSE

; g_draw: draw gadget gi inside the clip rectangle (and inside its own rectangle).
; Uses everything but gi, wi, u4, u5.
g_draw
        jsr g_rect
        jsr clip_push
        jsr clip_to_r
        bcs gd_out
        jsr g_buf
        ldx gi
        lda g_kind,x
        cmp #K_LABEL
        lbeq gd_label
        cmp #K_BUTTON
        lbeq gd_button
        cmp #K_TEXTBOX
        lbeq gd_textbox
        cmp #K_PASSWORD
        lbeq gd_textbox
        cmp #K_CHECKBOX
        lbeq gd_check
        cmp #K_RADIO
        lbeq gd_check
        cmp #K_GROUP
        lbeq gd_group
        cmp #K_LISTBOX
        lbeq gd_rows
        cmp #K_TEXTVIEW
        lbeq gd_rows
        cmp #K_PROGRESS
        lbeq gd_progress
        cmp #K_DROPDOWN
        lbeq gd_dropdown
        cmp #K_EDIT
        lbeq gd_rows
        lda #C_GREY             ; kinds not drawn yet: face colour
        jsr r_fill
gd_out  jmp clip_pop

; gd_text: the gadget's text (gptr) in fgc on bgc at tx (or centred in R when
; GF_CENTRE or A bit 7), vertically centred in R. Uses everything.
gd_text_c
        lda #$80
        bra +
gd_text lda #0
+       sta u3
        ldx gi
        lda g_fl,x
        and #GF_BOLD
        beq +
        lda #1
+       sta tflags
        lda g_fl,x
        and #GF_CENTRE
        ora u3
        sta u3
        lda gptr
        sta sptr
        lda gptr+1
        sta sptr+1
        ldy #0
        lda (sptr),y
        sta tlen
        inw sptr
        lda rh                  ; y = ry + (rh - 8) / 2
        sec
        sbc #8
        bcs +
        lda #0
+       lsr
        clc
        adc ry
        sta ty
        lda u3
        beq gt_draw
        lda tlen                ; centred: tx = rx + (rw - len * 8) / 2
        sta u6
        lda #0
        sta u7
        asl u6
        rol u7
        asl u6
        rol u7
        asl u6
        rol u7
        sec
        lda rw
        sbc u6
        sta u6
        lda rw+1
        sbc u7
        sta u7
        bcs +
        lda #0                  ; wider than R: from the left
        sta u6
        sta u7
+       lsr u7
        ror u6
        clc
        lda rx
        adc u6
        sta tx
        lda rx+1
        adc u7
        sta tx+1
gt_draw jsr draw_text
        lda #0
        sta tflags
        rts

gd_label
        lda #C_GREY
        jsr r_fill
        lda rx
        sta tx
        lda rx+1
        sta tx+1
        lda #C_BLACK
        sta fgc
        lda #C_GREY
        sta bgc
        jsr gd_text
        jmp gd_out

gd_button
        ldx gi
        lda g_fl,x
        and #GF_DEFAULT
        beq +
        lda #C_BLACK            ; default button: an extra black outline
        tax
        jsr r_frame
        jsr r_inset
+       lda gi
        cmp press_g
        bne +
        lda #C_BLACK            ; held down: sunken
        ldx #C_WHITE
        bra ++
+       lda #C_WHITE
        ldx #C_BLACK
++      jsr r_frame
        jsr r_inset
        lda #C_GREY
        jsr r_fill
        lda gi                  ; keyboard focus: a navy rectangle inside
        cmp focus_g
        bne +
        jsr r_save
        jsr r_inset
        lda #C_NAVY
        tax
        jsr r_frame
        jsr r_restore
+       lda #C_BLACK
        sta fgc
        ldx gi
        jsr g_isdis
        bcc +
        lda #C_WHITE            ; disabled: white text
        sta fgc
+       lda #C_GREY
        sta bgc
        jsr gd_text_c
        jmp gd_out

gd_textbox
        lda #C_BLACK
        ldx #C_WHITE
        jsr r_frame
        jsr r_inset
        lda #C_WHITE
        jsr r_fill
        jsr tb_scroll           ; keep the caret visible
        clc                     ; text from the scroll position, at rx + 2
        lda rx
        adc #2
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        lda rh
        sec
        sbc #8
        bcs +
        lda #0
+       lsr
        clc
        adc ry
        sta ty
        ldx gi
        ldy #0
        lda (gptr),y
        sec
        sbc g_scr,x
        sta tlen
        lda g_kind,x
        cmp #K_PASSWORD
        bne +
        lda #<stars
        sta sptr
        lda #>stars
        sta sptr+1
        bra ++
+       clc
        lda gptr
        adc #1
        adc g_scr,x
        sta sptr
        lda gptr+1
        adc #0
        sta sptr+1
++      lda #C_BLACK
        sta fgc
        lda #C_WHITE
        sta bgc
        lda tx                  ; the caret's x (tx moves while drawing)
        sta u0
        lda tx+1
        sta u1
        jsr draw_text
        lda gi
        cmp focus_g
        bne +
        ldx gi                  ; caret: a black line before character (car - scr)
        lda g_car,x
        sec
        sbc g_scr,x
        sta u6
        lda #0
        sta u7
        asl u6
        rol u7
        asl u6
        rol u7
        asl u6
        rol u7
        clc
        lda u0
        adc u6
        sta rx
        lda u1
        adc u7
        sta rx+1
        lda rx
        bne ++
        dec rx+1
++      dec rx
        lda ty
        dec
        sta ry
        lda #1
        sta rw
        lda #0
        sta rw+1
        lda #10
        sta rh
        lda #C_BLACK
        jsr r_fill
+       jmp gd_out

; tb_scroll: gi's scroll position so that the caret is visible. Uses A, X, u6.
; R = the text box's inner rectangle.
tb_scroll
        sec                     ; visible characters = (inner width - 2) / 8, at least 1
        lda rw
        sbc #2
        sta u6
        lda rw+1
        sbc #0
        lsr
        ror u6
        lsr
        ror u6
        lsr
        ror u6
        lda u6
        bne +
        inc u6
+       ldx gi
        lda g_car,x
        cmp g_scr,x
        bcs +
        sta g_scr,x             ; caret left of the view
        rts
+       sec
        sbc g_scr,x
        cmp u6
        bcc +
        lda g_car,x             ; caret right of the view: scr = car - vis + 1
        sec
        sbc u6
        clc
        adc #1
        sta g_scr,x
+       rts

gd_check
        lda #C_GREY
        jsr r_fill
        jsr r_save
        lda rh                  ; the box: 10 x 10, vertically centred
        sec
        sbc #10
        bcs +
        lda #0
+       lsr
        clc
        adc ry
        sta ry
        lda #10
        sta rw
        lda #0
        sta rw+1
        lda #10
        sta rh
        lda #C_BLACK
        ldx #C_WHITE
        jsr r_frame
        jsr r_inset
        lda #C_WHITE
        jsr r_fill
        ldx gi
        lda g_vl,x
        beq +
        lda rx                  ; the check mark (its rows 1-6 fit the 8-pixel inside)
        sta tx
        lda rx+1
        sta tx+1
        lda ry
        sta ty
        lda #<s_checkg
        sta sptr
        lda #>s_checkg
        sta sptr+1
        lda #1
        sta tlen
        lda #C_BLACK
        sta fgc
        lda #C_WHITE
        sta bgc
        jsr clip_push
        jsr clip_to_r
        bcs ++
        jsr draw_text
++      jsr clip_pop
+       jsr r_restore
        clc                     ; the text right of the box
        lda rx
        adc #14
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        lda #C_BLACK
        sta fgc
        lda #C_GREY
        sta bgc
        jsr gd_text
        lda gi                  ; focus: underline the text
        cmp focus_g
        bne +
        lda ty
        clc
        adc #9
        sta ry
        lda #1
        sta rh
        clc
        lda rx
        adc #14
        sta rx
        bcc ++
        inc rx+1
++      lda #C_NAVY
        jsr r_fill
+       jmp gd_out
s_checkg !byte G_CHECK

gd_group
        lda #C_GREY             ; an etched line across the middle
        jsr r_fill
        lda rh
        lsr
        clc
        adc ry
        sta ry
        lda #1
        sta rh
        lda #C_BLACK
        jsr r_fill
        inc ry
        lda #C_WHITE
        jsr r_fill
        jmp gd_out

; g_redraw: draw gadget gi again where it shows. Uses everything.
g_redraw
        jsr g_rect
        ldx wi                  ; a window not shown: nothing
        lda w_done,x
        bne +
        rts
+
        lda zcount              ; its window on top: the gadget alone
        beq +
        tax
        lda zlist-1,x
        cmp wi
        bne +
        jsr clip_push
        jsr clip_full
        jsr g_draw
        jmp clip_pop
+       lda gi                  ; otherwise everything inside its rectangle
        pha
        jsr redraw_r
        pla
        sta gi
        rts

; ---- showing and closing ----------------------------------------------------------------------
; win_show: slot wi on top of the z-list and drawn. Uses everything.
win_show
        ldx wi
        lda #1
        sta w_done,x
        jsr z_top
        jsr clip_full
        jmp win_draw

; z_top: wi to the top of the z-list (added if missing). Uses A, X, Y.
z_top
        ldx #0
        ldy #0
-       cpx zcount
        beq +
        lda zlist,x
        inx
        cmp wi
        beq -
        sta zlist,y
        iny
        bra -
+       lda wi
        sta zlist,y
        iny
        sty zcount
        rts

; win_close: close slot wi and draw what was under it. Uses everything.
win_close
        jsr w_rect
        jsr r_save
        jsr win_unlink
        ldx wi
        lda #0
        sta w_used,x
        jsr r_restore
        jmp redraw_r

; top_slot: A = the top window's slot, C = 1 if there is none. Uses A, X.
top_slot
        ldx zcount
        bne +
        sec
        rts
+       lda zlist-1,x
        clc
        rts

; ---- input ----------------------------------------------------------------------------------
; gui_mouse: call from the main loop: presses and releases of the left button.
gui_mouse
        lda mouse_btn
        and #1
        cmp mouse_was
        bne +
        rts
+       sta mouse_was
        cmp #0
        lbeq gm_release
        jsr menu_mouse          ; the menu bar and an open menu take the press first
        bcc +
        rts
+       jsr popup_outside       ; a press beside an open pop-up list closes it
        bcc +
        rts
+
        ; press: the topmost window under the pointer
        ldx zcount
gm_find dex
        bpl +
        rts                     ; desktop
+       lda zlist,x
        sta wi
        phx
        jsr w_rect
        plx
        jsr in_r
        bcc gm_find
        jsr top_slot            ; not the top one: bring it up (unless a modal one is up)
        cmp wi
        beq gm_top
        tax
        lda w_fl,x
        and #WF_MODAL
        beq +
        rts
+       jsr win_show
gm_top  ldx wi                  ; close box?
        lda w_fl,x
        and #WF_CLOSE
        beq +
        jsr close_rect
        jsr in_r
        bcc +
        jmp ev_closed
+       ldx #GMAX-1             ; the gadget under the pointer
gm_g    lda g_win,x
        cmp wi
        bne gm_gn
        stx gi
        phx
        jsr g_rect
        plx
        jsr in_r
        bcs gm_hit
        ldx gi
gm_gn   dex
        bpl gm_g
        rts
gm_hit  ldx gi
        jsr g_isdis
        bcc +
        rts
+       ldx gi
        lda g_kind,x
        cmp #K_LISTBOX
        lbeq rows_click
        cmp #K_TEXTVIEW
        lbeq rows_click
        cmp #K_EDIT
        lbeq rows_click
        cmp #K_DROPDOWN
        bne +
        jsr focus_set
        jmp popup_open
+       cmp #K_TEXTBOX
        beq gm_tb
        cmp #K_PASSWORD
        beq gm_tb
        cmp #K_BUTTON
        beq gm_btn
        cmp #K_CHECKBOX
        beq gm_chk
        cmp #K_RADIO
        beq gm_chk
        rts
gm_btn  lda gi
        sta press_g
        jmp g_redraw
gm_chk  jsr focus_set
        jmp chk_toggle
gm_tb   ldx gi                  ; caret = scroll + (mouse_x - rx - 3) / 8, at most the length
        sec
        lda mouse_x
        sbc rx
        sta u6
        lda mouse_x+1
        sbc rx+1
        sta u7
        sec
        lda u6
        sbc #3
        sta u6
        bcs +
        dec u7
+       lda u7
        bpl +
        lda #0
        sta u6
        sta u7
+       lsr u7
        ror u6
        lsr u7
        ror u6
        lsr u7
        ror u6
        jsr g_buf
        ldx gi
        lda u6
        clc
        adc g_scr,x
        ldy #0
        cmp (gptr),y
        bcc +
        lda (gptr),y
+       sta g_car,x
        jsr focus_set
        jmp g_redraw
gm_release
        jsr menu_release        ; press on a title, drag, release on an item
        bcc +
        rts
+       lda press_g             ; a held button: clicked if released over it
        cmp #$ff
        bne +
        rts
+       sta gi
        lda #$ff
        sta press_g
        jsr g_rect
        jsr in_r
        php
        jsr g_redraw
        plp
        bcs +
        rts
+       jmp ev_click

; focus_set: the focus to gi (the old focus and gi drawn again). Keeps gi.
focus_set
        lda focus_g
        cmp gi
        beq ++
        pha
        lda gi
        sta focus_g
        pla
        cmp #$ff
        beq +
        ldx gi
        phx
        sta gi
        jsr g_redraw_f
        plx
        stx gi
+       jsr g_redraw_f
++      rts

; g_redraw_f: gi drawn again for a focus change; lists and text views show no focus.
g_redraw_f
        ldx gi
        lda g_kind,x
        cmp #K_LISTBOX
        beq +
        cmp #K_TEXTVIEW
        beq +
        jmp g_redraw
+       rts

; chk_toggle: flip check box gi, draw it, report it.
chk_toggle
        ldx gi
        lda g_vl,x
        eor #1
        sta g_vl,x
        jsr g_redraw
        jmp ev_select

; gui_key: A = key code. Text boxes, TAB, RETURN, space on buttons; the rest to app_key.
gui_key
        sta u0
        cmp #K_TAB
        bne +
        jmp focus_next
+       cmp #K_BTAB
        bne +
        jmp focus_prev
+       ldx focus_g
        cpx #$ff
        lbeq gk_nofocus
        stx gi
        lda g_kind,x
        cmp #K_EDIT
        bne +
        lda u0
        jsr edit_key
        bcc gk_own
        rts
+       cmp #K_DROPDOWN
        bne +
        lda u0
        jsr dd_key
        bcc gk_own
        rts
+       cmp #K_TEXTVIEW
        bne +
        lda u0
        jsr view_key
        bcc gk_own
        rts
+       cmp #K_LISTBOX
        bne +
        lda u0
        jsr list_key
        bcc +
        rts
+       lda u0                  ; line and page keys elsewhere: the window's first text view
        cmp #K_UP
        beq +
        cmp #K_DOWN
        beq +
        cmp #K_PGUP
        beq +
        cmp #K_PGDN
        bne gk_own
+       ldx gi
        lda g_win,x
        sta u1
        lda #K_TEXTVIEW
        jsr gk_find
        bcc +
        lda u0
        jsr view_key
        bcc gk_own
        rts
+       lda u0                  ; UP / DOWN: else its first list box
        cmp #K_PGUP
        bcs gk_own
        lda #K_LISTBOX
        jsr gk_find
        bcc gk_own
        lda u0
        jmp list_key
; gk_find: the first gadget of kind A in window u1 -> gi, C = 1 if there is one. Uses A, X.
gk_find
        sta u2
        ldx #0
-       lda g_win,x
        cmp u1
        bne +
        lda g_kind,x
        cmp u2
        beq ++
+       inx
        cpx #GMAX
        bne -
        clc
        rts
++      stx gi
        sec
        rts
gk_own  ldx focus_g
        stx gi
        lda g_kind,x
        cmp #K_TEXTBOX
        lbeq gk_text
        cmp #K_PASSWORD
        lbeq gk_text
        cmp #K_BUTTON
        bne +
        lda u0
        cmp #' '
        beq gk_press
        cmp #K_RET
        beq gk_press
        bra gk_nofocus
+       cmp #K_CHECKBOX
        beq +
        cmp #K_RADIO
        bne gk_nofocus
+       lda u0
        cmp #' '
        bne gk_nofocus
        jmp chk_toggle
gk_press
        jsr g_isdis
        bcs +
        jmp ev_click
+       rts
gk_nofocus
        lda u0
        cmp #K_RET
        bne gk_app
gk_default                      ; RETURN: the default button of the top window
        jsr top_slot
        bcs gk_app
        sta wi
        ldx #GMAX-1
-       lda g_win,x
        cmp wi
        bne +
        lda g_kind,x
        cmp #K_BUTTON
        bne +
        lda g_fl,x
        and #GF_DEFAULT
        beq +
        jsr g_isdis
        bcs +
        stx gi
        jmp ev_click
+       dex
        bpl -
gk_app  lda u0
        jmp app_key

gk_text ldx gi                  ; editing in text box gi
        jsr g_buf
        lda u0
        cmp #K_RET
        beq gk_default
        cmp #K_DEL
        beq gk_del
        cmp #K_LEFT
        beq gk_left
        cmp #K_RIGHT
        beq gk_right
        cmp #K_HOME
        beq gk_home
        cmp #' '
        bcc gk_app
        cmp #$7f
        bcs gk_app
        ; insert at the caret
        lda #63                 ; the limit: 63, LONG 124
        ldy g_fl,x
        bpl +
        lda #124
+       ldy #0
        cmp (gptr),y
        beq gk_done             ; full
        bcc gk_done
        lda (gptr),y            ; move car+1 .. len one on
        tay
-       tya
        cmp g_car,x
        beq +
        lda (gptr),y
        iny
        sta (gptr),y
        dey
        dey
        bra -
+       iny                     ; Y = car + 1: the new character
        lda u0
        sta (gptr),y
        ldy #0
        lda (gptr),y
        inc
        sta (gptr),y
        inc g_car,x
        jmp gk_changed
gk_del  lda g_car,x             ; delete the character left of the caret
        beq gk_done
        tay                     ; move car+1 .. len one back
-       tya
        ldy #0
        cmp (gptr),y
        tay
        bcs +
        iny
        lda (gptr),y
        dey
        sta (gptr),y
        iny
        bra -
+       ldy #0
        lda (gptr),y
        dec
        sta (gptr),y
        dec g_car,x
        bra gk_changed
gk_left lda g_car,x
        beq gk_done
        dec g_car,x
        bra gk_changed
gk_right
        lda g_car,x
        ldy #0
        cmp (gptr),y
        bcs gk_done
        inc g_car,x
        bra gk_changed
gk_home lda #0
        sta g_car,x
gk_changed
        jsr g_redraw
        ldx gi
        lda g_win,x
        sta wi
        jsr needtext_dirty
        jmp flush_dirty
gk_done rts

; focusable: gadget X can take the focus? Z = 1 no. Uses A.
focusable
        lda g_fl,x
        and #GF_DISABLED
        bne +
        lda g_kind,x
        cmp #K_TEXTBOX
        beq ++
        cmp #K_PASSWORD
        beq ++
        cmp #K_BUTTON
        beq ++
        cmp #K_CHECKBOX
        beq ++
        cmp #K_RADIO
        beq ++
        cmp #K_LISTBOX
        beq ++
        cmp #K_DROPDOWN
        beq ++
        cmp #K_EDIT
        beq ++
        cmp #K_TEXTVIEW
        beq ++
+       lda #0
        rts
++      lda #1
        rts

; focus_next / focus_prev: TAB order = table order inside the top window.
focus_next
        lda #1
        bra +
focus_prev
        lda #$ff
+       sta u1
        jsr top_slot
        bcs fn_out
        sta wi
        lda focus_g
        cmp #$ff
        bne +
        lda #GMAX-1             ; none yet: start before 0 (next) / after GMAX-1 (prev)
        ldy u1
        bpl +
        lda #0
+       sta u2                  ; u2 = position, u3 = steps left
        lda #GMAX
        sta u3
-       lda u2
        clc
        adc u1
        bpl +
        lda #GMAX-1
+       cmp #GMAX
        bcc +
        lda #0
+       sta u2
        tax
        lda g_win,x
        cmp wi
        bne +
        jsr focusable
        beq +
        stx gi
        jmp focus_set
+       dec u3
        bne -
fn_out  rts

; ---- events -------------------------------------------------------------------------------------
; ev_click: button gi clicked. ev_select: check box gi changed. ev_closed: close box of wi.
ev_click
        ldx gi
        lda g_win,x
        tax
        lda w_id,x
        cmp #$f0
        bcc +
        jmp app_click
+       jmp net_click
ev_select_u                     ; a list: u0/u1 = the row (u1 bit 7: double)
        ldx gi
        lda g_win,x
        tax
        lda w_id,x
        cmp #$f0
        bcc +
        jmp app_select_u
+       jmp net_select_u
ev_select
        ldx gi
        lda g_win,x
        tax
        lda w_id,x
        cmp #$f0
        bcc +
        jmp app_select
+       jmp net_select
ev_closed
        ldx wi
        lda w_id,x
        cmp #$f0
        bcc +
        jmp app_closed
+       jmp net_closed

; ---- disabled, NEEDTEXT, focus, deferred drawing ----------------------------------------------
GF_NEEDTEXT = $20

; g_isdis: gadget X disabled? (DISABLED, or NEEDTEXT with its text box empty; the box's
; gadget id is the button's value). C = 1 yes. Keeps X. Uses A, Y, u7.
g_isdis
        lda g_fl,x
        and #GF_DISABLED
        bne gi_yes
        lda g_fl,x
        and #GF_NEEDTEXT
        beq gi_no
        lda g_vl,x              ; the text box of the same window
        sta u7
        phx
        lda g_win,x
        sta gi_w
        ldx #GMAX-1
-       lda g_win,x
        cmp gi_w
        bne +
        lda g_id,x
        cmp u7
        beq ++
+       dex
        bpl -
        plx
        bra gi_no
++      txa                     ; its length: buffer GTEXT + X * 128
        lsr
        tay
        lda #0
        ror
        sta gi_p
        tya
        clc
        adc #>GTEXT
        sta gi_p+1
        ldy gi_p
        sty gi_l+1
        sta gi_l+2
gi_l    lda $ffff               ; (address patched above)
        plx
        cmp #0
        beq gi_yes
gi_no   clc
        rts
gi_yes  sec
        rts
gi_w    !byte 0
gi_p    !word 0

; needtext_dirty: every NEEDTEXT button of window wi drawn again later. Uses A, X.
needtext_dirty
        ldx #GMAX-1
-       lda g_win,x
        cmp wi
        bne +
        lda g_fl,x
        and #GF_NEEDTEXT
        beq +
        lda #1
        sta g_dirty,x
+       dex
        bpl -
        rts

; focus_top: the focus into the top window: kept if it is there already, else its first
; text box, else its first focusable gadget, else none. Uses everything.
focus_top
        jsr top_slot
        bcc +
        lda #$ff
        sta focus_g
        rts
+       sta wi
        ldx focus_g
        cpx #$ff
        beq +
        lda g_win,x
        cmp wi
        bne +
        rts
+       ldx #0                  ; a text box first
-       lda g_win,x
        cmp wi
        bne +
        lda g_kind,x
        cmp #K_TEXTBOX
        beq ft_set
+       inx
        cpx #GMAX
        bne -
        ldx #0
-       lda g_win,x
        cmp wi
        bne +
        jsr focusable
        bne ft_set
+       inx
        cpx #GMAX
        bne -
        lda focus_g             ; nothing: the old focus drawn without it
        cmp #$ff
        beq +
        sta gi
        lda #$ff
        sta focus_g
        jmp g_redraw
+       rts
ft_set  stx gi
        jmp focus_set

; flush_dirty: draw every dirty gadget of a shown window. Uses everything.
flush_dirty
        lda menu_open           ; not while a menu is open (it would be drawn over)
        bmi +
        rts
+       lda #0
        sta u4
-       ldx u4
        lda g_dirty,x
        beq +
        pha
        lda #0
        sta g_dirty,x
        pla
        ldy g_win,x
        cpy #$ff
        beq +
        stx gi
        cmp #2                  ; 2: only rows, a move or the thumb changed
        bne fd_all
        jsr rows_redraw
        bra +
fd_all  jsr g_redraw
+       inc u4
        lda u4
        cmp #GMAX
        bne -
        rts

; ---- list boxes and text views (drawing and scrolling: rows.asm) -----------------------------
; sb_box: a raised box R with glyph A (0: none). Uses everything but v-registers.
sb_box
        sta u2
        lda #C_WHITE
        ldx #C_BLACK
        jsr r_frame
        jsr r_save
        jsr r_inset
        lda #C_GREY
        jsr r_fill
        lda u2
        beq +
        jsr clip_push
        jsr clip_to_r
        bcs ++
        clc
        lda rx
        adc #1
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        lda ry
        sta ty
        dec ty
        lda #<u2
        sta sptr
        lda #>u2
        sta sptr+1
        lda #1
        sta tlen
        lda #C_BLACK
        sta fgc
        lda #C_GREY
        sta bgc
        jsr draw_text
++      jsr clip_pop
+       jmp r_restore

; mul8: A * X -> t1:t0. Uses A, X, t2.
mul8
        sta t2
        lda #0
        sta t0
        sta t1
        txa
        beq +
-       clc
        lda t0
        adc t2
        sta t0
        bcc ++
        inc t1
++      dex
        bne -
+       rts

; div16_8: t1:t0 / X -> A (quotient, at most 255). Uses A, Y.
div16_8
        stx t2
        ldy #0
-       lda t0
        sec
        sbc t2
        tax
        lda t1
        sbc #0
        bcc +
        sta t1
        stx t0
        iny
        bne -
        dey
+       tya
        rts

; list_row_click: a press on row A of list gi (rows_click found it): picked, a second press
; on the same row soon after is a double click.
list_row_click
        sta lp_row              ; (kept apart: focus_set draws and uses the u registers)
        jsr focus_set
        lda #0                  ; a second press on the same row soon: double
        sta lp_dbl
        lda lp_row
        cmp dbl_row
        bne +
        lda gi
        cmp dbl_g
        bne +
        lda frames
        sec
        sbc dbl_t
        cmp #25
        bcs +
        lda #$80
        sta lp_dbl
+       lda lp_row
        sta dbl_row
        lda gi
        sta dbl_g
        lda frames
        sta dbl_t
        lda #1                  ; (picked by the mouse)
        sta lp_mouse
        ; fall through
; list_pick: select row lp_row of list gi (lp_dbl = $80: double), draw, send SELECT. Uses everything.
list_pick
        ldx gi
        lda lp_row
        sta g_vl,x
        lda #0
        sta g_vh,x
        jsr list_show_sel
        jsr rows_redraw         ; the old and the new row, or a move
        lda lp_row
        sta u0
        lda lp_dbl
        sta u1
        jmp ev_select_u
lp_row  !byte 0                 ; list_pick: the row
lp_dbl  !byte 0                 ; and $80 for a double click
lp_mouse !byte 0                ; 1: by the mouse
dbl_row !byte $ff
dbl_g   !byte $ff
dbl_t   !byte 0

; list_show_sel: scroll list gi so that its selection shows. Uses A, X, t4, u6.
list_show_sel
        jsr rows_vis
        sta u6
        ldx gi
        lda g_vl,x
        cmp g_scr,x
        bcs +
        sta g_scr,x
        rts
+       sec
        sbc g_scr,x
        cmp u6
        bcc +
        lda g_vl,x
        sec
        sbc u6
        clc
        adc #1
        sta g_scr,x
+       rts

; list_key: A = key for focused list gi: UP, DOWN, HOME move the selection. C = 1 if used.
list_key
        ldx gi
        ldy g_st,x
        cpy #$ff
        beq lk_no
        sta u2
        lda st_count,y
        beq lk_no
        sta u3                  ; rows
        lda u2                  ; only these keys
        cmp #K_HOME
        beq +
        cmp #K_UP
        beq +
        cmp #K_DOWN
        bne lk_no
+       lda g_vh,x
        beq +
        lda #0                  ; nothing selected yet: the first row
        bra lk_set
+       lda u2
        cmp #K_HOME
        bne +
        lda #0
        bra lk_set
+       cmp #K_UP
        bne +
        lda g_vl,x
        beq lk_yes
        dec
        bra lk_set
+       cmp #K_DOWN
        bne lk_no
        lda g_vl,x
        inc
        cmp u3
        bcs lk_yes
lk_set  sta lp_row
        lda #0
        sta lp_dbl
        sta lp_mouse
        jsr list_pick
lk_yes  sec
        rts
lk_no   clc
        rts

; gd_progress: sunken white, navy from the left: value (0-100) per cent.
gd_progress
        lda #C_BLACK
        ldx #C_WHITE
        jsr r_frame
        jsr r_inset
        lda #C_WHITE
        jsr r_fill
        lda rw+1                ; w / 4 (at most 157) * value / 25
        sta t0
        lda rw
        lsr t0
        ror
        lsr t0
        ror
        ldx gi
        ldy g_vl,x
        cpy #101
        bcc +
        ldy #100
+       tya
        tax
        lda rw
        lsr rw+1
        ror
        lsr rw+1
        ror
        jsr mul8
        ldx #25
        jsr div16_8
        sta rw                  ; at most 157 * 4: wider than a byte when * 4
        lda #0
        sta rw+1
        asl rw
        rol rw+1
        asl rw
        rol rw+1
        lda #C_NAVY
        jsr r_fill
        jmp gd_out
