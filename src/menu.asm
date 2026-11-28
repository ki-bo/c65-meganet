; -----------------------------------------------------------------------------
; The menu bar (top MENU_H rows, white) and its drop-down menus. Entry 0 is the
; client's own "MegaNet" title ($F8; the server may hang items under it), entry 1 its
; "Hang up" item ($F9); the server's MENU entries follow. Mouse: a press on a title
; opens it, a press on an item picks it. Keys: F1 opens / closes, LEFT / RIGHT change
; the title, UP / DOWN the item, RETURN picks, ESC closes.
; -----------------------------------------------------------------------------

MENU_H  = 11
MMAX    = 40
MLAB    = $0400                 ; label n at MLAB + n * 24 (length-prefixed, 23 at most)
mn_id   = $c700
mn_par  = $c728
mn_xl   = $c750                 ; titles: x and width on the bar
mn_xh   = $c778
mn_w    = $c7a0

ID_MEGANET = $f8
ID_HANGUP  = $f9
ID_ACCOUNT = $22                ; the server's My Account (it never sends it in MENU)

mn_n      !byte 0
menu_open !byte $ff             ; the open title's entry, $FF none
menu_hi   !byte $ff             ; the highlighted item's entry, $FF none
dd_x      !word 0               ; the open drop-down's rectangle (y = MENU_H)
dd_w      !word 0
dd_h      !byte 0

; lab_ptr: entry A -> mptr = its label. Uses A.
lab_ptr
        sta mptr                ; n * 24 = n * 16 + n * 8
        lda #0
        sta mptr+1
        asl mptr
        rol mptr+1
        asl mptr
        rol mptr+1
        asl mptr
        rol mptr+1              ; n * 8
        lda mptr
        pha
        lda mptr+1
        pha
        asl mptr
        rol mptr+1              ; n * 16
        pla
        sta u7
        pla
        clc
        adc mptr
        sta mptr
        lda mptr+1
        adc u7
        adc #>MLAB
        sta mptr+1
        rts

; menu_reset: only the client's own entries. Uses A, X, Y.
menu_reset
        lda #$ff
        sta menu_open
        lda #ID_MEGANET
        sta mn_id
        lda #0
        sta mn_par
        lda #ID_ACCOUNT
        sta mn_id+1
        lda #ID_MEGANET
        sta mn_par+1
        sta mn_par+2
        lda #ID_HANGUP
        sta mn_id+2
        ldx #s_mn_own_e - s_mn_own - 1
-       lda s_mn_own,x
        sta MLAB,x
        dex
        bpl -
        lda #3
        sta mn_n
        jmp menu_layout
s_mn_own
        +pstr "MegaNet"
        !fill 24 - 8, 0
        +pstr "My Account..."
        !fill 24 - 14, 0
        +pstr "Hang up"
s_mn_own_e

; menu_set: MENU from the frame at fp: u8 n, n x (u8 id, u8 parent, str label).
menu_set
        jsr menu_close
        jsr menu_reset
        jsr rd8
        sta v0
        beq ms_done
ms_ent  jsr rd8
        sta v1
        jsr rd8
        sta v2
        jsr rd_ps
        ldx mn_n
        cpx #MMAX
        bcs ms_next
        lda v1
        sta mn_id,x
        lda v2
        sta mn_par,x
        txa
        jsr lab_ptr
        ldy #0
        lda (sptr),y
        cmp #24
        bcc +
        lda #23
+       sta (mptr),y
        tay
        beq +
-       lda (sptr),y
        sta (mptr),y
        dey
        bne -
+       inc mn_n
ms_next dec v0
        bne ms_ent
ms_done jsr menu_layout
        jmp bar_draw

; menu_layout: x and width of the titles. Uses A, X, Y.
menu_layout
        lda #4
        sta u0
        lda #0
        sta u1
        ldx #0
-       cpx mn_n
        beq +
        lda mn_par,x
        bne ++
        lda u0
        sta mn_xl,x
        lda u1
        sta mn_xh,x
        txa
        jsr lab_ptr
        ldy #0
        lda (mptr),y            ; width = length * 8 + 12
        asl
        asl
        asl
        clc
        adc #12
        sta mn_w,x
        clc
        adc u0
        sta u0
        bcc ++
        inc u1
