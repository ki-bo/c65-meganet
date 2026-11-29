; -----------------------------------------------------------------------------
; The MegaNet protocol: deframer, sender, and the server's messages for the chat
; path. A frame is u16 length (type + payload), u8 type, payload; strings are u8
; length + ASCII. Frames of other types, or longer than FBUF_MAX, are skipped by
; their length. A carrier loss shows up as the modem's "NO CARRIER" line in the
; data (strings carry no CR, so the line cannot be part of a frame).
; -----------------------------------------------------------------------------

CLIENT_BUILD = 8                ; the MegaNet client release whose protocol this follows (2.6)

signed  !byte 0                 ; 1 once LOGIN_RESULT said yes
LOGIN_NEW = $01                 ; LOGIN flags bit 0: a new user
login_fl !byte 0                ; the flags of the next LOGIN (New User: LOGIN_NEW)
last_rx !word 0                 ; frame count of the last byte from the server
nc_i    !byte 0                 ; how much of "NO CARRIER" + CR has been seen

; net_reset: a new connection: deframer at a frame's start. Uses A.
net_reset
        lda #0
        sta st_hold             ; status line no longer held
        sta dfs                 ; deframer at the start of a frame
        sta nc_i
        sta signed
        rts

; on_data: A = a byte from the server (modem online).
; on_data: hook from the modem: A = a byte received online. Watches for "NO CARRIER" + CR, then feeds the
; byte to the deframer (state dfs: 0 length low, 1 length high, 2 type, 3 payload). Uses everything.
on_data
        inw rx_count
        pha
        lda frames
        sta last_rx             ; time of the last byte from the server
        lda frames+1
        sta last_rx+1
        pla
        ldx nc_i                ; NO CARRIER?
        cmp s_nc,x
        bne +
        inx
        stx nc_i                ; matched one more character
        cpx #11
        bne ++
        lda #M_IDLE             ; all 11 seen: the carrier is gone
        sta m_state
        lda #<s_nocarrier
        ldx #>s_nocarrier
        jmp on_offline
+       ldx #0                  ; no match: restart, this byte may be the first "N"
        cmp s_nc
        bne +
        inx
+       stx nc_i
        ; (the byte still goes to the deframer)
++      ldx dfs
        beq df_len0
        dex
        beq df_len1
        dex
        beq df_type
        bbs0 dskip,df_cnt       ; payload
        ldy #0
        sta (dwp),y             ; payload byte into FBUF
        inw dwp
df_cnt  dew dlen                ; one byte less to come
        bne df_out
        lda #0                  ; frame complete
        sta dfs
        bbs0 dskip,df_out
        jmp dispatch
df_out  rts
df_len0 sta dlen
        inc dfs
        rts
df_len1 sta dlen+1
        ora dlen
        beq +                   ; length 0: not a frame, stay at the start
        inc dfs
+       rts
df_type sta dtype
        dew dlen                ; payload length
        lda #<FBUF
        sta dwp
        lda #>FBUF
        sta dwp+1
        lda #1
        sta dskip               ; skipped unless we take it
        lda dlen+1              ; too long for the buffer: skipped
        cmp #>FBUF_MAX
        bcs +
        jsr handler             ; a type we handle?
        bcc +
        lda #0
        sta dskip               ; handled: collect the payload
+       lda dlen
        ora dlen+1
        bne +
        lda #0                  ; no payload: complete now
        sta dfs
        bbs0 dskip,++
        jmp dispatch
+       lda #3
        sta dfs
++      rts

s_nc    !text "NO CARRIER"
        !byte 13

; handler: dtype -> X = its index in the handler table, C = 1 if handled. Uses A, X.
handler
        ldx #0
-       lda h_type,x
        beq +                   ; end of the table
        cmp dtype
        beq ++
        inx
        bra -
+       clc
        rts
++      sec
        rts

; dispatch: a complete frame in FBUF: its handler, fp at the payload.
dispatch
        lda #<FBUF
        sta fp
        lda #>FBUF
        sta fp+1
        jsr handler
        lda h_hi,x
        pha
        lda h_lo,x
        pha
        rts                     ; to the handler (address - 1 pushed)

