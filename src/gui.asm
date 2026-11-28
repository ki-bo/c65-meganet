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
;  gadget kinds (protocol values)
K_IMAGE    = 10
K_GROUP    = 11
K_DROPDOWN = 12
K_EDIT     = 13

GF_DEFAULT  = $01
GF_DISABLED = $02
GF_CENTRE   = $10
GF_BOLD     = $40
;  gadget flags (GF_*) and window flags (WF_*)
GF_LONG     = $80
WF_CLOSE    = $01
WF_MODAL    = $02
WF_BARE     = $80               ; client only (the pop-up list): no title bar, a 2-pixel frame,
                                ; the client area at (x + 2, y + 2), outer size (w + 4) x (h + 4)

; window table (slot 0-7)
w_used  = $c000
w_id    = $c008
;  window table: one byte per slot, one 8-byte row each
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
w_pend  = $c060                 ; 1: shown at WIN_DONE, drawn at the next quiet moment
oc_a    = $c068                 ; occlusion: the pieces (OCN x 6 bytes, see redraw_r)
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
;  gadget table, GMAX entries per column; scratch parameters of win_new / gad_new follow
g_vh    = $c5c0
g_scr   = $c600                 ; text box: first character shown
g_car   = $c640                 ; text box: caret position

; parameters of win_new / gad_new
;  parameters of win_new / gad_new (filled by the caller)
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

; gui_init: empty tables. Uses A, X.
gui_init
        ldx #WMAX-1             ; all window slots
        lda #0
-       sta w_used,x            ; slot unused
        dex
        bpl -
        sta zcount              ; empty z-list
        ldx #GMAX-1             ; all gadget slots
        lda #$ff
-       sta g_win,x             ; gadget slot free
        dex
        bpl -
        sta focus_g             ; no focus
        sta press_g             ; no pressed button
        rts

; ---- tables ------------------------------------------------------------------------
; win_find: A = window id -> X = slot, C = 1 if found. Uses A, X.
win_find
        ldx #WMAX-1             ; search all slots from the top
-       ldy w_used,x            ; slot in use?
        beq +
        cmp w_id,x              ; id matches?
        beq ++
+       dex
        bpl -
        clc                     ; not found
        rts
++      sec                     ; found, X = slot
        rts

; win_new: a window from p_id, p_x, p_y, p_w, p_h, p_fl (a window with the same id is
; replaced: its gadgets go). X = slot, C = 1 if no slot is free. Not shown yet.
; Uses A, X, Y.
win_new
        lda p_id                ; id of the window to make
        jsr win_find
        bcc +                   ; none with that id: look for a free slot
        stx wi
        jsr win_unlink          ; the old one off the screen list, its gadgets freed
        ldx wi
        bra wn_set              ; reuse the slot
+       ldx #0
-       lda w_used,x            ; first unused slot
        beq wn_set
        inx
        cpx #WMAX
        bne -
        sec                     ; no slot free
        rts
wn_set  lda #1                  ; mark the slot used, not yet drawn
        sta w_used,x
        lda #0
        sta w_done,x            ; not shown
        sta w_pend,x
        lda p_id
        sta w_id,x              ; copy the parameters into the slot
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
        stx wi                  ; remember the slot
        jsr w_title_ptr         ; empty title
        lda #0
        tay
        sta (gptr),y            ; empty title
        ldx wi                  ; X = slot again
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
        beq -                   ; dropped: do not copy
        sta zlist,y             ; keep: compact down
        iny
        bra -
+       sty zcount              ; new length
        ldx #GMAX-1             ; free every gadget of this window
-       lda g_win,x
        cmp wi
        bne +
        jsr gad_free            ; frees focus and press as well
+       dex
        bpl -
        rts

; gad_free: free gadget X (its store, the focus and press on it). Keeps X. Uses A, Y.
gad_free
        lda #$ff                ; slot free
        sta g_win,x
        cpx focus_g             ; focus was on this gadget: none now
        bne +
        sta focus_g
+       cpx press_g             ; likewise for the press
        bne +
        sta press_g
+       lda #0
        sta g_dirty,x           ; not dirty any more
        jmp st_free             ; release its stored text

; win_hide: take window wi off the screen but keep it (and its gadgets). Uses everything.
win_hide
        jsr w_rect              ; rectangle of the window
        jsr r_save              ; save the area it covers
        jsr win_unz             ; off the z-list
        ldx wi
        lda #0
        sta w_done,x            ; no longer drawn
        jsr r_restore           ; restore the saved area
        jmp redraw_r            ; redraw whatever lies below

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
-       lda g_win,x             ; first free gadget
        cmp #$ff
        beq +
        inx
        cpx #GMAX
        bne -
        sec
        rts
+       lda wi                  ; slot found: store the window it belongs to
        sta g_win,x
        lda p_id                ; copy the parameters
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
        lda #0                  ; value 0, no scroll, caret at 0, clean
        sta g_vl,x
        sta g_vh,x
        sta g_scr,x
        sta g_car,x
        sta g_dirty,x
        sta g_scrh,x
        sta g_dok,x
        lda #$ff                ; no style, no colour yet
        sta g_st,x
        sta g_c0,x
        stx gi                  ; remember the index
        jsr g_buf               ; text buffer pointer
        lda #0
        tay
        sta (gptr),y            ; empty text
        ldx gi
        clc
        rts

; gad_find: slot wi, A = gadget id -> X = gadget index, C = 1 if found. Uses A, X.
gad_find
        sta u7                  ; keep the id
        ldx #GMAX-1
-       lda g_win,x             ; gadgets of this window only
        cmp wi
        bne +
        lda g_id,x
        cmp u7                  ; id matches?
        beq ++
+       dex
        bpl -
        clc
        rts
++      sec                     ; found, X = gadget
        rts

; g_buf: gi -> gptr = its text buffer (GTEXT + gi * 128). Uses A.
g_buf
        lda gi                  ; gi * 128 as a 16-bit offset: high byte = gi / 2
        lsr
        pha
        lda #0                  ; low byte = (gi & 1) * 128
        ror
        sta gptr
        pla
        clc
        adc #>GTEXT             ; plus the base of the text buffers
        sta gptr+1
        rts

; set_ps: copy the length-prefixed string at sptr to gptr, at most A characters.
; Uses A, Y, u6.
set_ps
        sta u6                  ; maximum length
        ldy #0
        lda (sptr),y            ; source length
        cmp u6                  ; longer than the maximum?
        bcc +
        lda u6                  ; cut to the maximum
