; -----------------------------------------------------------------------------
; The application: the connect window (the client's own window $F0) and the hooks
; of the GUI and the modem.
; -----------------------------------------------------------------------------

WIN_CONNECT = $f0               ; id of the connect window (client's own, server ids are below $F0)

; connect window gadget ids
CG_HOST   = 2
CG_NAME   = 4
CG_PASS   = 6
CG_MOUSE  = 7
CG_GO     = 8
CG_HANG   = 9
CG_STATUS = 10
CG_REC    = 12
CG_BOOK   = 14                  ; the phone book list
CG_ENAME  = 15                  ; its entry name
CG_SAVE   = 16
CG_DEL    = 17
CG_PBNOTE = 18
CG_NEW    = 23                  ; New User: sign up
PB_HOST   = 32                  ; book list rows 32 + r: slot digit + host:port of row r
PB_NAME   = 48                  ; rows 48 + r: its name

; gadget list: id, kind, x (word), y, w (word), h, flags, text
!macro gad .id, .kind, .x, .y, .w, .h, .fl {
        !byte .id, .kind
        !word .x
        !byte .y
        !word .w
        !byte .h, .fl
}
; the connect window's gadgets, each followed by its length-prefixed text; a 0 id ends the list
connect_gads
        +gad 1, K_LABEL, 8, 8, 96, 12, 0  ; label
        +pstr "Server:"
        +gad CG_HOST, K_TEXTBOX, 108, 8, 188, 12, 0  ; Server field
        +pstr "127.0.0.1:6400"
        +gad 19, K_LABEL, 8, 20, 288, 10, 0  ; help text lines under it
        +pstr "host, host:port, [::1]:6400 (port"
        +gad 20, K_LABEL, 8, 30, 288, 10, 0
        +pstr "23 if none), or 0-9: a book slot"
        +gad 3, K_LABEL, 8, 44, 96, 12, 0  ; Screen name
        +pstr "Screen name:"
        +gad CG_NAME, K_TEXTBOX, 108, 44, 188, 12, 0
        +pstr ""
        +gad 5, K_LABEL, 8, 60, 96, 12, 0  ; Password
        +pstr "Password:"
        +gad CG_PASS, K_PASSWORD, 108, 60, 188, 12, 0
        +pstr ""
        +gad CG_MOUSE, K_CHECKBOX, 108, 76, 188, 12, 0  ; mouse port check box (checked = port 2)
        +pstr "Mouse in port 2"
        +gad 11, K_GROUP, 8, 90, 288, 4, 0  ; separator line
        +pstr ""
        +gad CG_NEW, K_BUTTON, 8, 98, 92, 16, 0  ; buttons: New User, Connect, Hang up
        +pstr "New User"
        +gad CG_GO, K_BUTTON, 108, 98, 90, 16, GF_DEFAULT  ; default button (RETURN)
        +pstr "Connect"
        +gad CG_HANG, K_BUTTON, 206, 98, 90, 16, 0
        +pstr "Hang up"
        +gad CG_STATUS, K_LABEL, 8, 118, 288, 10, 0  ; status line
        +pstr "Not connected."
        +gad CG_REC, K_LABEL, 8, 130, 288, 10, 0  ; RAM expansion line
        +pstr "RAM expansion: none"
        +gad CG_BOOK, K_LISTBOX, 308, 8, 284, 62, 0  ; phone book list, right half
        +pstr ""
        +gad 13, K_LABEL, 308, 74, 96, 12, 0  ; phone book entry name
        +pstr "Entry name:"
        +gad CG_ENAME, K_TEXTBOX, 408, 74, 184, 12, 0
        +pstr ""
        +gad CG_SAVE, K_BUTTON, 408, 90, 88, 16, 0  ; Save and Delete
        +pstr "Save"
        +gad CG_DEL, K_BUTTON, 504, 90, 88, 16, 0
        +pstr "Delete"
        +gad 21, K_LABEL, 308, 110, 284, 10, 0  ; help text and note line
        +pstr "Name, then Save: stores the"
        +gad 22, K_LABEL, 308, 120, 284, 10, 0
        +pstr "Server field in the book."
        +gad CG_PBNOTE, K_LABEL, 308, 132, 284, 10, 0
        +pstr ""
        !byte 0                 ; end of the list

s_connect_title +pstr "Connect to MegaNet"  ; window title
s_rec1m +pstr "RAM expansion: 1 MB"  ; status text for a found 1 MB expansion

; connect_open: build and show the connect window. Uses everything.
connect_open
        lda #WIN_CONNECT        ; window parameters: id, position, size, no flags
        sta p_id
        lda #<16
        sta p_x
        lda #>16
        sta p_x+1
        lda #36
        sta p_y
        lda #<600
        sta p_w
        lda #>600
        sta p_w+1
        lda #144
        sta p_h
        lda #0
        sta p_fl
        jsr win_new             ; create the window
        jsr w_title_ptr         ; its title slot
        lda #<s_connect_title
        sta sptr
        lda #>s_connect_title
        sta sptr+1
        lda #63                 ; title, 63 characters at most
        jsr set_ps
        lda #<connect_gads      ; mptr walks the gadget list
        sta mptr
        lda #>connect_gads
        sta mptr+1
co_gad  ldy #0                  ; next gadget: read its 9 header bytes into p_*
        lda (mptr),y
        beq co_done             ; id 0: end of list
        sta p_id
        iny
        lda (mptr),y
        sta p_kind
        iny
        lda (mptr),y
        sta p_x
        iny
        lda (mptr),y
        sta p_x+1
        iny
        lda (mptr),y
        sta p_y
        iny
        lda (mptr),y
        sta p_w
        iny
        lda (mptr),y
        sta p_w+1
        iny
        lda (mptr),y
        sta p_h
        iny
        lda (mptr),y
        sta p_fl
        clc                     ; the text follows
        lda mptr
        adc #9
        sta mptr
        sta sptr
        lda mptr+1
        adc #0
        sta mptr+1
        sta sptr+1
        jsr gad_new             ; create the gadget (gi = its slot)
        lda #127                ; copy its text into the gadget buffer
        jsr set_ps
        ldx gi                  ; the book list: a store, nothing selected
        lda g_kind,x
        cmp #K_LISTBOX
        bne +
        lda #$ff
        sta g_vl,x
        sta g_vh,x
        jsr st_alloc
+       ldy #0                  ; on past the text
        lda (mptr),y
        sec
        adc mptr
        sta mptr
        bcc +
        inc mptr+1
+       bra co_gad              ; next gadget
co_done lda rec_mb              ; the RAM expansion found at the start
        beq +
        lda #CG_REC
        jsr gad_find
        stx gi
        jsr g_buf
        lda #<s_rec1m
        sta sptr
        lda #>s_rec1m
        sta sptr+1
        lda #127
        jsr set_ps
+       lda mouse_port          ; the check box shows the mouse setting
        cmp #2
        bne +
        lda #CG_MOUSE
        jsr gad_find
        lda #1
        sta g_vl,x
+       jsr pb_reset            ; the built-in phone book entry until the modem's book comes
        lda #CG_NAME            ; typing starts in the screen name
        jsr gad_find
        stx focus_g
        jmp win_show            ; draw and bring to the top

; connect_slot: wi = the connect window's slot, C = 0 if it is not open. Uses A, X, Y.
connect_slot
        lda #WIN_CONNECT
        jsr win_find
        bcc +                   ; C = 1: found, wi = slot
        stx wi
+       rts

; status_ax: show the length-prefixed string at A (low) / X (high) on the status line.
; Uses everything.
status_ax
        ldy #CG_STATUS
        bra +
; pb_note: the same on the phone book's note line.
pb_note
        ldy #CG_PBNOTE
+       sta sptr                ; status text at sptr
        stx sptr+1
        phy                     ; keep the gadget id
        jsr connect_slot        ; find the connect window
        pla
        bcs +                   ; window there?
        rts
+       jsr gad_find            ; find the gadget
        bcs +
        rts
+       stx gi
        jsr g_buf               ; its text buffer
        lda #127                ; copy the text (127 at most)
        jsr set_ps
        jmp g_redraw            ; draw it again

; ---- GUI hooks -------------------------------------------------------------------------
WIN_ALERT = $f1

; app_click: a click on a gadget (gi = gadget): the alert closes, Connect / New User dial,
; Hang up hangs up, Save / Delete act on the phone book. Uses everything.
app_click
        ldx gi                  ; gadget's window
        lda g_win,x
        tax
        lda w_id,x              ; its id
        cmp #WIN_ALERT
        bne +
        jmp alert_close         ; a click on the alert: close it
+       ldx gi
        lda g_id,x              ; which gadget?
        cmp #CG_GO
        beq ac_go
        cmp #CG_NEW
        beq ac_new
        cmp #CG_HANG
        bne +
        jmp modem_hangup
+       cmp #CG_SAVE
        bne +
        jmp pb_save
+       cmp #CG_DEL
        bne +
        jmp pb_delete
+       rts
; ac_go: Connect: dial the server field (or its book slot); online and not signed on: sign
; on again. ac_new: New User: the same, but the LOGIN asks for the server's sign-up wizard.
ac_new  lda #LOGIN_NEW          ; New User: LOGIN asks for the sign-up wizard
        bra +
ac_go   lda #0                  ; Connect: plain login
+       sta ac_fl               ; (taken over only when it dials or signs on)
        lda m_state             ; already online?
        cmp #M_ONLINE
        bne +
        lda signed              ; signed on: nothing more
        bne ++
        lda ac_fl               ; online but not signed on: sign on again
        sta login_fl
        jmp send_login
+       cmp #M_IDLE             ; idle, or busy with the phone book
        beq +
        cmp #M_INIT
        bcs +
++      rts                     ; dialling or in another state: ignore
+       jsr connect_slot        ; get the connect window
        lda #CG_HOST            ; the Server field to m_host
        jsr cfield
        lda #<m_host
        sta gptr
        lda #>m_host
        sta gptr+1
        lda #63
        jsr set_ps
        jsr pb_same             ; the server of the selected entry: dial its slot
        bcc +
        lda #2                  ; m_host = "S" + digit (ATDSn)
        sta m_host
        lda #'S'
        sta m_host+1
        lda LBUF+1
        sta m_host+2
+       lda ac_fl               ; take the login flags over for the new connection
        sta login_fl
        lda #0                  ; reset the received byte count
        sta rx_count
        sta rx_count+1
        jmp modem_dial          ; dial
ac_fl   !byte 0                 ; login flags of the last Connect / New User click

; app_select: a check box or list changed (gi = gadget); the mouse port setting follows the check box.
app_select
        ldx gi
        lda g_id,x
        cmp #CG_MOUSE
        bne +
        lda g_vl,x              ; mouse port: 1 or 2
        clc
        adc #1
        sta mouse_port
        ldx #$7f                ; CIA select value for port 2 (pot / joystick lines)
        cmp #1
        beq ++
        ldx #$bf                ; port 1
++      stx mouse_sel
+       rts

; app_key: keys nobody else took. ESC closes the top window (the alert, a server window
; with a close box) or, on the connect window, hangs up. F5 brings the bottom window up.
; F7 hangs up.
app_key
        sta ak_k
        jsr top_slot            ; the pop-up list on top: RETURN picks, ESC closes
        bcs ak_go
        tax
        lda w_id,x
        cmp #WIN_POPUP
        bne ak_go
        lda ak_k
        cmp #K_ESC
        bne +
        jmp popup_close
+       cmp #K_RET
        bne ak_go
        lda #WIN_POPUP
        jsr win_find            ; find the pop-up
        lda #1                  ; its list's selection
        stx wi
        jsr gad_find
        bcc +
        lda g_vh,x
        bne +
        lda g_vl,x
        sta lp_row              ; row picked
        jmp popup_select
+       rts
ak_k    !byte 0                 ; key code being handled
ak_go   lda ak_k
        cmp #K_F1+2             ; F3: the pointer position overlay on / off
        bne +
        lda DBG+5
        eor #1                  ; toggle the overlay flag
        sta DBG+5
        bne ++
        jmp redraw_all          ; off: clean the screen
++      rts
+       cmp #K_F1+6             ; F7: hang up
        bne +
        jmp modem_hangup
+       cmp #K_F1+4             ; F5
        bne ak_esc
        lda zcount              ; F5: the bottom window to the top
        cmp #2
        bcc +
        lda zlist
        sta wi
        jsr win_show
        jmp focus_top
+       rts
ak_esc  cmp #K_ESC              ; ESC
        bne +
        jsr top_slot            ; window on top
        bcs +
        sta wi
        tax
        lda w_id,x
        cmp #WIN_ALERT
        lbeq alert_close        ; alert: close it
        cmp #WIN_CONNECT
        bne ++
        lda w_done,x            ; the connect window: hang up only while it is shown and
        beq +                   ; not signed on (signed on it is hidden: F7 or the menu)
        lda signed
        bne +
        jmp modem_hangup
++      lda w_fl,x              ; a server window: only if it has a close box
        and #WF_CLOSE
        beq +
        jmp ev_closed           ; closes it as the server's close
+       rts

; app_closed: a window was closed (wi = slot); closing the alert drops it. Uses A, X.
app_closed
        ldx wi
        lda w_id,x
        cmp #WIN_ALERT
        lbeq alert_close
        rts

; ---- alerts ---------------------------------------------------------------------------------
; alert_open: a modal box (window $F1): the title at v4/v5, the text at sptr word-wrapped
; over up to 4 lines, an OK button. Uses everything.
ALERT_W    = 448
ALERT_COLS = 54

alert_open
        lda sptr                ; the text: kept while the window is built
        sta al_txt
        lda sptr+1
        sta al_txt+1
        lda #WIN_ALERT          ; one at a time
        jsr win_find
        bcc +
        stx wi
        jsr win_close
+       ldy #0                  ; lines: count the pieces (at most 4)
        lda (sptr),y
        sta wrem                ; characters left
        clc
        lda sptr
        adc #1
        sta wsrc
        lda sptr+1
        adc #0
        sta wsrc+1
        lda #ALERT_COLS
        sta wcols
        lda #0
        sta al_n
-       lda wrem
        beq +
        jsr wrap_next
        inc al_n
        lda al_n
        cmp #4
        bcc -
+       lda al_n                ; at least one line
        bne +
        inc al_n
+       lda al_n                ; h = 32 + lines * 10
        asl
        sta u0
        asl
        asl
        clc
        adc u0
        adc #32
        sta p_h
        lda #WIN_ALERT          ; window parameters: centred
        sta p_id
        lda #<((SCR_W - ALERT_W - 8) / 2)
        sta p_x
        lda #>((SCR_W - ALERT_W - 8) / 2)
        sta p_x+1
        lda #<ALERT_W
        sta p_w
        lda #>ALERT_W
        sta p_w+1
        lda #200 - 18           ; y = (182 - h) / 2, below the bar
        sec
        sbc p_h
        lsr
        cmp #MENU_H
        bcs +
        lda #MENU_H
+       sta p_y
        lda #WF_MODAL|WF_CLOSE  ; modal, with a close box
        sta p_fl
        jsr win_new
        bcc +
        rts
+       lda v4                  ; title
        sta sptr
        lda v5
        sta sptr+1
        jsr w_title_ptr
        lda #63
        jsr set_ps
        lda al_txt              ; the lines as labels
        sta sptr
        lda al_txt+1
        sta sptr+1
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
        lda #0
        sta al_i
al_line lda al_i                ; one label per line
        cmp al_n
        bcs al_ok
        lda wrem
        bne +
        sta wlen                ; (an empty text: one empty line)
        bra ++
+       jsr wrap_next           ; next piece of the text: wpiece / wlen
++      lda al_i                ; label id = line + 1
        clc
        adc #1
        sta p_id
        lda #K_LABEL
        sta p_kind
        lda #8
        sta p_x
        lda #0
        sta p_x+1
        lda al_i                ; y = 6 + line * 10
        asl
        sta u0
        asl
        asl
        clc
        adc u0
        adc #6
        sta p_y
        lda #<(ALERT_W - 16)
        sta p_w
        lda #>(ALERT_W - 16)
        sta p_w+1
        lda #10
        sta p_h
        lda #0
        sta p_fl
        jsr gad_new
        bcs al_ok
        jsr g_buf               ; copy the piece into the label's text
        ldy #0
        lda wlen
        sta (gptr),y
        tay
        beq +
-       dey
        lda (wpiece),y
        iny
        sta (gptr),y
        dey
        bne -
+       inc al_i
        bra al_line
al_ok   lda #9                  ; OK, centred under the lines
        sta p_id
        lda #K_BUTTON
        sta p_kind
        lda #<(ALERT_W / 2 - 36)
        sta p_x
        lda #>(ALERT_W / 2 - 36)
        sta p_x+1
        lda al_n                ; y = 10 + lines * 10
        asl
        sta u0
        asl
        asl
        clc
        adc u0
        adc #10
        sta p_y
        lda #72
        sta p_w
        lda #0
        sta p_w+1
        lda #16
        sta p_h
        lda #GF_DEFAULT         ; default button
        sta p_fl
        jsr gad_new
        bcs +
        jsr g_buf
        ldy #2                  ; "OK" (length 2 + the text)
-       lda s_ok,y
        sta (gptr),y
        dey
        bpl -
+       lda #WIN_ALERT          ; show and focus the alert
        jsr win_find
        stx wi
        jsr win_show
        jmp focus_top
al_txt  !word 0                 ; alert text pointer
al_n    !byte 0                 ; number of lines
al_i    !byte 0                 ; line being built

; alert_close: close the alert if there is one and give the focus back. Uses everything.
alert_close
        lda #WIN_ALERT
        jsr win_find
        bcc +
        stx wi
        jsr win_close
        jmp focus_top
+       rts

; ---- modem hooks ----------------------------------------------------------------------------
st_tmr   !byte 0                ; time of the last count update (frames)

; on_online: the modem reported CONNECT: reset the receiver, say HELLO, show the status.
on_online
        jsr net_reset
        jsr send_hello
        lda #<s_st_online
        ldx #>s_st_online
        jmp status_ax

; on_offline: A/X = the reason. Signed on, or a server window open before sign-on (the
; sign-up wizard): the server's windows go, the bar goes, the connect window comes back. The
; reason on its status line.
on_offline
        sta of_msg              ; keep the reason
        stx of_msg+1
        lda signed              ; signed on: all server windows go
        bne of_all
        ldx #WMAX-1             ; not signed on: any window but the connect window?
-       lda w_used,x
        beq +
        lda w_id,x
        cmp #WIN_CONNECT
        bne of_all
+       dex
        bpl -
        bra of_status           ; only the connect window: just the status
of_all  lda #0
        sta signed
        lda #$ff                ; menu closed
        sta menu_open
        ldx #WMAX-1             ; every window but the connect window
-       lda w_used,x
        beq +
        lda w_id,x
        cmp #WIN_CONNECT
        beq +
        stx wi
        phx
        jsr win_unlink
        plx
        lda #0
        sta w_used,x
+       dex
        bpl -
        jsr connect_slot        ; the connect window shown again
        bcc +
        ldx wi
        lda #1
        sta w_done,x
        jsr z_top
+       jsr redraw_all
        jsr focus_top
of_status
        lda of_msg              ; the reason on the status line
        ldx of_msg+1
        jmp status_ax
of_msg  !word 0                 ; reason text pointer

; app_tick: from the main loop: a PING after 30 s of silence while signed on; while online
; but not signed on, the byte count on the status line once a second.
app_tick
        jsr dbg_overlay         ; overlay if enabled
        lda signed
        beq at_count            ; not signed on: byte count
        sei                     ; frames since the last receive (read with interrupts off)
        lda frames
        sec
        sbc last_rx
        sta u0                  ; u0 = low byte of the difference
        lda frames+1
        sbc last_rx+1
        cli
        cmp #>1500              ; 30 s = 1500 frames at 50 Hz: compare the 16-bit difference exactly
        bcc +                   ; high byte below: not yet
        bne at_ping             ; high byte above: yes
        lda u0
        cmp #<1500              ; equal: the low byte decides
        bcc +
at_ping lda frames
        sta last_rx
        lda frames+1
        sta last_rx+1
        jmp net_ping
+       rts
at_count
        lda st_hold             ; a sign-on refusal stays on the status line
        bne +
        lda m_state
        cmp #M_ONLINE
        beq ++
+       rts
++      lda frames              ; once a second (50 frames)
        sec
        sbc st_tmr
        cmp #50
        bcs +
        rts
+       lda frames
        sta st_tmr
        lda rx_count            ; only if the count changed
        cmp st_last
        bne +
        lda rx_count+1
        cmp st_last+1
        bne +
        rts
+       lda rx_count
        sta st_last
        lda rx_count+1
        sta st_last+1
        lda #0                  ; "Online, N bytes received."
        sta sbuf
        lda #<s_st_count
        ldx #>s_st_count
        jsr sb_ps
        lda rx_count
        sta u0
        lda rx_count+1
        sta u1
        jsr sb_num
        lda #<s_st_bytes
        ldx #>s_st_bytes
        jsr sb_ps
        lda #<sbuf
        ldx #>sbuf
        jmp status_ax
st_last  !word $ffff            ; the last count shown
st_hold  !byte 0                ; 1: the status line keeps the server's answer (LOGIN_RESULT 0)

s_st_online +pstr "CONNECT: signing on ..."
s_st_count  +pstr "Online, "
s_st_bytes  +pstr " bytes received."
s_st_signon +pstr "Signing on ..."
s_st_signup +pstr "New user: signing up ..."

; ---- string building --------------------------------------------------------------------------
sbuf    !fill 64, 0             ; length-prefixed

; sb_ps: append the length-prefixed string at A (low) / X (high) to sbuf. Uses A, X, Y, mptr.
sb_ps
        sta mptr
        stx mptr+1
        ldy #0
        lda (mptr),y
        beq +
        tax
-       iny
        lda (mptr),y
        jsr sb_ch
        dex
        bne -
+       rts

; sb_ch: append A to sbuf (63 at most). Keeps X, Y.
sb_ch
        phx
        ldx sbuf
        cpx #63                 ; full (63): drop it
        bcs +
        inx
        sta sbuf,x
        stx sbuf
+       plx
        rts

; sb_num: append u0/u1 in decimal. Uses A, X, Y, u0-u3.
sb_num
        lda #0
        sta u3                  ; a digit written yet
        ldx #0                  ; X = power of ten index
sn_dig  ldy #0                  ; digit = how often the power of ten fits
-       lda u0
        sec
        sbc pow_l,x
        sta u2
        lda u1
        sbc pow_h,x
        bcc +                   ; too big: the digit is done
        sta u1
        lda u2
        sta u0
        iny
        bra -
+       tya
        bne +
        lda u3
        bne +
        cpx #4                  ; leading zero: left out (but not the last digit)
        bne ++
+       tya
        ora #'0'                ; ASCII digit
        jsr sb_ch
        lda #1
        sta u3
++      inx
        cpx #5
        bne sn_dig
        rts
pow_l   !byte <10000, <1000, <100, <10, <1  ; powers of ten, low and high bytes
pow_h   !byte >10000, >1000, >100, >10, >1

; dbg_overlay: with DBG+5 set, every 10 frames the pointer's x,y in the top right corner
; (black on white, 9 characters). Uses everything.
dbg_overlay
        lda DBG+5
        bne +
        rts
+       lda frames
        sec
        sbc ov_t
        cmp #10
        bcs +
        rts
+       lda frames
        sta ov_t
        lda #0
        sta sbuf                ; text: "x,y" in sbuf
        lda mouse_x
        sta u0
        lda mouse_x+1
        sta u1
        jsr sb_num
        lda #','
        jsr sb_ch
        lda mouse_y
        sta u0
        lda #0
        sta u1
        jsr sb_num
        lda mouse_btn
        and #1
        beq +
        lda #'*'                ; left button down
        jsr sb_ch
+       lda #' '                ; padded to 9
-       ldx sbuf
        cpx #9
        bcs +
        jsr sb_ch
        bra -
+       jsr clip_push           ; draw on the whole screen at the top right
        jsr clip_full
        lda #<(SCR_W - 9 * 8 - 2)
        sta tx
        lda #>(SCR_W - 9 * 8 - 2)
        sta tx+1
        lda #2
        sta ty
        lda #C_BLACK            ; black on white
        sta fgc
        lda #C_WHITE
        sta bgc
        lda #0
        sta tflags
        lda #<sbuf
        sta sptr
        lda #>sbuf
        sta sptr+1
        jsr text_ps
        jmp clip_pop
ov_t    !byte 0

; app_select_u: a list row picked in a client window: the pop-up's list (by the mouse) picks.
app_select_u
        ldx gi
        lda g_win,x
        tax
        lda w_id,x
        cmp #WIN_POPUP
        bne +
        lda lp_mouse            ; from the mouse (not the keyboard)
        beq ++
        jmp popup_select
+       cmp #WIN_CONNECT
        bne ++
        ldx gi
        lda g_id,x
        cmp #CG_BOOK
        bne ++
        jmp pb_pick
++      rts

; ---- the phone book ---------------------------------------------------------------------------
; The modem keeps the book (AT&Z? lists it, AT&Zn=NAME,HOST stores slot n, AT&Zn= clears
; it, ATDSn dials it). The list on the connect window shows "NAME  HOST:PORT" a row; its
; store keeps the slot digit and host of row r in row PB_HOST + r, the name in PB_NAME + r.
pb_sel  !byte $ff               ; the selected row, $FF none

; pb_list: gi = X = the book list (wi = the connect window). C = 0 if it is not there.
; Uses A, X, Y.
pb_list
        jsr connect_slot
        bcc +
        lda #CG_BOOK
        jsr gad_find
        stx gi
+       rts

; pb_row: row A of the book list -> LBUF. Uses A, X, Y.
pb_row
        pha
        jsr pb_list
        ldy g_st,x
        phy
        plx
        pla
        jmp st_get

; pb_text: connect window gadget A -> sptr = its text, A = its length (Z = 1: empty).
; Uses A, X, Y.
pb_text
        pha
        jsr connect_slot
        pla
        jsr cfield
        ldy #0
        lda (sptr),y
        rts

; pb_reset: the book list holds only the built-in entry, nothing selected. Uses everything.
pb_reset
        lda #$ff
        sta pb_sel
        jsr pb_list
        bcc +
        lda #$ff
        sta g_vl,x
        sta g_vh,x
        ldy g_st,x
        cpy #$ff
        beq +
        lda #0                  ; row count 0
        sta st_count,y
        jmp pb_builtin          ; then the built-in entry
+       rts

; pb_builtin: the built-in entry (the official MegaNet server) as the next row of the book
; list: name, host row ("-" for its slot: it is not in the modem) and the row shown. It is
; stored in the modem only by Save. Uses everything.
PB_MAX = 16                     ; rows of the list: up to 15 of the modem's and the built-in
pb_builtin
        jsr pb_list
        bcc pbb_out
        ldy g_st,x
        cpy #$ff
        beq pbb_out
        lda st_count,y
        cmp #PB_MAX
        bcs pbb_out
        sta pa_r                ; the new row's number
        inc                     ; one more row
        sta st_count,y
        sty pa_st
        lda #<s_bi_name         ; name row
        ldx #>s_bi_name
        ldy #PB_NAME
        jsr pbb_put
        lda #<s_bi_host         ; host row
        ldx #>s_bi_host
        ldy #PB_HOST
        jsr pbb_put
        lda #<s_bi_row          ; the row shown
        ldx #>s_bi_row
        ldy #0
        jsr pbb_put
        jsr pb_list
        lda #1                  ; redraw the list
        sta g_dirty,x
pbb_out rts
; pbb_put: the length-prefixed string at A/X as row Y + pa_r of the book's store. Uses everything.
pbb_put
        sta wpiece
        stx wpiece+1
        tya
        clc
        adc pa_r
        pha
        ldy #0
        lda (wpiece),y
        sta wlen
        inw wpiece
        pla
        ldx pa_st
        jmp st_put
s_bi_name +pstr "MegaNet"
s_bi_host +pstr "-142.93.81.85:6400"
s_bi_row  +pstr "MegaNet        142.93.81.85:6400"

; pb_add: the slot line in m_line ("d,NAME,HOST:PORT") as the next row, before the built-in
; entry (which moves down one row). Uses everything.
pb_add
        ldx #2                  ; the comma after the name
-       inx
        cpx m_line
        beq +
        lbcs pa_out             ; none: the line is not used
+       lda m_line,x
        cmp #','
        bne -
        stx pa_c                ; pa_c = index of the comma
        jsr pb_list
        lbcc pa_out
        ldy g_st,x
        cpy #$ff
        lbeq pa_out
        lda st_count,y          ; the built-in entry (the last row) gives up its row
        beq +
        dec
+       cmp #PB_MAX-1
        lbcs pa_out
        sta pa_r
        inc
        sta st_count,y
        sty pa_st
        lda #<(m_line+3)        ; the name row
        sta wpiece
        lda #>(m_line+3)
        sta wpiece+1
        lda pa_c                ; its length: up to the comma
        sec
        sbc #3
        sta wlen
        lda pa_r
        clc
        adc #PB_NAME
        ldx pa_st
        jsr st_put
        lda #0                  ; the host row: the digit, the host
        sta sbuf
        lda m_line+1
        jsr sb_ch
        jsr pa_host
        lda #PB_HOST
        jsr pa_put
        lda #0                  ; the row shown: the name in 15 columns, the host
        sta sbuf
        ldx #3
-       cpx pa_c
        beq +
        lda m_line,x
        jsr sb_ch
        inx
        bra -
+       lda #' '
-       jsr sb_ch
        ldx sbuf
        cpx #15
        bcc -
        jsr pa_host
        lda #0
        jsr pa_put
        jmp pb_builtin          ; the built-in entry after it again
pa_out  rts
pa_host ldx pa_c                ; sbuf += the host (after the comma)
-       cpx m_line
        bcs +
        inx
        lda m_line,x
        jsr sb_ch
        bra -
+       rts
pa_put  clc                     ; sbuf as row A + pa_r
        adc pa_r
        pha
        lda #<(sbuf+1)
        sta wpiece
        lda #>(sbuf+1)
        sta wpiece+1
        lda sbuf
        sta wlen
        pla
        ldx pa_st
        jmp st_put
pa_r    !byte 0                 ; row number being filled
pa_st   !byte 0                 ; its store
pa_c    !byte 0                 ; index of the comma in m_line

; pb_pick: row u0 of the book picked (u1 bit 7: a double click): its host into the Server
; field, its name into the entry name; a double click connects. Uses everything.
pb_pick
        lda u1                  ; double click flag
        sta pk_dbl
        lda u0
        sta pb_sel
        clc                     ; host row of the selected entry
        adc #PB_HOST
        jsr pb_row
        ldy #2                  ; from the host (skip the digit)
        lda #CG_HOST
        jsr pk_put
        lda pb_sel
        clc
        adc #PB_NAME
        jsr pb_row
        ldy #1                  ; name from the first character
        lda #CG_ENAME
        jsr pk_put
        lda pk_dbl
        bpl +
        jmp ac_go               ; double click: connect
+       rts
pk_dbl  !byte 0
; pk_put: connect window gadget A <- LBUF from character Y on (shown again). Uses everything.
pk_put
        sta pk_g
        sec                     ; the length byte just before the piece
        lda LBUF
        sty pk_g+1
        sbc pk_g+1
        inc
        dey
        sta LBUF,y
        tya                     ; sptr = LBUF + Y
        clc
        adc #<LBUF
        sta sptr
        lda #>LBUF
        adc #0
        sta sptr+1
        jsr connect_slot
        lda pk_g
        jsr gad_find
        stx gi
        jsr g_buf
        lda #63
        jsr set_ps
        ldx gi
        ldy #0                  ; caret to the end
        lda (gptr),y
        sta g_car,x
        lda #0
        sta g_scr,x
        jmp g_redraw
pk_g    !byte 0, 0

; pb_same: C = 1 if an entry is selected and the Server field still holds its host (LBUF =
; its host row then, LBUF+1 = the slot digit). Uses everything.
pb_same
        lda pb_sel
        cmp #$ff                ; none selected
        beq ps_no
        clc
        adc #PB_HOST
        jsr pb_row
        lda LBUF+1              ; the built-in entry has no slot: dialled by its host
        cmp #'-'
        beq ps_no
        lda #CG_HOST
        jsr pb_text
        sta u6                  ; length of the Server field
        inc
        cmp LBUF                ; same length as the book's host?
        bne ps_no
        ldy u6
        beq ps_no
-       lda (sptr),y            ; same text?
        cmp LBUF+1,y
        bne ps_no
        dey
        bne -
        sec                     ; C = 1: yes
        rts
ps_no   clc
        rts

; pb_save: Save: the Server field under the entry name, in the selected slot or the first
; free one. pb_delete: Delete: the selected slot cleared. Then the book again.
pb_save
        jsr pb_idle             ; modem must be idle
        lbcc pv_out
        lda #CG_ENAME           ; a name of 1-20 characters without a comma
        jsr pb_text
        beq pv_name
        cmp #21
        bcs pv_name
        tay
-       lda (sptr),y
        cmp #','
        beq pv_name
        dey
        bne -
        lda #CG_HOST
        jsr pb_text
        beq pv_host
        lda pb_sel              ; the slot: the selected one (not the built-in entry)
        cmp #$ff
        beq +
        jsr pb_digit
        cmp #'-'
        bne pv_send
+       lda #'0'                ; or the first free one
        sta pv_d
pv_try  jsr pb_list
        ldy g_st,x
        lda st_count,y
        sta pv_n
-       dec pv_n                ; rows left to check
        bmi pv_free             ; all rows checked: slot is free
        lda pv_n
        clc
        adc #PB_HOST
        jsr pb_row
        lda LBUF+1
        cmp pv_d
        bne -
        inc pv_d                ; used: the next digit
        lda pv_d
        cmp #'9'+1
        bcc pv_try
        lda #<s_pb_full         ; no slot free
        ldx #>s_pb_full
        jmp pb_note
pv_free lda pv_d
pv_send jsr pb_cmd              ; "AT&Zd=" NAME "," HOST
        lda #CG_ENAME
        jsr pb_text
        jsr uart_send_ps
        lda #','
        jsr uart_send
        lda #CG_HOST
        jsr pb_text
        jsr uart_send_ps
        bra pb_end              ; send CR and wait
pv_name lda #<s_pb_name
        ldx #>s_pb_name
        jmp pb_note
pv_host lda #<s_pb_host
        ldx #>s_pb_host
        jmp pb_note
pv_out  rts
pv_d    !byte 0                 ; digit being tried
pv_n    !byte 0                 ; row counter

; pb_delete: Delete: clear the selected slot in the modem (not the built-in entry). Uses everything.
pb_delete
        jsr pb_idle
        bcc pv_out
        lda pb_sel
        cmp #$ff
        bne +
        lda #<s_pb_pick         ; nothing selected
        ldx #>s_pb_pick
        jmp pb_note
+       jsr pb_digit
        cmp #'-'                ; the built-in entry stays
        bne +
        lda #<s_pb_bi
        ldx #>s_pb_bi
        jmp pb_note
+       jsr pb_cmd              ; "AT&Zd="
pb_end  lda #13                 ; CR, then wait for the modem's answer
        jsr uart_send
        lda #M_CMD
        jmp m_wait

; pb_digit: A = the slot digit of the selected row. Uses everything.
pb_digit
        lda pb_sel
        clc
        adc #PB_HOST
        jsr pb_row
        lda LBUF+1
        rts

; pb_cmd: send "AT&Z", the digit A, "=". Uses A, Y, sptr.
pb_cmd
        pha
        lda #<s_atzset
        sta sptr
        lda #>s_atzset
        sta sptr+1
        jsr uart_send_ps
        pla
        jsr uart_send
        lda #'='
        jmp uart_send

; pb_idle: C = 1 if the modem takes commands now (not online, not dialling); else a note.
; The note is cleared. Uses everything.
pb_idle
        lda #<s_empty           ; clear the note
        ldx #>s_empty
        jsr pb_note
        lda m_state
        cmp #M_IDLE
        bne +
        sec
        rts
+       lda #<s_pb_busy
        ldx #>s_pb_busy
        jsr pb_note
        clc
        rts

s_atzset  +pstr "AT&Z"
s_empty   !byte 0               ; empty string
s_pb_full +pstr "The phone book is full."
s_pb_name +pstr "Name: 1-20 characters, no comma."
s_pb_host +pstr "The Server field is empty."
s_pb_pick +pstr "Pick an entry first."
s_pb_busy +pstr "Hang up first."
s_pb_bi   +pstr "The built-in entry stays."