; handler table: h_type = the frame types handled (0 ends it); h_lo / h_hi = the handlers' addresses - 1
; (for the RTS jump in dispatch), low and high bytes, in h_type order
h_type  !byte $01, $02, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19, $1a, $1c, $1d, $1e, $1b, $23, $3e, 0
h_lo    !byte <(m_hello-1), <(m_login-1), <(m_winopen-1), <(m_winclose-1), <(m_gadget-1)
        !byte <(m_settext-1), <(m_setvalue-1), <(m_listrows-1), <(m_append-1), <(m_focus-1)
        !byte <(m_menu-1), <(m_alert-1), <(m_windone-1), <(m_pong-1), <(m_setflags-1)
        !byte <(m_toast-1), <(m_notify-1), <(m_bcast-1), <(m_pointer-1)
h_hi    !byte >(m_hello-1), >(m_login-1), >(m_winopen-1), >(m_winclose-1), >(m_gadget-1)
        !byte >(m_settext-1), >(m_setvalue-1), >(m_listrows-1), >(m_append-1), >(m_focus-1)
        !byte >(m_menu-1), >(m_alert-1), >(m_windone-1), >(m_pong-1), >(m_setflags-1)
        !byte >(m_toast-1), >(m_notify-1), >(m_bcast-1), >(m_pointer-1)

; ---- reading a frame -------------------------------------------------------------------------
; rd8: A = the next byte. Keeps X. Uses Y.
rd8
        ldy #0
        lda (fp),y
        inw fp
        rts
; rd16: A = low, X = high.
rd16
        jsr rd8
        pha
        jsr rd8
        tax
        pla
        rts
; rd_ps: sptr = the next string (length-prefixed, in place); fp moves past it. Uses A, Y.
rd_ps
        lda fp
        sta sptr
        lda fp+1
        sta sptr+1
        ldy #0
        lda (fp),y
        sec
        adc fp                  ; fp += length + 1
        sta fp
        bcc +
        inc fp+1
+       rts

; rd_wg: window id and gadget id -> wi, gi; C = 1 if both are known. Uses A, X, Y.
rd_wg
        jsr rd8
        jsr win_find
        bcc +
        stx wi
        jsr rd8
        jsr gad_find
        bcc ++
        stx gi
        sec
        rts
+       jsr rd8                 ; (skip the gadget id)
        clc
++      rts

; ---- sending ---------------------------------------------------------------------------------
tx_n    !byte 0                 ; bytes in tx_buf

; tx_begin: a new frame of type A. Uses A.
tx_begin
        sta tx_buf+2            ; the type
        lda #3
        sta tx_n                ; length bytes filled in by tx_end
        rts
; tx_u8: append A. Keeps A, Y. Uses X.
tx_u8
        ldx tx_n
        sta tx_buf,x
        inc tx_n
        rts
; tx_ps: append the length-prefixed string at sptr, cut to TX_STR (124) characters: a frame holds at
; most the 3 header bytes, a window, a gadget and two such strings (LOGIN, 254 bytes), always inside
; tx_buf, so tx_n stays one byte and the frame length's high byte is always 0. A text box takes 124
; characters at most (the server may set up to 127). Uses A, X, Y.
TX_STR  = 124
tx_ps
        ldy #0
        lda (sptr),y
        cmp #TX_STR+1           ; longer than the cap?
        bcc +
        lda #TX_STR             ; then only TX_STR characters
+       jsr tx_u8               ; the (capped) length byte
        sta u7                  ; length byte + characters = cap + 1 ...
        inc u7                  ; ... bytes in all
        ldy #1                  ; the length byte is sent already: on with the characters
        bra +
-       lda (sptr),y
        jsr tx_u8
        iny
+       cpy u7
        bne -
        rts
; tx_end: send the frame (only while online). Uses A, X, Y.
tx_end
        lda m_state
        cmp #M_ONLINE
        bne +
        sec
        lda tx_n
        sbc #2                  ; length = type + payload
        sta tx_buf
        lda #0
        sta tx_buf+1
        ldx #0
-       lda tx_buf,x
        jsr uart_send
        inx
        cpx tx_n
        bne -
+       rts

; send_hello: HELLO with protocol 1, our build, caps 0, our name.
send_hello
        lda #$80                ; HELLO
        jsr tx_begin
        lda #1                  ; protocol 1
        jsr tx_u8
        lda #<CLIENT_BUILD
        jsr tx_u8
        lda #>CLIENT_BUILD
        jsr tx_u8
        lda #0                  ; caps 0
        jsr tx_u8
        lda #<s_client
        sta sptr
        lda #>s_client
        sta sptr+1
        jsr tx_ps
        jmp tx_end