++      inx
        bra -
+       rts

; bar_draw: the bar (and an open drop-down) on the whole screen. Uses everything.
bar_draw
        lda signed
        bne +
        rts
+       jsr clip_push
        jsr clip_full
        jsr bar_paint
        jmp clip_pop

; bar_paint: the bar and an open drop-down inside the clip rectangle.
bar_paint
        lda #0
        sta rx
        sta rx+1
        sta ry
        lda #<SCR_W
        sta rw
        lda #>SCR_W
        sta rw+1
        lda #MENU_H
        sta rh
        lda #C_WHITE
        jsr r_fill
        lda #0
        sta v0
bp_t    ldx v0
        cpx mn_n
        beq bp_dd
        lda mn_par,x
        bne bp_next
        lda #C_BLACK
        sta fgc
        lda #C_WHITE
        sta bgc
        cpx menu_open
        bne +
        lda mn_xl,x             ; the open title: navy
        sta rx
        lda mn_xh,x
        sta rx+1
        lda #0
        sta ry
        sta rw+1
        lda mn_w,x
        sta rw
        lda #MENU_H
        sta rh
        lda #C_NAVY
        jsr r_fill
        lda #C_WHITE
        sta fgc
        lda #C_NAVY
        sta bgc
+       ldx v0
        clc
        lda mn_xl,x
        adc #6
        sta tx
        lda mn_xh,x
        adc #0
        sta tx+1
        lda #2
        sta ty
        txa
        jsr lab_ptr
        lda mptr
        sta sptr
        lda mptr+1
        sta sptr+1
        lda #0
        sta tflags
        jsr text_ps
bp_next inc v0
        bra bp_t
bp_dd   lda menu_open
        bpl dd_paint
        rts

; dd_paint: the open drop-down.
dd_paint
        lda dd_only             ; one row only: no frame, no background
        bpl +
        jsr dd_rect
        lda #C_WHITE
        ldx #C_BLACK
        jsr r_frame
        jsr r_inset
        lda #C_GREY
        jsr r_fill
+       lda #0
        sta v1                  ; v1 = row
        sta v0                  ; v0 = entry
dp_ent  ldx v0
        cpx mn_n
        bne +
        rts
+       ldy menu_open
        lda mn_par,x
        cmp mn_id,y
        lbne dp_next
        lda v1                  ; row y = MENU_H + 2 + row * 10
        asl
        sta u0
        asl
        asl
        clc
        adc u0
        adc #MENU_H+2
        sta ty
        lda dd_only             ; one row only: the others are skipped
        bmi +
        cmp v0
        lbne dp_row
+       txa
        jsr lab_ptr
        ldy #0                  ; a separator: "-"
        lda (mptr),y
        cmp #1
        bne dp_item
        iny
        lda (mptr),y
        cmp #'-'
        bne dp_item
        jsr dd_rect
        clc
        lda rx
        adc #4
        sta rx
        bcc +
        inc rx+1
+       sec
        lda rw
        sbc #8
        sta rw
        bcs +
        dec rw+1
+       lda ty
        clc
        adc #4
        sta ry
        lda #1
        sta rh
        lda #C_BLACK
        jsr r_fill
        inc ry
        lda #C_WHITE
        jsr r_fill
        bra dp_row
dp_item lda dd_only             ; one row: its background first
        bmi +
        jsr row_rect
        lda #C_GREY
        jsr r_fill
+       lda #C_BLACK
        sta fgc
        lda #C_GREY
        sta bgc
        lda v0
        cmp menu_hi
        bne +
        jsr dd_rect             ; highlighted: navy across
        clc
        lda rx
        adc #2
        sta rx
        bcc ++
        inc rx+1
++      sec
        lda rw
        sbc #4
        sta rw
        bcs ++
        dec rw+1
++      lda ty
        sta ry
        lda #10
        sta rh
        lda #C_NAVY
        jsr r_fill
        lda #C_WHITE
        sta fgc
        lda #C_NAVY
        sta bgc
