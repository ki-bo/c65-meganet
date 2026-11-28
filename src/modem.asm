; -----------------------------------------------------------------------------
; Hayes modem: dialling, result lines, hanging up. Result codes are text lines
; (CR LF); echo stays on, so the echoed command lines come back and match nothing.
; Bytes outside printable ASCII are skipped while reading lines (the modem's RFC 2217
; probe FF FD 2C may arrive when it attaches).
; States: M_IDLE, M_ATZ (ATZ sent, waiting for OK), M_DIAL (ATD sent, waiting for
; CONNECT), M_ONLINE (data), M_HANG1 (silence before +++), M_HANG2 (silence after +++),
; M_HANG3 (ATH sent, waiting for OK); the phone book: M_INIT (ATZ at the start, waiting
; for OK), M_BOOK (AT&Z? sent: one line "n,NAME,HOST:PORT" a used slot, then OK; a modem
; without a book answers ERROR), M_CMD (AT&Zn=... sent, waiting for OK or ERROR).
; Hooks in the application: on_online (connected), on_offline (A = reason string,
; low byte; X = high byte), on_data (A = a byte received online), status_ps (sptr).
; -----------------------------------------------------------------------------

M_IDLE   = 0
M_ATZ    = 1
M_DIAL   = 2
M_ONLINE = 3
M_HANG1  = 4
M_HANG2  = 5
M_HANG3  = 6
M_INIT   = 7
M_BOOK   = 8
M_CMD    = 9

GUARD    = 70                   ; frames of silence around +++ (1.4 s PAL, 1.2 s NTSC)

m_state !byte M_IDLE
m_tmr   !word 0                 ; deadline (frame count)
m_line  !fill 81, 0             ; length-prefixed result line, 80 characters at most
m_host  !fill 64, 0             ; length-prefixed "host:port" to dial

; tmr_set: deadline = now + A frames. Uses A.
tmr_set
        sei
        clc
        adc frames
        sta m_tmr
        lda frames+1
        adc #0
        sta m_tmr+1
        cli
        rts
; tmr_over: C = 1 once the deadline has passed. Uses A.
tmr_over
        sei
        lda frames
        sec
        sbc m_tmr
        lda frames+1
        sbc m_tmr+1
        cli
        bmi +
        sec
        rts
+       clc
        rts

; modem_dial: dial m_host. Uses everything.
modem_dial
        jsr rx_flush
        lda #0
        sta m_line
        lda #M_ATZ
        sta m_state
        jmp m_send_atz

m_send_atz
        lda #<s_atz
        sta sptr
        lda #>s_atz
        sta sptr+1
        jsr uart_send_ps
        lda #150                ; 3 s for the answer, then again
        jsr tmr_set
        lda #<s_st_atz
        ldx #>s_st_atz
        jmp status_ax

; modem_hangup: leave the line (online or while dialling). Uses everything.
modem_hangup
        lda m_state
        cmp #M_DIAL
        bne +
        lda #K_RET              ; a character stops the dialling
        jsr uart_send
        lda #M_IDLE
        sta m_state
        lda #<s_st_cancel
        ldx #>s_st_cancel
        jmp on_offline
+       cmp #M_ATZ
        bne +
        lda #M_IDLE
        sta m_state
        lda #<s_st_cancel
        ldx #>s_st_cancel
        jmp on_offline
+       cmp #M_ONLINE
        beq +
        rts
+       lda #M_HANG1
        sta m_state
        lda #GUARD
        jsr tmr_set
        lda #<s_st_hang
        ldx #>s_st_hang
        jmp status_ax

; modem_poll: from the main loop. Uses everything.
modem_poll
        lda m_state
        cmp #M_ONLINE
        bne mp_lines
-       jsr rx_get              ; online: every byte to the application
        bcc +
        bbr0 m_skiplf,++        ; the LF after CONNECT's CR is not data
        rmb0 m_skiplf
        cmp #10
        beq -
++      jsr on_data
        lda m_state
        cmp #M_ONLINE
        beq -