s_client +pstr "C65 MegaNet"

; send_login: LOGIN (u8 flags, str name, str password) with the connect window's screen name
; and password; for New User (login_fl = LOGIN_NEW) the flag and an empty name and password,
; which starts the server's sign-up wizard.
send_login
        lda #$89                ; LOGIN
        jsr tx_begin
        lda login_fl
        jsr tx_u8
        lda login_fl
        beq +
        lda #0                  ; new user: two empty strings
        jsr tx_u8
        jsr tx_u8
        lda #<s_st_signup
        ldx #>s_st_signup
        bra ++
+       jsr connect_slot
        lda #CG_NAME
        jsr cfield
        jsr tx_ps               ; screen name
        lda #CG_PASS
        jsr cfield
        jsr tx_ps               ; password
        lda #<s_st_signon
        ldx #>s_st_signon
++      jsr status_ax
        jmp tx_end
; cfield: A = gadget id of the connect window (wi) -> sptr = its text. Uses A, X.
cfield
        jsr gad_find
        stx gi
        jsr g_buf
        lda gptr
        sta sptr
        lda gptr+1
        sta sptr+1
        rts

; net_click: button gi of a server window: VALUE for each text box of the window, then CLICK;
; a GF_CLOSES button's window closes on the client at once.
net_click
        ldx gi
        lda g_win,x
        sta wi
        lda gi
        pha                     ; keep the clicked gadget
        ldx #0
-       lda g_win,x
        cmp wi
        bne +
        lda g_kind,x
        cmp #K_TEXTBOX
        beq nc_val
        cmp #K_PASSWORD
        bne +
nc_val  phx
        stx gi
        lda #$82                ; VALUE
        jsr tx_begin
        jsr tx_wg
        jsr g_buf
        lda gptr
        sta sptr
        lda gptr+1
        sta sptr+1
        jsr tx_ps
        jsr tx_end
        plx
+       inx
        cpx #GMAX
        bne -
        pla                     ; and a TEXT for every edit area of the window
        pha
        tax
        lda g_win,x
        sta wi
        jsr send_texts
        pla
        sta gi
        lda #$81                ; CLICK
        jsr tx_begin
        jsr tx_wg
        jsr tx_end
        ldx gi                  ; GF_CLOSES: the window goes at once (the server's answer may
        lda g_fl,x              ; wait behind data already on its way)
        and #GF_CLOSES
        beq +
        lda g_win,x
        sta wi
        jsr win_close
        jmp focus_top
+       rts

; tx_wg: append gi's window id and gadget id. Uses A, X.
tx_wg
        ldx gi
        lda g_win,x
        tax
        lda w_id,x              ; the server's window id
        jsr tx_u8
        ldx gi
        lda g_id,x              ; the server's gadget id
        jmp tx_u8

; net_select: gadget gi: SELECT with its value (check box) or sel_index (list).
net_select
        ldx gi
        lda g_vl,x
        sta u0
        lda g_vh,x
        sta u1                  ; u1:u0 = the value
net_select_u
        lda #$83                ; SELECT
        jsr tx_begin
        jsr tx_wg
        lda u0
        jsr tx_u8
        lda u1
        jsr tx_u8
        jmp tx_end

; net_closed: the close box of server window wi: WIN_CLOSED, and the window goes.
net_closed
        lda #$86                ; WIN_CLOSED
        jsr tx_begin
        ldx wi
        lda w_id,x
        jsr tx_u8
        jsr tx_end
        jsr win_close
        jmp focus_top

; net_pick: MENU_PICK of A.
net_pick
        pha
        lda #$85                ; MENU_PICK
        jsr tx_begin
        pla
        jsr tx_u8
        jmp tx_end

; net_ping: PING.
net_ping
        lda #$8f                ; PING
        jsr tx_begin
        jmp tx_end

; ---- the server's messages ------------------------------------------------------------------------
; m_hello: the server's HELLO: answer with the LOGIN.
m_hello
        jmp send_login

; m_login: LOGIN_RESULT: u8 ok, str message.
m_login
        jsr rd8
        pha
        jsr rd_ps
        pla
        beq +
        lda #1                  ; signed on: the connect window goes, the menu bar comes
        sta signed
        jsr ntf_clear           ; no notification icons yet
        jsr connect_slot
        bcc ++
        ldx wi
        lda #0
        sta w_done,x
        jsr win_unz