+       clc
        lda dd_x
        adc #8
        sta tx
        lda dd_x+1
        adc #0
        sta tx+1
        inc ty
        lda v0
        jsr lab_ptr
        lda mptr
        sta sptr
        lda mptr+1
        sta sptr+1
        lda #0
        sta tflags
        jsr text_ps
dp_row  inc v1
dp_next inc v0
        lbra dp_ent

; dd_rect: R = the open drop-down. Uses A.
dd_rect
        lda dd_x
        sta rx
        lda dd_x+1
        sta rx+1
        lda #MENU_H
        sta ry
        lda dd_w
        sta rw
        lda dd_w+1
        sta rw+1
        lda dd_h
        sta rh
        rts

; dd_layout: the drop-down of title menu_open: its items' count and longest label.
dd_layout
        lda #0
        sta u2                  ; items
        sta u3                  ; longest
        ldx #0
-       cpx mn_n
        beq +
        ldy menu_open
        lda mn_par,x
        cmp mn_id,y
        bne ++
        inc u2
        txa
        jsr lab_ptr
        ldy #0
        lda (mptr),y
        cmp u3
        bcc ++
        sta u3
++      inx
        bra -
+       lda u2                  ; h = items * 10 + 4
        asl
        sta u0
        asl
        asl
        clc
        adc u0
        adc #4
        sta dd_h
        lda u3                  ; w = longest * 8 + 16, at least 80
        sta dd_w
        lda #0
        sta dd_w+1
        asl dd_w
        rol dd_w+1
        asl dd_w
        rol dd_w+1
        asl dd_w
        rol dd_w+1
        clc
        lda dd_w
        adc #16
        sta dd_w
        bcc +
        inc dd_w+1
+       lda dd_w+1
        bne +
        lda dd_w
        cmp #80
        bcs +
        lda #80
        sta dd_w
+       ldx menu_open           ; x = the title's x, kept on the screen
        lda mn_xl,x
        sta dd_x
        lda mn_xh,x
        sta dd_x+1
        clc
        lda dd_x
        adc dd_w
        sta u0
        lda dd_x+1
        adc dd_w+1
        sta u1
        lda u0
        cmp #<(SCR_W+1)
        lda u1
        sbc #>(SCR_W+1)
        bcc +
        sec
        lda #<SCR_W
        sbc dd_w
        sta dd_x
        lda #>SCR_W
        sbc dd_w+1
        sta dd_x+1
+       rts

; menu_show: open title A. Uses everything.
menu_show
        pha
        jsr menu_close
        pla
        sta menu_open
        lda #$ff
        sta menu_hi
        jsr dd_layout
        jmp bar_draw

; menu_close: close an open drop-down and draw what it covered. Uses everything.
menu_close
        lda menu_open
        bpl +
        rts
+       lda #$ff
        sta menu_open
        jsr dd_rect
        jsr redraw_r
        jmp bar_draw

; title_at: mouse_x -> A = the title entry under it, $FF none. Uses A, X.
title_at
        ldx #0
-       cpx mn_n
        beq +
        lda mn_par,x
        bne ++
        lda mouse_x
        cmp mn_xl,x
        lda mouse_x+1
        sbc mn_xh,x
        bcc ++
        clc
        lda mn_xl,x
        adc mn_w,x
        sta u6
        lda mn_xh,x
        adc #0
        sta u7
        lda mouse_x
        cmp u6
        lda mouse_x+1
        sbc u7
        bcs ++
        txa
        rts
++      inx
        bra -
+       lda #$ff
        rts

; dd_item: A = row of the open drop-down -> A = its entry, $FF none. Uses A, X, u5.
dd_item
        sta u5
        ldx #0
-       cpx mn_n
        beq +
        ldy menu_open
        lda mn_par,x
        cmp mn_id,y
        bne ++
        lda u5
        beq dd_found
        dec u5
++      inx
        bra -
+       lda #$ff
        rts
dd_found
        txa
        rts