+       sta (gptr),y            ; store the length
        tay                     ; count of characters to copy
        beq +
-       lda (sptr),y            ; copy backwards
        sta (gptr),y
        dey
        bne -
+       rts

; ---- geometry --------------------------------------------------------------------------
; w_rect: wi -> R = the window's outer rectangle (a bare window: its frame only). Uses A, X.
w_rect
        ldx wi
        lda w_xl,x              ; window origin and size into R
        sta rx
        lda w_xh,x
        sta rx+1
        lda w_y,x
        sta ry
        lda w_fl,x              ; bit 7: bare window
        bmi +
        clc
        lda w_wl,x
        adc #8                  ; width + 8 (bevel and borders)
        sta rw
        lda w_wh,x
        adc #0
        sta rw+1
        lda w_h,x
        clc                     ; height + 18 (title bar and borders)
        adc #18
        sta rh
        rts
+       clc                     ; bare: (w + 4) x (h + 4)
        lda w_wl,x
        adc #4
        sta rw
        lda w_wh,x
        adc #0
        sta rw+1
        lda w_h,x               ; height + 4
        clc
        adc #4
        sta rh
        rts

; w_org: wi -> ax, ay = the client area's origin. Uses A, X.
w_org
        ldx wi
        lda w_fl,x              ; frame and title: (4, 14) in; bare: (2, 2)
        bmi +
        lda #4
        sta ay
        lda #14
        bra ++
+       lda #2
        sta ay
++      clc
        adc w_y,x
        pha                     ; ay now holds the client x offset; keep the y offset on the stack
        clc
        lda w_xl,x              ; ax = window x + x offset
        adc ay
        sta ax
        lda w_xh,x
        adc #0
        sta ax+1
        pla                     ; ay = window y + y offset
        sta ay
        rts

; g_rect: gi -> wi = its window, ax/ay, R = the gadget's screen rectangle. Uses A, X.
g_rect
        ldx gi                  ; gadget's window and its client origin
        lda g_win,x
        sta wi
        jsr w_org
        ldx gi
        clc
        lda ax                  ; screen x = client origin x + gadget x
        adc g_xl,x
        sta rx
        lda ax+1
        adc g_xh,x
        sta rx+1
        lda ay                  ; screen y = client origin y + gadget y
        clc
        adc g_y,x
        sta ry
        lda g_wl,x              ; size of the gadget
        sta rw
        lda g_wh,x
        sta rw+1
        lda g_h,x
        sta rh
        rts

; in_r: is the mouse (mouse_x, mouse_y) inside R? C = 1 yes. Uses A.
in_r
        lda mouse_x             ; mouse x minus R.x (16 bit)
        cmp rx
        lda mouse_x+1
        sbc rx+1
        bcc in_no               ; left of R
        clc
        lda rx                  ; right edge = R.x + R.w
        adc rw
        sta u6
        lda rx+1
        adc rw+1
        sta u7
        lda mouse_x             ; mouse x minus right edge
        cmp u6
        lda mouse_x+1
        sbc u7
        bcs in_no               ; at or right of the right edge
        lda mouse_y             ; mouse y minus R.y
        cmp ry
        bcc in_no
        sec
        sbc ry
        cmp rh                  ; inside if less than the height
        bcs in_no
        sec                     ; inside
        rts
in_no   clc                     ; outside
        rts

; ---- drawing ------------------------------------------------------------------------------
; desktop_draw: the backdrop (black, the logo) inside the clip rectangle.
desktop_draw
        lda #0                  ; whole screen
        sta rx
        sta rx+1
        sta ry
        lda #<SCR_W
        sta rw
        lda #>SCR_W
        sta rw+1
        lda #SCR_H
        sta rh
        lda #C_BLACK            ; black backdrop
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
        lda #C_NAVY             ; navy shadow first
        sta fgc
        jsr big_text
        lda #<(320 - 11 * 16 - 2) ; the white text 2 px up and left of it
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
        jmp big_text            ; tail call: draw the white text
s_logo  !text "C65 MegaNet"

; redraw_r: draw everything (desktop, windows bottom to top) inside R. Uses everything.
; Each window, and the desktop, only where nothing drawn after it covers it (occlusion,
; below): no pixel is drawn twice.
redraw_r
        jsr clip_push           ; keep the caller's clip
        jsr clip_to_r           ; clip = R
        bcs rr_out              ; empty: nothing to draw
        ldx #5                  ; the outer clip, also the desktop's whole piece
-       lda clip_x0,x
        sta oc_c,x
        sta gx0,x
        dex
        bpl -
        jsr oc_from_g           ; pieces = the whole clip
        ldx #0                  ; the desktop: under every window
        jsr oc_above
        lda #1
        sta oc_desk             ; paint the desktop
        jsr oc_paint
        lda #0                  ; then each window bottom to top
        sta u5
-       lda u5
        cmp zcount
        beq +
        ldx u5
        ldy zlist,x             ; slot of window zlist[u5]
        lda w_pend,y            ; 1 if it waits for its quiet moment
        and oc_skp              ; ... and only then left out: while the old pictures are erased
        bne ++                  ; (oc_skp = 1) the waiting windows are drawn later, not twice
        jsr oc_win              ; window zlist[u5], where visible
++      inc u5
        bra -
+       jsr toast_paint         ; toast on top of the windows
        lda signed              ; menu bar only after sign-on
        beq rr_out
        jsr bar_paint
rr_out  jmp clip_pop            ; restore the caller's clip

; ---- occlusion ------------------------------------------------------------------------------
; A window (or the desktop) is drawn piece by piece: its rectangle inside the outer clip
; (oc_c), minus the rectangles of everything drawn after it (the windows above it, the toast,
; the bar). A rectangle minus a rectangle leaves at most 4 pieces (the bands above and below,
; left and right). Pieces are 6 bytes in the layout of G and of the clip: x0, x1 (words), y0,
; y1. More than OCN pieces: the whole rectangle instead (still correct, back to front).
OCN     = 16
oc_b    = $0e80                 ; the next list while subtracting
oc_c    !fill 6, 0              ; the outer clip
oc_base !fill 6, 0              ; the whole rectangle
oc_o    !fill 6, 0              ; the rectangle taken away
oc_p    !fill 6, 0              ; a piece
oc_e    !fill 6, 0              ; a new piece
oc_na   !byte 0                 ; bytes of pieces in oc_a (6 a piece)
oc_nb   !byte 0
oc_i    !byte 0
oc_j    !byte 0
oc_y0   !byte 0
oc_y1   !byte 0
oc_ovf  !byte 0
oc_desk !byte 0                 ; oc_paint draws: 1 the desktop, 0 window wi
oc_skp  !byte 0                 ; 1: redraw_r leaves out the windows waiting to be drawn (ghost_erase)