++      jsr menu_reset
        jsr redraw_all
        jmp focus_top
+       lda #1                  ; refused (or sign-up cancelled): the reason on the status
        sta st_hold             ; line, kept there (connected still: Connect or New User)
        lda sptr
        ldx sptr+1
        jmp status_ax

; WIN_OPEN: u8 win, u16 x, u8 y, u16 w, u8 h, u8 flags, str title
m_winopen
        jsr rd8
        sta p_id
        jsr win_find            ; open already: the old picture is kept for now
        bcc +
        stx wi
        lda w_done,x
        beq +                   ; not shown: nothing on the screen
        lda w_pend,x
        bne +                   ; shown but still waiting to be drawn: nothing on the screen either
        jsr ghost_add           ; drawn: its picture stays until the new window is drawn (pend_draw)
+       jsr rd16
        sta p_x
        stx p_x+1
        jsr rd8
        sta p_y
        jsr rd16
        sta p_w
        stx p_w+1
        jsr rd8
        sta p_h
        jsr rd8
        and #$7f                ; (bit 7 is the client's own WF_BARE)
        sta p_fl
        ; keep it on the screen: x + w + 8 <= 640, 11 <= y, y + h + 18 <= 200
        clc
        lda p_x
        adc p_w
        sta u0
        lda p_x+1
        adc p_w+1
        sta u1                  ; u1:u0 = x + w
        lda u0
        cmp #<(SCR_W-8+1)
        lda u1
        sbc #>(SCR_W-8+1)
        bcc +                   ; fits
        sec                     ; x = 632 - w
        lda #<(SCR_W-8)
        sbc p_w
        sta p_x
        lda #>(SCR_W-8)
        sbc p_w+1
        sta p_x+1
        bcs +
        lda #0                  ; wider than the screen: x = 0
        sta p_x
        sta p_x+1
+       lda p_h
        clc
        adc p_y
        bcs +
        cmp #SCR_H-18+1
        bcc ++
+       lda #SCR_H-18           ; y = 182 - h
        sec
        sbc p_h
        sta p_y
++      lda p_y
        cmp #MENU_H
        bcs +
        lda #MENU_H             ; below the menu bar at least
        sta p_y
+       jsr win_new
        bcs +
        jsr rd_ps
        jsr w_title_ptr
        lda #63
        jmp set_ps              ; copy the title (at most 63 characters)
+       rts

m_winclose
        jsr rd8
        jsr win_find
        bcc +
        stx wi
        jsr win_close
        jmp focus_top
+       rts

; GADGET: u8 win, u8 gid, u8 kind, u16 x, u8 y, u16 w, u8 h, u8 flags, str text
m_gadget
        jsr rd8
        jsr win_find
        bcs +
        rts                     ; unknown window
+       stx wi
        jsr rd8
        sta p_id
        jsr rd8
        sta p_kind
        jsr rd16
        sta p_x
        stx p_x+1
        jsr rd8
        sta p_y
        jsr rd16
        sta p_w
        stx p_w+1
        jsr rd8
        sta p_h
        jsr rd8
        sta p_fl
        lda p_id                ; the same id again: replaced
        jsr gad_find
        bcc +
        jsr gad_free
+       jsr gad_new
        bcc +
        rts                     ; no room for another gadget
+       jsr rd_ps
        jsr g_buf
        lda #127
        jsr set_ps              ; copy the text (at most 127 characters)
        ldx gi
        ldy #0
        lda (gptr),y
        sta g_car,x             ; caret at the end of the text
        lda g_kind,x
        cmp #K_LISTBOX
        beq +
        cmp #K_DROPDOWN
        beq +
        cmp #K_EDIT
        beq mg_edit
        cmp #K_TEXTVIEW
        bne ++
        jmp st_alloc            ; a text view gets its line store
+       lda #$ff                ; list, drop-down: nothing selected
        sta g_vl,x
        sta g_vh,x
        jmp st_alloc
mg_edit lda #0                  ; edit area: caret at line 0, column 0
        sta g_car,x
        sta g_vl,x
        sta g_vh,x
        jmp st_alloc
++      rts

; SET_TEXT: u8 win, u8 gid, str text
m_settext
        jsr rd_wg
        bcs +
        rts                     ; unknown window or gadget
