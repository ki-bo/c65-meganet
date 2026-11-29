; -----------------------------------------------------------------------------
; One-time set-up routines, called from entry (the start-up overlay: see main.asm). They lie in
; the overlay and are dead once ent2 runs, so nothing may call them later.
; -----------------------------------------------------------------------------

; ---- row table -------------------------------------------------------------------
; init_rowtab: ROWTAB_L/H = address of the first byte of each of the SCR_H pixel rows. Uses A, X, Y, t0, t1.
init_rowtab
        lda #<PLANE             ; t1:t0 = address of the first cell row
        sta t0
        lda #>PLANE
        sta t1
        ldx #0                  ; X = pixel row
--      ldy #0                  ; the 8 rows of a cell row are consecutive bytes
-       tya                     ; row address = cell row start + row in the cell
        clc
        adc t0
        sta ROWTAB_L,x          ; store the low byte
        lda t1                  ; high byte
        adc #0
        sta ROWTAB_H,x          ; store the high byte
        inx                     ; next pixel row
        cpx #SCR_H              ; all rows done?
        beq +
        iny                     ; next row within the cell
        cpy #8                  ; 8 rows of a cell done?
        bne -
        clc                     ; next cell row: 640 bytes on
        lda t0
        adc #<640
        sta t0
        lda t1
        adc #>640
        sta t1
        bra --                  ; start the next cell row
+       rts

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

; ---- the RAM expansion ----------------------------------------------------------------------
; rec_probe: rec_mb = 1 if a RAM expansion answers. $D0A0 written 0 reads back with bit 7
; clear only with the controller there; then a pattern written by DMA to $400C00 must read
; back from there and must not show up in bank 0 at $0C00 (without the RAM, $40xxxx mirrors
; internal RAM). Uses A, X.
rec_probe
        lda #0                  ; rec_mb = 0 until proven
        sta rec_mb
        sta $d0a0               ; write 0 to the controller register, read it back
        lda $d0a0
        bmi pb_out              ; bit 7 set: no controller
        ldx #3                  ; LBUF (the mirror's place) cleared, the pattern written
-       lda #0
        sta LBUF,x
        dex
        bpl -
        lda #4                  ; pattern is 4 bytes
        sta xd_n
        lda #0
        sta xd_n+1
        jsr pb_a                ; xd_d = LBUF's place at $400C00
        lda #<pb_pat            ; source = pb_pat in bank 0
        sta xd_s
        lda #>pb_pat
        sta xd_s+1
        lda #0
        sta xd_s+2
        jsr xdma                ; write it to $400C00
        jsr pb_a                ; xd_d = $400C00 again
        ldx #2                  ; source = $400C00 (xd_d as left by pb_a)
-       lda xd_d,x
        sta xd_s,x
        dex
        bpl -
        lda #<(LBUF+4)          ; destination LBUF+4 in bank 0 (the pattern's read-back)
        sta xd_d
        lda #>(LBUF+4)
        sta xd_d+1
        lda #0
        sta xd_d+2
        jsr xdma                ; read it back into LBUF+4
        ldx #3                  ; compare 4 bytes
-       lda LBUF,x              ; the mirror untouched
        bne pb_out
        lda LBUF+4,x            ; the pattern back
        cmp pb_pat,x
        bne pb_out
        dex
        bpl -
        inc rec_mb              ; expansion present
pb_out  rts                     ; return
pb_a    lda #<LBUF              ; xd_d = $400C00
        sta xd_d
        lda #>LBUF
        sta xd_d+1
        lda #$40
        sta xd_d+2
        rts
pb_pat  !byte $5a, $c6, $a5, $3c  ; test pattern