; oc_from_g: the pieces = G alone. Uses A, X.
oc_from_g                       ; G is the one piece
        ldx #5
-       lda gx0,x
        sta oc_a,x              ; also keep it as the whole rectangle
        sta oc_base,x
        dex
        bpl -
        lda #6                  ; one piece of 6 bytes
        sta oc_na
        lda #0                  ; no overflow
        sta oc_ovf
        rts

; oc_win: window zlist[u5] drawn where nothing above covers it. Uses everything but u5.
oc_win
        ldx u5                  ; window at z position u5
        lda zlist,x
        sta wi
        jsr w_rect              ; its outer rectangle as G
        jsr r_to_g
        jsr g_clip              ; inside the outer clip (the current one)
        bcc +                   ; nothing visible: done
        rts
+       jsr oc_from_g           ; the piece list = G
        ldx u5                  ; subtract everything above this window
        inx
        jsr oc_above
        ldx u5
        lda zlist,x
        sta wi
        lda #0
        sta oc_desk             ; paint a window, not the desktop
        ; fall through
; oc_paint: the desktop or window wi in each piece, then the outer clip back. Uses everything.
oc_paint
        lda oc_ovf              ; after an overflow: use the whole rectangle
        beq +
        ldx #5
-       lda oc_base,x
        sta oc_a,x
        dex
        bpl -
        lda #6
        sta oc_na
+       lda #0                  ; start with the first piece
        sta oc_i
op_next lda oc_i                ; next piece, until all done
        cmp oc_na
        bcs op_done
        tax                     ; X = byte offset of the piece
        ldy #0
-       lda oc_a,x              ; piece into the clip
        sta clip_x0,y
        inx
        iny
        cpy #6
        bne -
        stx oc_i                ; keep the position for the next piece
        jsr clip_set            ; activate the clip
        lda oc_desk             ; desktop or window
        beq +
        jsr desktop_draw        ; desktop piece
        bra op_next
+       jsr win_draw            ; window piece
        bra op_next
op_done ldx #5                  ; put the outer clip back
-       lda oc_c,x
        sta clip_x0,x
        dex
        bpl -
        jmp clip_set

; oc_above: take away the windows zlist[X..] and what is drawn after the windows (the toast,
; the bar). Uses A, X, Y, wi.
oc_above
-       cpx zcount              ; every window from z position X up
        bcs +
        stx oc_j                ; keep the position (oc_sub_g changes X)
        lda zlist,x
        sta wi
        jsr w_rect
        jsr r_to_g
        jsr oc_sub_g            ; take its rectangle off the pieces
        ldx oc_j
        inx
        bra -
+       lda signed              ; the bar
        beq +
        lda #0
        sta gx0
        sta gx0+1
        sta gy0
        lda #<SCR_W
        sta gx1
        lda #>SCR_W
        sta gx1+1
        lda #MENU_H             ; bar height
        sta gy1
        jsr oc_sub_g
+       lda toast_t             ; the toast
        ora toast_t+1
        beq +
        jsr toast_rect
        jsr r_to_g              ; its rectangle as G
        jmp oc_sub_g            ; tail call
+       rts

; oc_sub_g: take G away from every piece. Uses A, X, Y.
oc_sub_g
        ldx #5                  ; O = G, the rectangle to take away
-       lda gx0,x
        sta oc_o,x
        dex
        bpl -
        lda #0
        sta oc_nb               ; new list empty
        sta oc_i                ; walk the old list
os_next lda oc_i
        cmp oc_na
        lbcs os_done
        tax                     ; X = piece offset
        ldy #0                  ; piece into oc_p
-       lda oc_a,x
        sta oc_p,y
        inx
        iny
        cpy #6
        bne -
        stx oc_i
        lda oc_o                ; apart (O.x0 >= P.x1, P.x0 >= O.x1, O.y0 >= P.y1 or
        cmp oc_p+2              ; P.y0 >= O.y1): the piece stays
        lda oc_o+1
        sbc oc_p+3
        lbcs os_keep
        lda oc_p
        cmp oc_o+2
        lda oc_p+1
        sbc oc_o+3
        lbcs os_keep
        lda oc_o+4
        cmp oc_p+5
        lbcs os_keep
        lda oc_p+4
        cmp oc_o+5
        lbcs os_keep
        lda oc_p+4              ; above O: P.y0 .. O.y0
        sta oc_y0
        lda oc_o+4
        cmp oc_p+4
        beq +
        bcc +
        sta oc_y0
        sta oc_e+5
        lda oc_p+4
        sta oc_e+4
        jsr os_px
+       lda oc_p+5              ; below O: O.y1 .. P.y1
        sta oc_y1
        lda oc_o+5
        cmp oc_p+5
        bcs +
        sta oc_y1
        sta oc_e+4
        lda oc_p+5
        sta oc_e+5
        jsr os_px
+       lda oc_p                ; left of O: P.x0 .. O.x0 (rows y0 .. y1)
        cmp oc_o
        lda oc_p+1
        sbc oc_o+1
        bcs +
        lda oc_p
        sta oc_e
        lda oc_p+1
        sta oc_e+1
        lda oc_o
        sta oc_e+2
        lda oc_o+1
        sta oc_e+3
        jsr os_ym
+       lda oc_o+2              ; right of O: O.x1 .. P.x1
        cmp oc_p+2
        lda oc_o+3
        sbc oc_p+3
        lbcs os_next
        lda oc_o+2
        sta oc_e
        lda oc_o+3
        sta oc_e+1
        lda oc_p+2
        sta oc_e+2
        lda oc_p+3
        sta oc_e+3
        jsr os_ym
        lbra os_next
os_keep ldx #5                  ; no overlap: the piece stays whole
-       lda oc_p,x
        sta oc_e,x
        dex
        bpl -
        jsr os_emit
        lbra os_next
