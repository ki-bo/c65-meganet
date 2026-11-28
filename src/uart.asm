; -----------------------------------------------------------------------------
; 4510 UART at $D600 and the user-port handshake lines on CIA-B port B
; (high = on for all lines): PB1 RTS and PB2 DTR outputs, PB4 DCD, PB6 CTS, PB7 DSR
; inputs. TXD reaches the user port only while CIA-B PA2 is high.
; 19200 baud 8N1: count 22 (PAL 19276, NTSC 19452 baud).
; -----------------------------------------------------------------------------

UART_COUNT = 22

; uart_init: CIA-B lines, the UART, the receive interrupt, an empty ring. Uses A.
uart_init
        lda #$7f                ; CIA-B: no interrupts
        sta $dd0d               ; (interrupt mask: clear all sources)
        lda #$07                ; PA: VIC bank 0 (bits 1-0 = 11), PA2 high (TXD passes), IEC released
        sta $dd00
        lda #$3f                ; PA bits 0-5 outputs (VIC bank, IEC, TXD gate), 6-7 inputs
        sta $dd02
        lda #$06                ; PB1 RTS, PB2 DTR on
        sta $dd01               ; RTS and DTR high (on)
        sta $dd03               ; PB1, PB2 outputs; PB4, PB6, PB7 inputs
        lda #0
        sta $d605               ; no UART interrupts while setting up
        lda #<UART_COUNT        ; baud divisor, low and high byte
        sta $d603
        lda #>UART_COUNT
        sta $d604
        lda #$c0                ; transmitter and receiver on, async, 8 bits, no parity
        sta $d602
        lda $d600               ; nothing pending
        lda #<RXRING            ; ring empty: head (IRQ) and tail (main) at its start
        sta irq_rxh
        sta rxt
        lda #>RXRING
        sta irq_rxh+1
        sta rxt+1
        lda #$40                ; interrupt on a received byte
        sta $d605
        rts

; uart_send: send A (waits for room and for CTS). Keeps A, X, Y.
uart_send
        pha                     ; keep the byte
-       lda $d601               ; EMPTY: the data register takes the next byte
        and #$40                ; wait until the transmitter is ready
        beq -
-       lda $dd01               ; CTS (PB6) high
        and #$40                ; wait until the modem accepts data
        beq -
        pla                     ; the byte
        sta $d600               ; send it
        rts

; uart_send_ps: send the length-prefixed string at sptr. Uses A, Y.
uart_send_ps
        ldy #0
        lda (sptr),y            ; length byte
        beq +                   ; empty string: nothing to send
        sta u7                  ; u7 = bytes to send
-       iny
        lda (sptr),y            ; next character
        jsr uart_send
        cpy u7                  ; all sent?
        bne -
+       rts

; rx_get: the next received byte in A, C = 1; C = 0 if the ring is empty. Raises RTS
; again once the ring has drained below RING_HI_GO pages. Uses A, Y.
rx_get
        lda rxt                 ; tail = head: the ring is empty
        cmp irq_rxh
        bne +
        lda rxt+1
        cmp irq_rxh+1
        bne +
        clc                     ; nothing received
        rts
+       ldy #0
        lda (rxt),y             ; the byte at the tail
        pha
        inw rxt                 ; advance the tail
        lda rxt+1
        cmp #>RXRING_END        ; wrap at the end of the ring
        bne +
        lda #>RXRING
        sta rxt+1
+       lda irq_rxh+1           ; fill level in pages
        sec
        sbc rxt+1
        and #$0f                ; (head - tail) in pages, modulo the ring size
        cmp #RING_HI_GO
        bcs +                   ; still too full
        lda #$02
        tsb $dd01               ; RTS high again: the modem may send
+       pla                     ; the byte
        sec                     ; C = 1: got one
        rts

; rx_flush: drop everything received so far. Uses A.
rx_flush
        php
        sei                     ; the IRQ moves the head
        lda irq_rxh             ; tail = head: ring empty
        sta rxt
        lda irq_rxh+1
        sta rxt+1
        plp
        lda #$02
        tsb $dd01               ; RTS high: the modem may send again
        rts

; dcd: C = 1 if the carrier line (PB4) is on. Uses A.
dcd
        lda $dd01
        and #$10                ; PB4 = DCD
        cmp #$10                ; C = 1 if set
        rts