; is_sep: entry A a separator? Z = 1 yes. Uses A, Y, mptr.
is_sep
        jsr lab_ptr
        ldy #0
        lda (mptr),y
        cmp #1
        bne +
        iny
        lda (mptr),y
        cmp #'-'
+       rts

; menu_pick: entry A picked: the menu closes, the client's own ids act here, the server's
; go as MENU_PICK. Uses everything.
menu_pick
        tax
        lda mn_id,x
        pha
        jsr menu_close
        pla
        cmp #ID_HANGUP
        bne +
        jmp modem_hangup
+       ldx #NOPICK_N-1         ; areas this client cannot show: a note instead
-       cmp nopick,x
        beq mp_no
        dex
        bpl -
        cmp #$f0
        bcs +
        jmp net_pick
+       rts
mp_no   lda #<s_np_title
        sta v4
        lda #>s_np_title
        sta v5
        lda #<s_np_text
        sta sptr
        lda #>s_np_text
        sta sptr+1
        jmp alert_open
nopick  !byte $13, $14, $15, $16, $19   ; File Library, Games, Art Gallery, SID Music, Internet
NOPICK_N = * - nopick
s_np_title +pstr "Not on the C65"
s_np_text  +pstr "This area needs pictures, sound or downloads, which this C65 client does not have."

; menu_mouse: a left press. C = 1 if the menu took it.
menu_mouse
        lda signed
        bne +
        clc
        rts
+       lda menu_open
        bmi mm_closed
        jsr dd_rect             ; in the drop-down: an item
        jsr in_r
        bcc mm_bar
        lda mouse_y
        sec
        sbc #MENU_H+2
        bcc mm_eat
        ldx #0                  ; row = (y - 13) / 10
-       cmp #10
        bcc +
        sbc #10
        inx
        bra -
+       txa
        jsr dd_item
        cmp #$ff
        beq mm_eat
        sta u4
        jsr is_sep
        beq mm_eat
        lda u4
        jsr menu_pick
        sec
        rts
mm_bar  lda mouse_y             ; on the bar: another title, or the same one closes
        cmp #MENU_H
        bcs mm_shut
        jsr title_at
        cmp #$ff
        beq mm_shut
        cmp menu_open
        beq mm_shut
        jsr menu_show
        lda #1                  ; (a release on an item picks it)
        sta menu_drag
        sec
        rts
mm_shut jsr menu_close
mm_eat  sec
        rts
mm_closed
        lda mouse_y
        cmp #MENU_H
        bcs +
        jsr title_at
        cmp #$ff
        beq mm_eat
        jsr menu_show
        lda #1                  ; (a release on an item picks it)
        sta menu_drag
        sec
        rts
+       clc
        rts

; menu_key: A = key. C = 1 if the menu took it.
menu_key
        sta u0
        lda signed
        bne +
        clc
        rts
+       lda u0
        cmp #K_F1
        bne +
        lda menu_open
        bpl mk_shut
        lda #0                  ; the first title (entry 0, MegaNet)
        jsr mk_next_title
        jsr menu_show
        sec
        rts
+       lda menu_open
        bpl +
        clc
        rts
+       lda u0
        cmp #K_ESC
        beq mk_shut
        cmp #K_RIGHT
        bne +
        ldx menu_open
        inx
        txa
        jsr mk_next_title
        jsr menu_show
        sec
        rts
+       cmp #K_LEFT
        bne +
        jsr mk_prev_title
        jsr menu_show
        sec
        rts
+       cmp #K_DOWN
        bne +
        jsr mk_down
        sec
        rts
+       cmp #K_UP
        bne +
        jsr mk_up
        sec
        rts
+       cmp #K_RET
        bne mk_eat
        lda menu_hi
        cmp #$ff
        beq mk_eat
        jsr menu_pick
mk_eat  sec
        rts
mk_shut jsr menu_close
        sec
        rts

; mk_next_title: A = start entry -> A = the first title at or after it (wrapping).
mk_next_title
        tax
-       cpx mn_n
        bcc +
        ldx #0
+       lda mn_par,x
        beq +
        inx
        bra -
+       txa
        rts