os_done ldx oc_nb               ; the new list
        stx oc_na
        beq +
-       dex
        lda oc_b,x
        sta oc_a,x
        cpx #0
        bne -
+       rts
os_px   ldx #3                  ; the new piece spans P's columns
-       lda oc_p,x
        sta oc_e,x
        dex
        bpl -
        bra os_emit
os_ym   lda oc_y0               ; the new piece spans the rows O and P share
        sta oc_e+4
        lda oc_y1
        sta oc_e+5
os_emit ldx oc_nb               ; oc_e to the new list (full: whole rectangles from now)
        cpx #OCN * 6
        bcc +
        lda #1
        sta oc_ovf
        rts
+       ldy #0
-       lda oc_e,y              ; copy the new piece to the next list
        sta oc_b,x
        inx
        iny
        cpy #6
        bne -
        stx oc_nb               ; list length
        rts

;  redraw_all: redraw the whole screen (R = screen, then redraw_r). Uses everything.
; redraw_all: the whole screen.
redraw_all
        lda #0                  ; R = whole screen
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
        jsr w_rect              ; outer rectangle
        lda #C_WHITE            ; white and black bevel (light top left, dark bottom right)
        ldx #C_BLACK
        jsr r_frame
        jsr r_inset             ; inside the bevel
        lda #C_GREY             ; grey face
        jsr r_fill
        ldx wi                  ; a bare window: no title bar
        lda w_fl,x
        lbmi wd_gads            ; bare window: no title bar
        jsr w_rect              ; title bar (x + 3, y + 3, w + 2, 10)
        clc
        lda rx
        adc #3
        sta rx
        bcc +                   ; carry into the high byte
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
+       lda #10                 ; bar height
        sta rh
        lda #C_NAVY             ; navy bar
        jsr r_fill
        jsr r_save              ; the title, clipped to the bar
        jsr clip_push
        jsr clip_to_r
        bcs wd_notitle          ; bar entirely outside the clip: no title
        clc                     ; text at bar x + 2
        lda rx
        adc #2
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        lda ry                  ; one pixel below the bar's top
        inc
        sta ty
        jsr w_title_ptr         ; title string
        lda gptr
        sta sptr
        lda gptr+1
        sta sptr+1
        lda #C_WHITE            ; white on navy, bold off
        sta fgc
        lda #C_NAVY
        sta bgc
        lda #1                  ; bold
        sta tflags
        jsr text_ps             ; draw the length-prefixed string
        lda #0                  ; bold off again
        sta tflags
wd_notitle
        jsr clip_pop            ; restore the clip and R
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
        stx gi                  ; g_draw works on gi
        jsr g_draw
+       inc u4                  ; next gadget
        lda u4
        cmp #GMAX
        bne -
        rts

; close_rect: wi -> R = its close box (12 x 8 at the right end of the title bar). Uses A, X.
;  close_rect: R = the close box of window wi. Uses A, X.
close_rect
        ldx wi
        clc
        lda w_xl,x              ; x + w + 8 - 8 = x + w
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

;  close_draw: the close box in R: a framed grey box with the close glyph. Uses everything.
close_draw
        lda #C_WHITE
        ldx #C_BLACK
        jsr r_frame
        jsr r_save              ; keep R for the glyph clip
        jsr r_inset
        lda #C_GREY
        jsr r_fill
        jsr clip_push           ; clip to the box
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
        lda #<s_closeg          ; one-character string
        sta sptr
        lda #>s_closeg
        sta sptr+1
        lda #1
        sta tlen
        lda #C_BLACK
        sta fgc
        lda #C_GREY
        sta bgc
        jsr draw_text           ; draw the glyph
+       jsr clip_pop            ; restore the clip
        jmp r_restore           ; restore R
s_closeg !byte G_CLOSE          ; the close glyph's character code

; g_draw: draw gadget gi inside the clip rectangle (and inside its own rectangle).
; Uses everything but gi, wi, u4, u5.
g_draw
        jsr g_rect              ; R = gadget rectangle
        jsr clip_push
        jsr clip_to_r           ; clip to it
        bcs gd_out
        jsr g_buf               ; text buffer pointer
        ldx gi
        lda g_kind,x            ; dispatch on the gadget kind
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
gd_out  jmp clip_pop            ; restore the clip

;  gd_text / gd_text_c: draw the gadget's text (gptr) in fgc on bgc at tx, or centred in R
; gd_text: the gadget's text (gptr) in fgc on bgc at tx (or centred in R when
; GF_CENTRE or A bit 7), vertically centred in R. Uses everything.
gd_text_c
        lda #$80
        bra +
gd_text lda #0                  ; A = 0: left aligned
+       sta u3                  ; u3 = centre flag
        ldx gi
        lda g_fl,x
        and #GF_BOLD            ; bold flag
        beq +
        lda #1
+       sta tflags
        lda g_fl,x              ; centre flag from the gadget
        and #GF_CENTRE
        ora u3
        sta u3
        lda gptr                ; source = length-prefixed text
        sta sptr
        lda gptr+1
        sta sptr+1
        ldy #0
        lda (sptr),y
        sta tlen                ; character count
        inw sptr                ; skip the length byte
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
        beq gt_draw             ; left aligned: use tx as given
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
        sec                     ; free width = rw - width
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
+       lsr u7                  ; half of it
        ror u6
        clc
        lda rx                  ; tx = rx + half
        adc u6
        sta tx
        lda rx+1
        adc u7
        sta tx+1
gt_draw jsr clip_push            ; clipped to R: a long text ends at the gadget's edge
        jsr clip_to_r
        bcs +
        jsr draw_text
+       jsr clip_pop
        lda #0
        sta tflags
        rts

;  gd_label: grey background, black text at the left edge.
gd_label
        lda #C_GREY
        jsr r_fill              ; clear the area
        lda rx
        sta tx
        lda rx+1
        sta tx+1
        lda #C_BLACK
        sta fgc
        lda #C_GREY
        sta bgc
        jsr gd_text             ; left aligned
        jmp gd_out              ; restore the clip

;  gd_button: bevelled grey button with centred text; sunken while pressed.
gd_button
        ldx gi
        lda g_fl,x
        and #GF_DEFAULT         ; default button
        beq +
        lda #C_BLACK            ; default button: an extra black outline
        tax
        jsr r_frame
        jsr r_inset
