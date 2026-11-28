; -----------------------------------------------------------------------------
; The application: the connect window (the client's own window $F0) and the hooks
; of the GUI and the modem.
; -----------------------------------------------------------------------------

WIN_CONNECT = $f0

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
connect_gads
        +gad 1, K_LABEL, 8, 8, 96, 12, 0
        +pstr "Server:"
        +gad CG_HOST, K_TEXTBOX, 108, 8, 188, 12, 0
        +pstr "127.0.0.1:6400"
        +gad 19, K_LABEL, 8, 20, 288, 10, 0
        +pstr "host, host:port, [::1]:6400 (port"
        +gad 20, K_LABEL, 8, 30, 288, 10, 0
        +pstr "23 if none), or 0-9: a book slot"
        +gad 3, K_LABEL, 8, 44, 96, 12, 0
        +pstr "Screen name:"
        +gad CG_NAME, K_TEXTBOX, 108, 44, 188, 12, 0
        +pstr ""
        +gad 5, K_LABEL, 8, 60, 96, 12, 0
        +pstr "Password:"
        +gad CG_PASS, K_PASSWORD, 108, 60, 188, 12, 0
        +pstr ""
        +gad CG_MOUSE, K_CHECKBOX, 108, 76, 188, 12, 0
        +pstr "Mouse in port 2"
        +gad 11, K_GROUP, 8, 90, 288, 4, 0
        +pstr ""
        +gad CG_GO, K_BUTTON, 108, 98, 90, 16, GF_DEFAULT
        +pstr "Connect"
        +gad CG_HANG, K_BUTTON, 206, 98, 90, 16, 0
        +pstr "Hang up"
        +gad CG_STATUS, K_LABEL, 8, 118, 288, 10, 0
        +pstr "Not connected."
        +gad CG_REC, K_LABEL, 8, 130, 288, 10, 0
        +pstr "RAM expansion: none"
        +gad CG_BOOK, K_LISTBOX, 308, 8, 284, 62, 0
        +pstr ""
        +gad 13, K_LABEL, 308, 74, 96, 12, 0
        +pstr "Entry name:"
        +gad CG_ENAME, K_TEXTBOX, 408, 74, 184, 12, 0
        +pstr ""
        +gad CG_SAVE, K_BUTTON, 408, 90, 88, 16, 0
        +pstr "Save"
        +gad CG_DEL, K_BUTTON, 504, 90, 88, 16, 0
        +pstr "Delete"
        +gad 21, K_LABEL, 308, 110, 284, 10, 0
        +pstr "Name, then Save: stores the"
        +gad 22, K_LABEL, 308, 120, 284, 10, 0
        +pstr "Server field in the book."
        +gad CG_PBNOTE, K_LABEL, 308, 132, 284, 10, 0
        +pstr ""
        !byte 0

s_connect_title +pstr "Connect to MegaNet"
s_rec1m +pstr "RAM expansion: 1 MB"

; connect_open: build and show the connect window. Uses everything.
connect_open
        lda #WIN_CONNECT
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
        jsr win_new
        jsr w_title_ptr
        lda #<s_connect_title
        sta sptr
        lda #>s_connect_title
        sta sptr+1
        lda #63
        jsr set_ps
        lda #<connect_gads
        sta mptr
        lda #>connect_gads
        sta mptr+1
co_gad  ldy #0
        lda (mptr),y
        beq co_done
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
        jsr gad_new
        lda #127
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
+       bra co_gad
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
+       lda #CG_NAME            ; typing starts in the screen name
        jsr gad_find
        stx focus_g
        jmp win_show

; connect_slot: wi = the connect window's slot, C = 0 if it is not open. Uses A, X, Y.
connect_slot
        lda #WIN_CONNECT
        jsr win_find
        bcc +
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
+       sta sptr
        stx sptr+1
        phy
        jsr connect_slot
        pla
        bcs +
        rts
+       jsr gad_find
        bcs +
        rts
+       stx gi
        jsr g_buf
        lda #127
        jsr set_ps
        jmp g_redraw

; ---- GUI hooks -------------------------------------------------------------------------
WIN_ALERT = $f1

app_click
        ldx gi
        lda g_win,x
        tax
        lda w_id,x
        cmp #WIN_ALERT
        bne +
        jmp alert_close
+       ldx gi
        lda g_id,x
        cmp #CG_GO
        beq ac_go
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
ac_go   lda m_state             ; Connect: dial the server field; online: sign on again
        cmp #M_ONLINE
        bne +
        lda signed
        bne ++
        jmp send_login
+       cmp #M_IDLE             ; idle, or busy with the phone book
        beq +
        cmp #M_INIT
        bcs +
++      rts
+       jsr connect_slot
        lda #CG_HOST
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
+       lda #0
        sta rx_count
        sta rx_count+1
        jmp modem_dial

app_select
        ldx gi
        lda g_id,x
        cmp #CG_MOUSE
        bne +
        lda g_vl,x              ; mouse port: 1 or 2
        clc
        adc #1
        sta mouse_port
        ldx #$7f
        cmp #1
        beq ++
        ldx #$bf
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
        jsr win_find
        lda #1                  ; its list's selection
        stx wi
        jsr gad_find
        bcc +
        lda g_vh,x
        bne +
        lda g_vl,x
        sta lp_row
        jmp popup_select
+       rts
ak_k    !byte 0
ak_go   lda ak_k
        cmp #K_F1+2             ; F3: the pointer position overlay on / off
        bne +
        lda DBG+5
        eor #1
        sta DBG+5
        bne ++
        jmp redraw_all
++      rts
+       cmp #K_F1+6
        bne +
        jmp modem_hangup
+       cmp #K_F1+4
        bne ak_esc
        lda zcount              ; F5: the bottom window to the top
        cmp #2
        bcc +
        lda zlist
        sta wi
        jsr win_show
        jmp focus_top
+       rts
ak_esc  cmp #K_ESC
        bne +
        jsr top_slot
        bcs +
        sta wi
        tax
        lda w_id,x
        cmp #WIN_ALERT
        lbeq alert_close
        cmp #WIN_CONNECT
        bne ++
        jmp modem_hangup
++      lda w_fl,x
        and #WF_CLOSE
        beq +
        jmp ev_closed
+       rts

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
        sta wrem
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
+       lda al_n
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
        lda #WIN_ALERT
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
        lda #WF_MODAL|WF_CLOSE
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
al_line lda al_i
        cmp al_n
        bcs al_ok
        lda wrem
        bne +
        sta wlen                ; (an empty text: one empty line)
        bra ++
+       jsr wrap_next
++      lda al_i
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
        jsr g_buf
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
        lda al_n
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
        lda #GF_DEFAULT
        sta p_fl
        jsr gad_new
        bcs +
        jsr g_buf
        ldy #2
-       lda s_ok,y
        sta (gptr),y
        dey
        bpl -
+       lda #WIN_ALERT
        jsr win_find
        stx wi
        jsr win_show
        jmp focus_top
al_txt  !word 0
al_n    !byte 0
al_i    !byte 0

alert_close
        lda #WIN_ALERT
        jsr win_find
        bcc +
        stx wi
        jsr win_close
        jmp focus_top
+       rts

; ---- modem hooks ----------------------------------------------------------------------------
st_tmr   !byte 0

on_online
        jsr net_reset
        jsr send_hello
        lda #<s_st_online
        ldx #>s_st_online
        jmp status_ax

; on_offline: A/X = the reason. Signed on: the server's windows go, the bar goes, the
; connect window comes back. The reason on its status line.
on_offline
        sta of_msg
        stx of_msg+1
        lda signed
        beq of_status
        lda #0
        sta signed
        lda #$ff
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
        lda of_msg
        ldx of_msg+1
        jmp status_ax
of_msg  !word 0

; app_tick: from the main loop: a PING after 30 s of silence while signed on; while online
; but not signed on, the byte count on the status line once a second.
app_tick
        jsr dbg_overlay
        lda signed
        beq at_count
        sei
        lda frames
        sec
        sbc last_rx
        sta u0
        lda frames+1
        sbc last_rx+1
        cli
        cmp #>1500
        bcc +
        lda frames
        sta last_rx
        lda frames+1
        sta last_rx+1
        jmp net_ping
+       rts
at_count
        lda m_state
        cmp #M_ONLINE
        beq +
        rts
+       lda frames
        sec
        sbc st_tmr
        cmp #50
        bcs +
        rts
+       lda frames
        sta st_tmr
        lda rx_count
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
        lda #0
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
st_last  !word $ffff

s_st_online +pstr "CONNECT: signing on ..."
s_st_count  +pstr "Online, "
s_st_bytes  +pstr " bytes received."
s_st_signon +pstr "Signing on ..."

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
        cpx #63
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
        ldx #0
sn_dig  ldy #0                  ; digit = how often the power of ten fits
-       lda u0
        sec
        sbc pow_l,x
        sta u2
        lda u1
        sbc pow_h,x
        bcc +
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
        ora #'0'
        jsr sb_ch
        sty u3
        lda #1
        sta u3
++      inx
        cpx #5
        bne sn_dig
        rts
pow_l   !byte <10000, <1000, <100, <10, <1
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
        sta sbuf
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
+       jsr clip_push
        jsr clip_full
        lda #<(SCR_W - 9 * 8 - 2)
        sta tx
        lda #>(SCR_W - 9 * 8 - 2)
        sta tx+1
        lda #2
        sta ty
        lda #C_BLACK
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
        lda lp_mouse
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

; pb_clear: the book list empty, nothing selected. Uses A, X, Y.
pb_clear
        lda #$ff
        sta pb_sel
        jsr pb_list
        bcc +
        lda #$ff
        sta g_vl,x
        sta g_vh,x
        lda #1
        sta g_dirty,x
        ldy g_st,x
        cpy #$ff
        beq +
        lda #0
        sta st_count,y
+       rts

; pb_add: the slot line in m_line ("d,NAME,HOST:PORT") as the next row. Uses everything.
pb_add
        jsr pb_list
        lbcc pa_out
        ldy g_st,x
        cpy #$ff
        lbeq pa_out
        lda st_count,y
        cmp #16
        bcs pa_out
        sta pa_r
        inc
        sta st_count,y
        sty pa_st
        ldx #2                  ; the comma after the name
-       inx
        cpx m_line
        beq +
        bcs pa_out              ; none: the line is not used
+       lda m_line,x
        cmp #','
        bne -
        stx pa_c
        lda #<(m_line+3)        ; the name row
        sta wpiece
        lda #>(m_line+3)
        sta wpiece+1
        txa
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
        jsr pb_list
        lda #1
        sta g_dirty,x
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
pa_r    !byte 0
pa_st   !byte 0
pa_c    !byte 0

; pb_pick: row u0 of the book picked (u1 bit 7: a double click): its host into the Server
; field, its name into the entry name; a double click connects. Uses everything.
pb_pick
        lda u1
        sta pk_dbl
        lda u0
        sta pb_sel
        clc
        adc #PB_HOST
        jsr pb_row
        ldy #2
        lda #CG_HOST
        jsr pk_put
        lda pb_sel
        clc
        adc #PB_NAME
        jsr pb_row
        ldy #1
        lda #CG_ENAME
        jsr pk_put
        lda pk_dbl
        bpl +
        jmp ac_go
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
        tya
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
        ldy #0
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
        cmp #$ff
        beq ps_no
        clc
        adc #PB_HOST
        jsr pb_row
        lda #CG_HOST
        jsr pb_text
        sta u6
        inc
        cmp LBUF
        bne ps_no
        ldy u6
        beq ps_no
-       lda (sptr),y
        cmp LBUF+1,y
        bne ps_no
        dey
        bne -
        sec
        rts
ps_no   clc
        rts

; pb_save: Save: the Server field under the entry name, in the selected slot or the first
; free one. pb_delete: Delete: the selected slot cleared. Then the book again.
pb_save
        jsr pb_idle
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
        lda pb_sel              ; the slot: the selected one
        cmp #$ff
        beq +
        jsr pb_digit
        bra pv_send
+       lda #'0'                ; or the first free one
        sta pv_d
pv_try  jsr pb_list
        ldy g_st,x
        lda st_count,y
        sta pv_n
-       dec pv_n
        bmi pv_free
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
        lda #<s_pb_full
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
        bra pb_end
pv_name lda #<s_pb_name
        ldx #>s_pb_name
        jmp pb_note
pv_host lda #<s_pb_host
        ldx #>s_pb_host
        jmp pb_note
pv_out  rts
pv_d    !byte 0
pv_n    !byte 0

pb_delete
        jsr pb_idle
        bcc pv_out
        lda pb_sel
        cmp #$ff
        bne +
        lda #<s_pb_pick
        ldx #>s_pb_pick
        jmp pb_note
+       jsr pb_digit
        jsr pb_cmd              ; "AT&Zd="
pb_end  lda #13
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
        lda #<s_empty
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
s_empty   !byte 0
s_pb_full +pstr "The phone book is full."
s_pb_name +pstr "Entry name: 1-20 characters, no comma."
s_pb_host +pstr "The Server field is empty."
s_pb_pick +pstr "Pick an entry first."
s_pb_busy +pstr "Hang up first."