+       jsr rd_ps
        ldx gi
        lda g_kind,x
        cmp #K_EDIT
        bne +
        jsr view_clear          ; an edit area: emptied (the text is always "")
        ldx gi
        lda #0
        sta g_car,x
        sta g_vl,x
        bra st_dirty
+       cmp #K_TEXTVIEW
        bne +
        jsr view_clear          ; a text view: emptied, then the text (if any) as a line
        ldy #0
        lda (sptr),y
        beq st_dirty
        jmp view_append
+       jsr g_buf
        lda #127
        jsr set_ps
        ldx gi
        ldy #0
        lda (gptr),y
        sta g_car,x
        lda #0
        sta g_scr,x             ; scrolled back to the start
        jsr needtext_dirty
; st_dirty: mark gadget gi for redraw. Uses A, X.
st_dirty
        ldx gi
        lda #1
        sta g_dirty,x
        rts

; SET_VALUE: u8 win, u8 gid, u16 value
m_setvalue
        jsr rd_wg
        bcs +
        rts
+       jsr rd16
        ldy gi
        sta g_vl,y
        txa
        sta g_vh,y              ; the value, 16 bits
        lda g_kind,y
        cmp #K_LISTBOX          ; a list: the selection, the cheap redraw may do
        bne +
        ldx gi
        jmp dirty2
+       cmp #K_TEXTVIEW
        bne st_dirty
        jsr rv_info             ; a text view: the top line, at most the last page
        ldx gi
        lda g_vl,x
        sta rv_scr
        lda g_vh,x
        sta rv_scr+1
        jsr rv_setscr
        ldx gi
        jmp dirty2

; LIST_ROWS: u8 win, u8 gid, u16 total, u16 first, u8 n, n x str
m_listrows
        jsr rd_wg
        bcs +
        rts
+       ldx gi
        lda g_kind,x
        cmp #K_LISTBOX
        beq +
        cmp #K_DROPDOWN
        beq +
        rts                     ; not a list
+       jsr rd16
        sta v0
        stx v1                  ; v1:v0 = total rows
        jsr rd16
        sta v2                  ; v2 = first row sent
        cpx #0
        beq +
        lda #$c0                ; first past 255: none kept
        sta v2
+       jsr rd8
        sta v3                  ; v3 = number of rows
        jmp list_rows

; APPEND: u8 win, u8 gid, str line
m_append
        jsr rd_wg
        bcs +
        rts
+       jsr rd_ps
        ldx gi
        lda g_kind,x
        cmp #K_TEXTVIEW
        lbeq view_append
        cmp #K_EDIT
        lbeq edit_append
        rts

; FOCUS: u8 win, u8 gid
m_focus
        jsr rd_wg
        bcs +
        rts
+       ldx wi
        lda w_done,x
        bne +
        lda gi                  ; not shown yet: taken at WIN_DONE
        sta focus_g
        rts
+       jmp focus_set

; WIN_DONE: u8 win
m_windone
        jsr rd8
        jsr win_find
        bcs +
        rts
+       stx wi
        jsr key_hold            ; the key that led here does not reach the new window
        ldx wi                  ; shown now (on top, takes input), drawn at the next quiet
        lda #1                  ; moment (pend_draw): a burst of windows is drawn once
        sta w_done,x
        sta w_pend,x
        jsr pend_start          ; the quiet-moment timer starts with the first one
        jsr z_top               ; on top of the window order
        jmp focus_top

; POINTER: u8 busy: the pointer's fill grey while the server works (a page loading), white again
; after (clicks and keys still work). Uses A, Y.
m_pointer
        jsr rd8
        and #1                  ; C_WHITE (1) or C_GREY (2)
        inc
        sta $d027
        rts

; m_pong: PONG: nothing to do.
m_pong
        rts

; SET_FLAGS: u8 win, u8 gid, u8 flags
m_setflags
        jsr rd_wg
        bcs +
        rts
+       jsr rd8
        ldx gi
        sta g_fl,x
        jmp st_dirty

; ALERT: u8 icon, str title, str text
m_alert
        jsr rd8                 ; the icon is ignored
        jsr rd_ps               ; title
        lda sptr
        sta v4
        lda sptr+1
        sta v5
        jsr rd_ps               ; text
        jmp alert_open          ; title at v4/v5, text at sptr

; MENU: u8 n, n x (u8 id, u8 parent, str label)
m_menu
        jmp menu_set