+       lda gi
        cmp press_g             ; pressed with the mouse?
        bne +
        lda #C_BLACK            ; held down: sunken
        ldx #C_WHITE
        bra ++
+       lda #C_WHITE            ; raised
        ldx #C_BLACK
++      jsr r_frame             ; bevel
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
+       lda #C_BLACK            ; black text
        sta fgc
        ldx gi
        jsr g_isdis             ; disabled?
        bcc +
        lda #C_WHITE            ; disabled: white text
        sta fgc
+       lda #C_GREY
        sta bgc
        jsr gd_text_c           ; centred text
        jmp gd_out

;  gd_textbox / password: white sunken field, text from the scroll position, caret when focused.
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
        lda rh                  ; centre the text row
        sec
        sbc #8
        bcs +
        lda #0
+       lsr
        clc
        adc ry
        sta ty
        ldx gi                  ; visible characters = length - scroll
        ldy #0
        lda (gptr),y
        sec
        sbc g_scr,x
        sta tlen
        lda #0                  ; tflags: not bold, not stars
        sta tflags
        lda g_kind,x            ; password: draw_text shows stars (tflags bit 1) instead
        cmp #K_PASSWORD
        bne +
        smb1 tflags             ; the characters are not read, only counted
+       clc                     ; source = text buffer + 1 + scroll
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
        jsr draw_text           ; draw the text
        lda #0                  ; tflags back to plain
        sta tflags
        lda gi
        cmp focus_g
        bne +
        ldx gi                  ; caret: a black line before character (car - scr)
        lda g_car,x             ; caret x = text x + (car - scr) * 8
        sec
        sbc g_scr,x
        sta u6
        lda #0
        sta u7
        asl u6                  ; times 8
        rol u7
        asl u6
        rol u7
        asl u6
        rol u7
        clc                     ; add the text start x
        lda u0
        adc u6
        sta rx
        lda u1
        adc u7
        sta rx+1
        lda rx                  ; one pixel left of the character
        bne ++
        dec rx+1
++      dec rx
        lda ty                  ; from one row above the text, 10 high
        dec
        sta ry
        lda #1                  ; 1 pixel wide
        sta rw
        lda #0
        sta rw+1
        lda #10
        sta rh
        lda #C_BLACK            ; black line
        jsr r_fill
+       jmp gd_out              ; restore the clip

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
        bne +                   ; at least one
        inc u6
+       ldx gi                  ; compare caret and scroll
        lda g_car,x
        cmp g_scr,x
        bcs +
        sta g_scr,x             ; caret left of the view
        rts
+       sec                     ; caret - scroll
        sbc g_scr,x
        cmp u6                  ; still inside the view?
        bcc +
        lda g_car,x             ; caret right of the view: scr = car - vis + 1
        sec
        sbc u6
        clc
        adc #1
        sta g_scr,x
+       rts

;  gd_check (check box and radio button): a 10 x 10 box with a mark when the value is set, text to the right.
gd_check
        lda #C_GREY
        jsr r_fill
        jsr r_save              ; keep R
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
        lda g_vl,x              ; value set?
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
        jsr clip_push           ; clipped to the box
        jsr clip_to_r
        bcs ++
        jsr draw_text
++      jsr clip_pop
+       jsr r_restore           ; back to the gadget's R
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
++      lda #C_NAVY             ; navy underline
        jsr r_fill
+       jmp gd_out
s_checkg !byte G_CHECK          ; the check glyph's character code

;  gd_group: a group box is drawn as an etched line (black over white) across the middle.
gd_group
        lda #C_GREY             ; an etched line across the middle
        jsr r_fill
        lda rh                  ; middle row
        lsr
        clc
        adc ry
        sta ry
        lda #1
        sta rh
        lda #C_BLACK
        jsr r_fill
        inc ry                  ; white line below the black one
        lda #C_WHITE
        jsr r_fill
        jmp gd_out

;  g_redraw is below
; g_redraw: draw gadget gi again where it shows. Uses everything.
g_redraw
        jsr g_rect
        ldx wi                  ; a window not shown, or not drawn yet: nothing
        lda w_done,x
        beq +
        lda w_pend,x
        beq ++
+       rts
++
        lda zcount              ; its window on top: the gadget alone
        beq +
        tax
        lda zlist-1,x           ; top window's slot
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
;  win_show: slot wi on top of the z-list and drawn. Uses everything.
win_show
        ldx wi
        lda #1                  ; mark shown
        sta w_done,x
        lda #0                  ; no longer pending
        sta w_pend,x
        jsr z_top               ; to the top of the z-list
        jsr clip_full           ; clip = whole screen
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
+       lda wi                  ; append wi as the top entry
        sta zlist,y
        iny
        sty zcount
        rts

; win_close: close slot wi and draw what was under it. Uses everything.
win_close
        jsr w_rect              ; its rectangle
        jsr r_save
        jsr win_unlink          ; off the z-list, gadgets freed
        ldx wi
        lda #0
        sta w_used,x            ; slot unused
        jsr r_restore           ; put the rectangle's saved background back
        jmp redraw_r            ; redraw what is under it

; top_slot: A = the top window's slot, C = 1 if there is none. Uses A, X.
top_slot
        ldx zcount              ; empty z-list: none
        bne +
        sec
        rts
+       lda zlist-1,x           ; last entry = top window
        clc
        rts

; ---- input ----------------------------------------------------------------------------------
; gui_mouse: call from the main loop: presses and releases of the left button.
gui_mouse
        lda mouse_btn           ; left button state
        and #1
        cmp mouse_was           ; changed since last time?
        bne +
        rts
+       sta mouse_was           ; remember the new state
        cmp #0
        lbeq gm_release         ; released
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
        phx                     ; X is destroyed by w_rect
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
        jsr in_r                ; pointer in the close box
        bcc +
        jmp ev_closed           ; tell the server the window is closed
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
gm_hit  ldx gi                  ; hit: disabled gadgets ignore it
        jsr g_isdis
        bcc +
        rts
+       ldx gi
        lda g_kind,x            ; by kind
        cmp #K_LISTBOX
        lbeq rows_click
        cmp #K_TEXTVIEW
        lbeq rows_click
        cmp #K_EDIT
        lbeq rows_click
        cmp #K_DROPDOWN
        bne +
        jsr focus_set           ; drop-down: focus it, open the pop-up list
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
gm_btn  lda gi                  ; button: pressed, answered at release
        sta press_g
        jmp g_redraw