; mk_prev_title: A = the title before menu_open (wrapping).
mk_prev_title
        ldx menu_open
-       dex
        bpl +
        ldx mn_n
        dex
+       lda mn_par,x
        bne -
        txa
        rts

; mk_down / mk_up: the next / previous item (separators skipped), drawn.
mk_down
        ldx menu_hi             ; ($FF: from the first)
md_lp   inx
        cpx mn_n
        bcs mk_out
        ldy menu_open
        lda mn_par,x
        cmp mn_id,y
        bne md_lp
        jsr sep_x
        beq md_lp
        bra mk_set
mk_up
        ldx menu_hi
        cpx #$ff
        beq mk_out
mu_lp   dex
        bmi mk_out
        ldy menu_open
        lda mn_par,x
        cmp mn_id,y
        bne mu_lp
        jsr sep_x
        beq mu_lp
mk_set  txa
        jmp hi_set
mk_out  rts

; sep_x: entry X a separator? Z = 1 yes. Keeps X.
sep_x
        stx u5
        txa
        jsr is_sep
        php
        ldx u5
        plp
        rts

; row_rect: R = the drop-down row at ty (inside the frame, 2 pixels in). Uses A.
row_rect
        jsr dd_rect
        clc
        lda rx
        adc #2
        sta rx
        bcc +
        inc rx+1
+       sec
        lda rw
        sbc #4
        sta rw
        bcs +
        dec rw+1
+       lda ty
        sta ry
        lda #10
        sta rh
        rts

; hi_set: A = the entry to highlight ($FF none); only the old and the new row are drawn.
hi_set
        cmp menu_hi
        bne +
        rts
+       ldx menu_hi
        sta menu_hi
        phx
        jsr clip_push
        jsr clip_full
        pla
        cmp #$ff
        beq +
        sta dd_only
        jsr dd_paint
+       lda menu_hi
        cmp #$ff
        beq +
        sta dd_only
        jsr dd_paint
+       lda #$ff
        sta dd_only
        jmp clip_pop
dd_only !byte $ff               ; dd_paint: $FF all, else only this entry's row

; menu_hover: from the main loop. While a menu is open and the pointer has moved: over
; another title, that menu opens; over an item, it is highlighted; elsewhere the highlight
; goes. A pointer that does not move leaves the keyboard's highlight alone.
menu_hover
        lda menu_open
        bpl +
        rts
+       lda mouse_x
        cmp hv_x
        bne +
        lda mouse_x+1
        cmp hv_x+1
        bne +
        lda mouse_y
        cmp hv_y
        bne +
        rts
+       lda mouse_x
        sta hv_x
        lda mouse_x+1
        sta hv_x+1
        lda mouse_y
        sta hv_y
        cmp #MENU_H             ; on the bar: another title opens
        bcs +
        jsr title_at
        cmp #$ff
        beq hv_none
        cmp menu_open
        beq hv_none
        jmp menu_show
+       jsr hv_item
        jmp hi_set
hv_none lda #$ff
        jmp hi_set
hv_x    !word $ffff
hv_y    !byte $ff

; hv_item: A = the item entry under the pointer, $FF none (or a separator). Uses everything.
hv_item
        jsr dd_rect
        jsr in_r
        bcc hi_no
        lda mouse_y
        sec
        sbc #MENU_H+2
        bcc hi_no
        ldx #0                  ; row = (y - 13) / 10
-       cmp #10
        bcc +
        sbc #10
        inx
        bra -
+       txa
        jsr dd_item
        cmp #$ff
        beq hi_no
        sta u4
        jsr is_sep
        beq hi_no
        lda u4
        rts
hi_no   lda #$ff
        rts

; menu_release: the left button let go. After a press that opened a menu, a release on an
; item picks it (press, drag, release). C = 1 if taken.
menu_release
        lda menu_drag
        bne +
        clc
        rts
+       lda #0
        sta menu_drag
        lda menu_open
        bmi +
        jsr hv_item
        cmp #$ff
        beq +
        jsr menu_pick
        sec
        rts
+       clc
        rts
menu_drag !byte 0               ; 1: the button is still down from the press that opened it
