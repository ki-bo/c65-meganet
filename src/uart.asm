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
        sta $dd0d
        lda #$07                ; PA: VIC bank 0 (bits 1-0 = 11), PA2 high (TXD passes), IEC released
        sta $dd00
        lda #$3f
        sta $dd02
        lda #$06                ; PB1 RTS, PB2 DTR on
        sta $dd01
        sta $dd03
        lda #0
        sta $d605               ; no UART interrupts while setting up
        lda #<UART_COUNT
        sta $d603
        lda #>UART_COUNT
        sta $d604
        lda #$c0                ; transmitter and receiver on, async, 8 bits, no parity
        sta $d602
        lda $d600               ; nothing pending
        lda #<RXRING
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
        pha
-       lda $d601               ; EMPTY: the data register takes the next byte
        and #$40
        beq -
-       lda $dd01               ; CTS (PB6) high
        and #$40
        beq -
        pla
        sta $d600
        rts

; uart_send_ps: send the length-prefixed string at sptr. Uses A, Y.
uart_send_ps
        ldy #0
        lda (sptr),y
        beq +
        sta u7
-       iny
        lda (sptr),y
        jsr uart_send
        cpy u7
        bne -
+       rts

; rx_get: the next received byte in A, C = 1; C = 0 if the ring is empty. Raises RTS
; again once the ring has drained below RING_HI_GO pages. Uses A, Y.
rx_get
        lda rxt
        cmp irq_rxh
        bne +
        lda rxt+1
        cmp irq_rxh+1
        bne +
        clc
        rts
+       ldy #0
        lda (rxt),y
        pha
        inw rxt
        lda rxt+1
        cmp #>RXRING_END
        bne +
        lda #>RXRING
        sta rxt+1
+       lda irq_rxh+1           ; fill level in pages
        sec
        sbc rxt+1
        and #$0f
        cmp #RING_HI_GO
        bcs +
        lda #$02
        tsb $dd01
+       pla
        sec
        rts

; rx_flush: drop everything received so far. Uses A.
rx_flush
        php
        sei
        lda irq_rxh
        sta rxt
        lda irq_rxh+1
        sta rxt+1
        plp
        lda #$02
        tsb $dd01
        rts

; dcd: C = 1 if the carrier line (PB4) is on. Uses A.
dcd
        lda $dd01
        and #$10
        cmp #$10
        rts