gm_chk  jsr focus_set           ; check box and radio: focus and toggle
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
        jsr g_buf               ; text length limits the caret
        ldx gi
        lda u6
        clc
        adc g_scr,x
        ldy #0
        cmp (gptr),y
        bcc +
        lda (gptr),y
+       sta g_car,x
        jsr focus_set           ; focus on this box
        jmp g_redraw
;  release of the left button
gm_release
        jsr menu_release        ; press on a title, drag, release on an item
        bcc +
        rts
+       lda press_g             ; a held button: clicked if released over it
        cmp #$ff
        bne +
        rts
+       sta gi                  ; no longer pressed
        lda #$ff
        sta press_g
        jsr g_rect
        jsr in_r                ; still over the button?
        php                     ; keep the answer across the redraw
        jsr g_redraw            ; draw it raised again
        plp
        bcs +
        rts
+       jmp ev_click            ; click event for the button

;  focus_set: the focus to gi (the old focus and gi drawn again). Keeps gi.
; focus_set: the focus to gi (the old focus and gi drawn again). Keeps gi.
focus_set
        lda focus_g             ; already there: nothing
        cmp gi
        beq ++
        pha                     ; old focus
        lda gi
        sta focus_g
        pla
        cmp #$ff                ; none before
        beq +
        ldx gi
        phx
        sta gi                  ; old focus drawn without focus
        jsr g_redraw_f
        plx
        stx gi
+       jsr g_redraw_f          ; new focus drawn with it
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

;  chk_toggle: flip check box gi (a radio button too), draw it, report it to the owner window.
; chk_toggle: flip check box gi, draw it, report it.
chk_toggle
        ldx gi
        lda g_vl,x              ; toggle the value
        eor #1
        sta g_vl,x
        jsr g_redraw            ; draw it again
        jmp ev_select           ; tell the server or the app

; gui_key: A = key code. Text boxes, TAB, RETURN, space on buttons; the rest to app_key.
gui_key
        sta u0                  ; keep the key
        cmp #K_TAB              ; TAB: next gadget
        bne +
        jmp focus_next
+       cmp #K_BTAB             ; back-TAB: previous gadget
        bne +
        jmp focus_prev
+       ldx focus_g             ; no focus: RETURN and app keys only
        cpx #$ff
        lbeq gk_nofocus
        stx gi
        ldy g_win,x             ; a gadget of a window not shown (the connect window while
        lda w_done,y            ; signed on, a server window before WIN_DONE) takes no keys
        lbeq gk_nofocus
        lda g_kind,x            ; keys by the focused gadget's kind
        cmp #K_EDIT
        bne +
        lda u0
        jsr edit_key
        bcc gk_own              ; C = 0: the key was not used, go on below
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
;  gk_find: the first gadget of kind A in window slot u1 -> gi, C = 1 if there is one. Uses A, X, u2.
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
        clc                     ; none
        rts
++      stx gi                  ; found
        sec
        rts
gk_own  ldx focus_g             ; keys for gadgets that handle plain keys themselves
        stx gi
        lda g_kind,x
        cmp #K_TEXTBOX
        lbeq gk_text
        cmp #K_PASSWORD
        lbeq gk_text
        cmp #K_BUTTON
        bne +
        lda u0                  ; button: space or RETURN presses it
        cmp #' '
        beq gk_press
        cmp #K_RET
        beq gk_press
        bra gk_nofocus
+       cmp #K_CHECKBOX         ; check box and radio: space toggles
        beq +
        cmp #K_RADIO
        bne gk_nofocus
+       lda u0
        cmp #' '
        bne gk_nofocus
        jmp chk_toggle
gk_press                        ; a disabled button does nothing
        jsr g_isdis
        bcs +
        jmp ev_click            ; click event
+       rts
gk_nofocus                      ; no focus or key unused: RETURN presses the default button
        lda u0
        cmp #K_RET
        bne gk_app
gk_default                      ; RETURN: the default button of the top window
        jsr top_slot            ; top window
        bcs gk_app
        sta wi
        ldx #GMAX-1             ; find a default, enabled button in it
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
gk_app  lda u0                  ; any other key goes to the app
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
        ldy #0                  ; length + 1
        lda (gptr),y
        inc
        sta (gptr),y
        inc g_car,x             ; caret after the character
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
+       ldy #0                  ; length - 1
        lda (gptr),y
        dec
        sta (gptr),y
        dec g_car,x             ; caret one left
        bra gk_changed
gk_left lda g_car,x             ; caret left
        beq gk_done
        dec g_car,x
        bra gk_changed
gk_right                        ; caret right, at most the length
        lda g_car,x
        ldy #0
        cmp (gptr),y
        bcs gk_done
        inc g_car,x
        bra gk_changed
gk_home lda #0                  ; caret to the start
        sta g_car,x
gk_changed                      ; a text change: draw, mark the NEEDTEXT buttons and send dirty texts
        jsr g_redraw            ; text box drawn again
        ldx gi
        lda g_win,x
        sta wi
        jsr needtext_dirty      ; buttons that need text re-evaluated
        jmp flush_dirty         ; send the changed text
gk_done rts

;  focusable: gadget X can take the focus? Z = 1 no. Uses A.
; focusable: gadget X can take the focus? Z = 1 no. Uses A.
focusable
        lda g_fl,x              ; disabled: no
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
+       lda #0                  ; no
        rts
++      lda #1                  ; yes
        rts

;  focus_next / focus_prev: TAB order = table order inside the top window. u1 = step (+1 / -1).
; focus_next / focus_prev: TAB order = table order inside the top window.
focus_next
        lda #1
        bra +
focus_prev
        lda #$ff
+       sta u1                  ; step
        jsr top_slot            ; the top window
        bcs fn_out
        sta wi
        lda focus_g             ; none yet: start before 0 (next) or after GMAX-1 (prev)
        cmp #$ff
        bne +
        lda #GMAX-1             ; none yet: start before 0 (next) / after GMAX-1 (prev)
        ldy u1
        bpl +
        lda #0
+       sta u2                  ; u2 = position, u3 = steps left
        lda #GMAX
        sta u3
-       lda u2                  ; position + step, wrapped round the table
        clc
        adc u1
        bpl +
        lda #GMAX-1
+       cmp #GMAX
        bcc +
        lda #0