+       rts
mp_lines
        jsr rx_get              ; other states: result lines
        bcc mp_timer
        cmp #13
        beq mp_eol
        cmp #10
        beq mp_eol
        cmp #' '
        bcc mp_lines
        cmp #$7f
        bcs mp_lines
        ldx m_line
        cpx #80
        bcs mp_lines
        inx
        sta m_line,x
        stx m_line
        bra mp_lines
mp_eol  lda m_line
        beq mp_lines
        jsr m_result
        lda #0
        sta m_line
        lda m_state             ; online now: the rest is data, for the next call
        cmp #M_ONLINE
        bne mp_lines
        rts
mp_timer
        jsr tmr_over
        bcs +
        rts
+       lda m_state
        cmp #M_ATZ
        bne +
        lda #<s_st_nomodem      ; no answer to ATZ: again
        ldx #>s_st_nomodem
        jsr status_ax
        lda #<s_atz
        sta sptr
        lda #>s_atz
        sta sptr+1
        jsr uart_send_ps
        lda #150
        jmp tmr_set
+       cmp #M_INIT             ; the phone book: no answer, none
        bcc +
        lda #M_IDLE
        sta m_state
        lda #<s_pb_noans
        ldx #>s_pb_noans
        jmp pb_note
+       cmp #M_DIAL
        bne +
        lda #M_IDLE
        sta m_state
        lda #<s_st_timeout
        ldx #>s_st_timeout
        jmp on_offline
+       cmp #M_HANG1
        bne +
        lda #<s_plus            ; +++ then silence again
        sta sptr
        lda #>s_plus
        sta sptr+1
        jsr uart_send_ps
        lda #M_HANG2
        sta m_state
        lda #GUARD
        jmp tmr_set
+       cmp #M_HANG2
        bne +
        lda #<s_ath
        sta sptr
        lda #>s_ath
        sta sptr+1
        jsr uart_send_ps
        lda #M_HANG3
        sta m_state
        lda #150
        jmp tmr_set
+       cmp #M_HANG3
        bne +
        lda #M_IDLE             ; no OK to ATH: idle anyway
        sta m_state
        lda #<s_st_hungup
        ldx #>s_st_hungup
        jmp on_offline
+       rts

; m_result: a result line in m_line.
m_result
        lda m_state
        cmp #M_INIT             ; the start-up ATZ answered: the book
        bne +
        jsr m_isok
        bcc mr_rts
        jmp book_ask
+       cmp #M_CMD              ; a slot stored or cleared: the book again
        bne +
        jsr m_iserr
        bcc ++
        lda #<s_pb_err
        ldx #>s_pb_err
        jsr pb_note
        jmp book_ask
++      jsr m_isok
        bcc mr_rts
        jmp book_ask
+       cmp #M_BOOK
        bne +
        jmp book_line
mr_rts  rts
+       cmp #M_ATZ
        bne mr_dial
        lda #<s_ok
        ldx #>s_ok
        jsr m_match
        bcs +
        rts
+       lda #<s_atd             ; OK: dial
        sta sptr
        lda #>s_atd
        sta sptr+1
        jsr uart_send_ps
        lda #<m_host
        sta sptr
        lda #>m_host
        sta sptr+1
        jsr uart_send_ps
        lda #13
        jsr uart_send
        lda #M_DIAL
        sta m_state
        lda #0                  ; 60 s (3000 frames PAL)
        jsr tmr_set
        lda m_tmr+1
        clc
        adc #12
        sta m_tmr+1
        lda #<s_st_dial
        ldx #>s_st_dial
        jmp status_ax
mr_dial cmp #M_DIAL
        bne mr_hang
        lda #<s_connect
        ldx #>s_connect
        jsr m_match
        bcc +
        lda #M_ONLINE
        sta m_state
        smb0 m_skiplf
        jmp on_online
+       ldx #0                  ; a failure code: back to idle with the modem's words
mr_fl   cpx #FAILS
        beq mr_none
        stx u5
        lda fail_h,x
        pha
        lda fail_l,x
        plx
        jsr m_match
        ldx u5
        bcs mr_fail
        inx
        bra mr_fl