+       sta u2
        tax                     ; gadget of the top window?
        lda g_win,x
        cmp wi
        bne +
        jsr focusable           ; can take the focus?
        beq +
        stx gi
        jmp focus_set           ; focus it
+       dec u3                  ; try the next position, at most GMAX times
        bne -
fn_out  rts

;  events: route to the app for the client's own windows (id $F0 and up), else to the server side.
; ---- events -------------------------------------------------------------------------------------
; ev_click: button gi clicked. ev_select: check box gi changed. ev_closed: close box of wi.
;  ev_click: a button gi was clicked.
ev_click
        ldx gi
        lda g_win,x
        tax
        lda w_id,x
        cmp #$f0                ; client window?
        bcc +
        jmp app_click
+       jmp net_click
;  ev_select_u: a list row selected: u0/u1 = the row (u1 bit 7: double click)
ev_select_u                     ; a list: u0/u1 = the row (u1 bit 7: double)
        ldx gi
        lda g_win,x
        tax
        lda w_id,x
        cmp #$f0
        bcc +
        jmp app_select_u
+       jmp net_select_u
;  ev_select: a check box gi changed.
ev_select
        ldx gi
        lda g_win,x
        tax
        lda w_id,x
        cmp #$f0
        bcc +
        jmp app_select
+       jmp net_select
;  ev_closed: the close box of window wi was hit.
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
        phx                     ; keep X
        lda g_win,x
        sta gi_w
        ldx #GMAX-1             ; find that text box in the same window
-       lda g_win,x
        cmp gi_w
        bne +
        lda g_id,x
        cmp u7
        beq ++
+       dex
        bpl -
        plx                     ; not found: not disabled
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
        ldy gi_p                ; patch the address of the load below
        sty gi_l+1
        sta gi_l+2
gi_l    lda $ffff               ; (address patched above)
        plx
        cmp #0                  ; empty: disabled
        beq gi_yes
gi_no   clc
        rts
gi_yes  sec
        rts
gi_w    !byte 0                 ; window of the gadget being tested
gi_p    !word 0                 ; text buffer pointer scratch

;  (marks every NEEDTEXT button of window wi dirty so that flush_dirty draws it again)
; needtext_dirty: every NEEDTEXT button of window wi drawn again later. Uses A, X.
needtext_dirty
        ldx #GMAX-1
-       lda g_win,x
        cmp wi
        bne +
        lda g_fl,x
        and #GF_NEEDTEXT
        beq +
        lda #1                  ; dirty, drawn at the next flush
        sta g_dirty,x
+       dex
        bpl -
        rts

; focus_top: the focus into the top window: kept if it is there already, else its first
; text box, else its first focusable gadget, else none. Uses everything.
focus_top
        jsr top_slot            ; top window
        bcc +
        lda #$ff                ; none: no focus
        sta focus_g
        rts
+       sta wi
        ldx focus_g             ; focus already inside the top window: keep it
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
        ldx #0                  ; else the first gadget that can take the focus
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

; flush_dirty: draw every dirty gadget of a shown window. Uses everything. Its own counter
; (fd_i): a gadget whose window is not on top is drawn by redraw_r, whose win_draw counts
; through the gadgets in u4.
flush_dirty
        lda menu_open           ; not while a menu is open (it would be drawn over)
        bmi +
        rts
+       jsr pend_draw           ; draw windows waiting for their quiet moment first
        lda #0
        sta fd_i                ; walk all gadgets
-       ldx fd_i
        lda g_dirty,x           ; dirty?
        beq +
        pha                     ; clear the mark, keep its value (1 all, 2 rows only)
        lda #0
        sta g_dirty,x
        pla
        ldy g_win,x             ; gadget still in use?
        cpy #$ff
        beq +
        stx gi
        cmp #2                  ; 2: only rows, a move or the thumb changed
        bne fd_all
        jsr rows_redraw         ; redraw the rows only
        bra +
fd_all  jsr g_redraw            ; the whole gadget
+       inc fd_i
        lda fd_i
        cmp #GMAX
        bcc -
        rts
fd_i    !byte 0

; pend_start: a window (or a ghost) now waits for the quiet moment; the 16-frame limit counts from
; the first. Uses A.
pend_start
        lda pend_on
        bne +                   ; already waiting: the first one's frame stays
        inc pend_on
        lda frames
        sta pend_t
+       rts

; ghost_add: window wi, shown and drawn, is being reopened in place: its picture stays on the screen
; and its rectangle is kept in the ghost list (6 bytes: R); pend_draw erases it once the new window
; is drawn. With the list full the old window is erased at once. Uses everything.
GH_MAX  = 4                     ; ghosts kept
gh_n    !byte 0                 ; bytes in gh_r (6 a ghost)
gh_r    !fill GH_MAX * 6, 0     ; the rectangles: rx, ry, rw, rh in the layout of R
ghost_add
        jsr w_rect              ; R = the old window's outer rectangle
        ldx gh_n
        cpx #GH_MAX * 6         ; list full?
        bcc +
        jmp win_close           ; yes: erase at once (the slot is freed, win_new takes a new one)
+       ldy #0
-       lda rx,y                ; R into the list (B = 0: rx,y is absolute here, no zp,y form)
        sta gh_r,x
        inx
        iny
        cpy #6
        bne -
        stx gh_n
        jmp pend_start          ; the erase waits for the quiet moment, at most 16 frames

; ghost_erase: every ghost rectangle redrawn (desktop and the windows under it), leaving out the
; windows that wait to be drawn: where a new window will cover the old picture nothing is painted
; (redraw_r subtracts every window, waiting ones too). Uses everything.
ghost_erase
        lda #1
        sta oc_skp              ; redraw_r skips the waiting windows
-       lda gh_n                ; last ghost first
        beq +
        sec
        sbc #6
        sta gh_n
        tax
        ldy #0
--      lda gh_r,x              ; the ghost into R
        sta rx,y                ; (B = 0: absolute)
        inx
        iny
        cpy #6
        bne --
        jsr redraw_r
        bra -
+       lda #0
        sta oc_skp
        rts

; pend_draw: the windows shown since the last quiet moment (WIN_DONE), bottom to top, each
; where nothing above covers it; their gadgets are then drawn and not dirty. Only once the
; server has been silent for 2 frames (a burst of windows is drawn once, in its final order),
; or 16 frames after the first. Uses everything.
pend_on !byte 0                 ; 1: a window waits (m_windone)
pend_t  !byte 0                 ; the frame of the first
pend_draw
        lda pend_on
        bne +
        rts
+       lda frames              ; at least 16 frames since the first window waited: draw now
        sec
        sbc pend_t
        cmp #16
        bcs +
        lda frames              ; else only when the server has been silent for 2 frames
        sec
        sbc last_rx
        cmp #2
        bcs +
        rts
+       lda #0                  ; draw now: nothing waits any more
        sta pend_on
        jsr ghost_erase         ; the old pictures of reopened windows go, only where the new ones do not cover
        lda #0
        sta u5                  ; (redraw_r used u5) each window bottom to top
pd_next lda u5                  ; each window bottom to top
        cmp zcount
        bcs pd_out
        tax
        ldy zlist,x             ; slot of the window
        lda w_pend,y            ; waiting?
        beq pd_inc
        lda #0
        sta w_pend,y
        jsr clip_push           ; clip to the whole screen, draw where nothing above covers
        jsr clip_full
        ldx #5
-       lda clip_x0,x
        sta oc_c,x
        dex
        bpl -
        jsr oc_win
        jsr clip_pop
        ldx u5                  ; its gadgets are drawn by then: clear their dirty marks
        lda zlist,x
        sta oc_j
        ldx #GMAX-1
-       lda g_win,x
        cmp oc_j
        bne +
        lda #0
        sta g_dirty,x
+       dex
        bpl -
pd_inc  inc u5
        bra pd_next
pd_out  rts

; ---- list boxes and text views (drawing and scrolling: rows.asm) -----------------------------
; sb_box: a raised box R with glyph A (0: none). Uses everything but v-registers.
;  sb_box (in: A = glyph, 0 for none)
sb_box
        sta u2                  ; keep the glyph (its address is the text)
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
        lda #<u2                ; the glyph byte itself is the one-character string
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

;  mul8: A * X -> t1:t0 (16 bit, shift-free repeated addition). Uses A, X, t2.
; mul8: A * X -> t1:t0. Uses A, X, t2.
mul8
        sta t2
        lda #0
        sta t0
        sta t1
        txa
        beq +
-       clc                     ; add A X times
        lda t0
        adc t2
        sta t0
        bcc ++
        inc t1
++      dex
        bne -
+       rts

;  div16_8: t1:t0 / X -> A (quotient by repeated subtraction, at most 255; t1:t0 is left as the remainder). Uses A, X, Y, t2.
; div16_8: t1:t0 / X -> A (quotient, at most 255). Uses A, Y.
div16_8
        stx t2
        ldy #0
-       lda t0                  ; subtract X from t1:t0
        sec
        sbc t2
        tax
        lda t1
        sbc #0
        bcc +                   ; went below zero: done
        sta t1
        stx t0
        iny                     ; count one more
        bne -
        dey                     ; Y wrapped from 256: take 255
+       tya                     ; quotient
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
        cmp #25                 ; within 25 frames
        bcs +
        lda #$80                ; double click
        sta lp_dbl
+       lda lp_row              ; remember this press for the next one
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
        ldx gi                  ; the selection is the row, value high byte 0 = selected
        lda lp_row
        sta g_vl,x
        lda #0
        sta g_vh,x
        jsr list_show_sel       ; scroll it into view
        jsr rows_redraw         ; the old and the new row, or a move
        lda lp_row              ; report it as row u0, double flag u1
        sta u0
        lda lp_dbl
        sta u1
        jmp ev_select_u
;  list_pick state
lp_row  !byte 0                 ; list_pick: the row
lp_dbl  !byte 0                 ; and $80 for a double click
lp_mouse !byte 0                ; 1: by the mouse
dbl_row !byte $ff
dbl_g   !byte $ff
dbl_t   !byte 0

; list_show_sel: scroll list gi so that its selection shows. Uses A, X, t4, u6.
list_show_sel
        jsr rows_vis            ; rows visible
        sta u6
        ldx gi
        lda g_vl,x
        cmp g_scr,x             ; selection above the view: scroll up to it
        bcs +
        sta g_scr,x
        rts
+       sec                     ; selection below the view: scroll so it is the last row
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
        ldx gi                  ; gadget's string store
        ldy g_st,x              ; none: no keys
        cpy #$ff
        beq lk_no
        sta u2
        lda st_count,y          ; number of rows
        beq lk_no
        sta u3                  ; rows
        lda u2                  ; only these keys
        cmp #K_HOME
        beq +
        cmp #K_UP
        beq +
        cmp #K_DOWN
        bne lk_no
+       lda g_vh,x              ; nothing selected yet (high byte set): the first row
        beq +
        lda #0                  ; nothing selected yet: the first row
        bra lk_set
+       lda u2
        cmp #K_HOME
        bne +
        lda #0
        bra lk_set
+       cmp #K_UP               ; UP: one row up, stays at 0
        bne +
        lda g_vl,x
        beq lk_yes
        dec
        bra lk_set
+       cmp #K_DOWN             ; DOWN: one row down, stays at the last
        bne lk_no
        lda g_vl,x
        inc
        cmp u3
        bcs lk_yes
lk_set  sta lp_row              ; select it, by keyboard
        lda #0
        sta lp_dbl
        sta lp_mouse
        jsr list_pick
lk_yes  sec                     ; key used
        rts
lk_no   clc                     ; key not used
        rts

;  gd_progress: sunken white box, navy bar from the left, width = value (0-100) per cent of the inside.
; gd_progress: sunken white, navy from the left: value (0-100) per cent.
gd_progress
        lda #C_BLACK
        ldx #C_WHITE
        jsr r_frame
        jsr r_inset
        lda #C_WHITE
        jsr r_fill
        ldx gi                  ; w / 4 (at most 157) * value / 25
        ldy g_vl,x
        cpy #101                ; value above 100: 100
        bcc +
        ldy #100
+       tya
        tax
        lda rw                  ; w / 4 again
        lsr rw+1
        ror
        lsr rw+1
        ror
        jsr mul8                ; w / 4 * value
        ldx #25                 ; / 25: w / 4 * value / 25 = w * value / 100
        jsr div16_8
        sta rw                  ; at most 157 * 4: wider than a byte when * 4
        lda #0
        sta rw+1
        asl rw                  ; times 4 (the bar's width in pixels)
        rol rw+1
        asl rw
        rol rw+1
        lda #C_NAVY
        jsr r_fill
        jmp gd_out