mr_fail lda #M_IDLE
        sta m_state
        lda #<m_line
        ldx #>m_line
        jmp on_offline
mr_none rts
mr_hang cmp #M_HANG3
        bne +
        lda #<s_ok
        ldx #>s_ok
        jsr m_match
        bcc +
        lda #M_IDLE
        sta m_state
        lda #<s_st_hungup
        ldx #>s_st_hungup
        jmp on_offline
+       rts

; m_isok / m_iserr: is m_line OK / ERROR? C = 1 yes. Uses A, X, Y, mptr.
m_isok
        lda #<s_ok
        ldx #>s_ok
        bra m_match
m_iserr
        lda #<s_error
        ldx #>s_error
        ; fall through
; m_match: does m_line start with the length-prefixed string at A (low) / X (high)?
; C = 1 yes. Uses A, X, Y, mptr.
m_match
        sta mptr
        stx mptr+1
        ldy #0
        lda (mptr),y
        cmp m_line
        beq +
        bcs mm_no               ; longer than the line
+       tax
        beq mm_yes
-       iny
        lda (mptr),y
        cmp m_line,y
        bne mm_no
        dex
        bne -
mm_yes  sec
        rts
mm_no   clc
        rts

FAILS = 5
fail_l  !byte <s_nocarrier, <s_busy, <s_noanswer, <s_error, <s_nodial
fail_h  !byte >s_nocarrier, >s_busy, >s_noanswer, >s_error, >s_nodial

s_atz       +pstr_cr "ATZ"
s_atd       +pstr "ATD"
s_ath       +pstr_cr "ATH"
s_plus      +pstr "+++"
s_ok        +pstr "OK"
s_connect   +pstr "CONNECT"
s_nocarrier +pstr "NO CARRIER"
s_busy      +pstr "BUSY"
s_noanswer  +pstr "NO ANSWER"
s_error     +pstr "ERROR"
s_nodial    +pstr "NO DIALTONE"
s_st_atz    +pstr "Modem: ATZ ..."
s_st_nomodem +pstr "No answer to ATZ: is the modem attached? Trying again ..."
s_st_dial   +pstr "Dialling ..."
s_st_timeout +pstr "No answer from the modem."
s_st_cancel +pstr "Cancelled."
s_st_hang   +pstr "Hanging up ..."
s_st_hungup +pstr "Hung up."
s_atzq      +pstr_cr "AT&Z?"
s_pb_noans  +pstr "The modem does not answer: no phone book."
s_pb_none   +pstr "The modem has no phone book."
s_pb_err    +pstr "The modem refused it (ERROR)."

; modem_init: ATZ at the start; its OK asks for the phone book. Uses everything.
modem_init
        jsr rx_flush
        lda #0
        sta m_line
        lda #M_INIT
        sta m_state
        lda #<s_atz
        sta sptr
        lda #>s_atz
        sta sptr+1
        jsr uart_send_ps
        lda #150
        jmp tmr_set

; book_ask: AT&Z?; the list empties and fills from the answer. Uses everything.
book_ask
        jsr pb_clear
        lda #<s_atzq
        sta sptr
        lda #>s_atzq
        sta sptr+1
        jsr uart_send_ps
        lda #M_BOOK
        ; fall through
; m_wait: state A, its answer within 3 s. Uses A.
m_wait
        sta m_state
        lda #150
        jmp tmr_set

; book_line: a line of the AT&Z? answer: a slot "n,NAME,HOST:PORT", OK (the end) or ERROR
; (no phone book). Uses everything.
book_line
        jsr m_isok
        bcc +
        lda #M_IDLE
        sta m_state
        rts
+       jsr m_iserr
        bcc +
        lda #M_IDLE
        sta m_state
        lda #<s_pb_none
        ldx #>s_pb_none
        jmp pb_note
+       lda m_line+1            ; "d," at the start
        cmp #'0'
        bcc +
        cmp #'9'+1
        bcs +
        lda m_line+2
        cmp #','
        bne +
        jmp pb_add
+       rts                     ; (the echoed command)
