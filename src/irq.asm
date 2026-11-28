; -----------------------------------------------------------------------------
; Interrupts: the UART receiver (every received byte) and a raster interrupt once a
; frame (frame counter, 1351 mouse and pointer sprite, keyboard scan).
; The handler saves A, X, Y, Z; it relies on B = $00 and on its code and data lying
; outside the plane window, so it works whichever plane the main program has mapped.
; The frame part runs with interrupts enabled again, so the UART is served during it.
; -----------------------------------------------------------------------------

; key codes beyond ASCII
; key codes beyond ASCII (the key buffer holds one byte per key)
K_DEL   = 8
K_TAB   = 9
K_RET   = 13
K_ESC   = 27
K_UP    = $80
K_DOWN  = $81
K_LEFT  = $82
K_RIGHT = $83
K_HOME  = $84
K_CLR   = $85
K_INS   = $86
K_HELP  = $87
K_BTAB  = $88
K_PGUP  = $89                   ; CTRL + CRSR UP (the C65 has no page keys; CRSR UP is
K_PGDN  = $8a                   ; CRSR DOWN with RIGHT SHIFT, so SHIFT cannot make a page)
K_F1    = $90                   ; F1-F14 = $90-$9D

RING_HI_STOP = $0e              ; RTS dropped with 3.5 KB in the ring
RING_HI_GO   = $08              ; and raised again below 2 KB (main side)

; irq_entry: the IRQ vector. Saves A, X, Y, Z, serves the UART, then the raster frame part.
; Z is set to 0 for the code below.
irq_entry
        pha
        phx
        phy
        phz
        ldz #0
        jsr uart_rx_irq         ; every interrupt: empty the UART
        lda $d019               ; raster?
        and #$01
        beq irq_out             ; not the raster: done
        sta $d019               ; acknowledge the raster interrupt
        lda irq_busy            ; the frame part never runs twice at once
        bne irq_out             ; frame part still running (nested interrupt)
        inc irq_busy
        cli                     ; the UART may interrupt the frame part
        jsr frame_work
        sei
        dec irq_busy
irq_out plz
        ply
        plx
        pla
; nmi_entry: NMI vector, ignored.
nmi_entry
        rti

irq_busy !byte 0                ; non-zero while frame_work runs

; ---- UART receiver ------------------------------------------------------------------
; uart_rx_irq: move every received byte into the ring; drop RTS when it is nearly full.
; Uses A, Y.
uart_rx_irq
        lda $d601               ; UART status
        bit #$0c                ; framing or parity: no byte; read and discard
        beq +
        lda $d600
        inc rx_errors
        bra uart_rx_irq         ; look again
+       bit #$02                ; overrun: a later byte was lost, the one held is good
        beq +
        inc rx_errors
        ora #$01                ; treat as FULL: take the byte
+       lsr                     ; FULL -> C
        bcc ur_rts              ; no byte waiting
        lda irq_rxh             ; ring full? (head + 1 = tail)
        clc
        adc #1
        sta urx_t               ; head + 1: low byte in urx_t, high byte in A
        lda irq_rxh+1
        adc #0
        cmp #>RXRING_END
        bne +
        lda #>RXRING            ; wrap at the end of the ring
+       cmp rxt+1
        bne ur_put
        lda urx_t
        cmp rxt
        bne ur_put
        lda $d600               ; full: the byte is lost
        inc rx_dropped
        bra uart_rx_irq
ur_put  lda $d600
        ldy #0
        sta (irq_rxh),y         ; store at the head
        inw irq_rxh             ; advance the head
        lda irq_rxh+1
        cmp #>RXRING_END
        bne uart_rx_irq
        lda #>RXRING            ; wrap
        sta irq_rxh+1
        bra uart_rx_irq
ur_rts  lda irq_rxh+1           ; RTS off when the ring holds RING_HI_STOP pages or more
        sec
        sbc rxt+1
        and #$0f                ; fill level in pages
        cmp #RING_HI_STOP
        bcc +
        lda #$02
        trb $dd01               ; RTS low: the modem must stop sending
+       rts

urx_t      !byte 0              ; the UART IRQ's own temporary (it nests in the frame work)
rx_errors  !byte 0              ; framing, parity and overrun errors seen
rx_dropped !byte 0              ; bytes lost because the ring was full

; ---- frame work ------------------------------------------------------------------------

; frame_work: once a frame (raster IRQ, interrupts enabled): frame counter, mouse, keyboard, debug mailbox.
; Uses A, X, Y.
frame_work
        inw frames
        jsr mouse_pots          ; first, while the port has been selected all frame
        jsr kbd_scan            ; keys and joysticks (changes the CIA-A port A, hence the next lines)
        lda mouse_sel           ; select the mouse's port for the next measurement
        sta $dc00
        jsr dbg_mouse           ; the debug mailbox may override the mouse
        jsr mouse_move          ; apply the movement, place the sprites
        rts

; ---- debug mouse mailbox ---------------------------------------------------------------
; DBG+0/1 x (0-639), +2 y (0-199), +3 buttons (bit 0 left, bit 1 right), +4 go:
; 1 = pointer to x/y and the buttons as given (held until the next go), 2 = pointer to x/y
; and a left click (pressed 6 frames, then released), 3 = pointer to x/y and a double click
; (two such clicks 8 frames apart). The IRQ clears go when taken.
; +5 non-zero: the pointer's x,y shown at the right end of the menu bar.
DBG = $0f00
dbg_btn !byte 0                 ; buttons the mailbox holds (or the click pattern's current value)
dbg_clk !byte 0                 ; frames left of a mailbox click pattern

; dbg_mouse: apply the debug mailbox at DBG to mouse_x/y/btn (see above). Uses A, X.
dbg_mouse
        lda dbg_clk             ; a click running: buttons from the pattern
        beq +
        dec dbg_clk
        ldx dbg_clk
        lda dbg_pat,x
        sta dbg_btn
+       lda DBG+4
        bne +
        lda dbg_btn             ; held buttons join the 1351's
        tsb mouse_btn
        rts                     ; no new command
+       pha                     ; the go value
        lda #0
        sta DBG+4               ; the command is taken
        lda DBG                 ; x, at most 639
        ldx DBG+1
        cpx #>640
        bcc ++
        bne +
        cmp #<640
        bcc ++
+       lda #<639               ; clamp to the last column
        ldx #>639
++      sta mouse_x
        stx mouse_x+1
        lda DBG+2               ; y, at most 199
        cmp #SCR_H
        bcc +
        lda #SCR_H-1            ; clamp to the last row
+       sta mouse_y
        pla
        ldx #7                  ; X = pattern start for a single click (6 frames pressed)
        cmp #2
        beq +
        ldx #21                 ; double click: the long pattern
        cmp #3
        beq +
        lda DBG+3               ; go = 1: the buttons as given
        and #3
        sta dbg_btn
        lda #0
        sta dbg_clk
        bra ++
+       lda #1                  ; click: left button down now, the pattern runs on
        sta dbg_btn
        stx dbg_clk
++      lda dbg_btn
        tsb mouse_btn
        rts
; left button by dbg_clk after the decrement (index 0 = released)
dbg_pat !byte 0,1,1,1,1,1,1,0,0,0,0,0,0,0,0,1,1,1,1,1,1

; ---- 1351 mouse ------------------------------------------------------------------------
; Proportional mode: POTX / POTY ($D419 / $D41A) carry the position mod 64 in bits 6-1.
; The port is selected through CIA-A PA6 (port 1) or PA7 (port 2); the buttons are
; the joystick lines fire (left) and up (right). SID reads are made in SLOW.
mouse_port !byte 1              ; 1 or 2 (the setting)
mouse_sel  !byte $7f            ; CIA-A port A value that selects it: $7F port 1, $BF port 2
mouse_x    !word 320            ; pointer position, 0-639
mouse_y    !byte 100            ; 0-199
mouse_btn  !byte 0              ; bit 0 left, bit 1 right
mouse_old  !byte 0, 0           ; last POTX, POTY used
mouse_new  !byte 0, 0           ; current POTX, POTY

; mouse_pots: read POTX/POTY into mouse_new, once per frame, with the SID in SLOW. Uses A.
mouse_pots
        lda #$40                ; SLOW for the SID
        trb $d031               ; SLOW on (SID needs the 1 MHz bus)
        nop
        nop
        lda $d419               ; one reading a frame (the port selected since the last one)
        sta mouse_new
        lda $d41a
        sta mouse_new+1
        lda #$40
        tsb $d031               ; FAST again
        lda mouse_first         ; the first reading only sets the start values
        bne +
        inc mouse_first
        lda mouse_new
        sta mouse_old
        lda mouse_new+1
        sta mouse_old+1
+
        rts
mouse_first !byte 0             ; 0 until the first reading is taken
; md_tab: movement for a raw POT difference d = 0..127 (mod 128): d < 64: d >> 1; otherwise
; v = d | $C1 (bit 0 forced, sign bits set): $FF (d = -2, -1) no movement, else v >> 1 with
; the sign kept.
md_tab
!for d, 0, 127 {
        !if d < 64 {
                !byte d >> 1
        } else {
                !if (d | $c1) = $ff {
                        !byte 0
                } else {
                        !byte ((d | $c1) >> 1) | $80
                }
        }
}

; mdelta: X = 0 (x) or 1 (y). A = signed movement. The raw difference of the POT values,
; taken mod 128, is turned into the movement by md_tab, which gives the same steps as BASIC's
; MOUSE ON: 0..63 halved (rounded down); -64..-3 as the half rounded towards -infinity of
; the odd value next to it; -2..1 no movement (noise). The old value is replaced only when the
; pointer moves, so slow motion adds up. Uses A, Y.
mdelta
        lda mouse_new,x
        sec
        sbc mouse_old,x         ; difference of the readings
        and #$7f                ; mod 128
        tay
        lda md_tab,y            ; signed movement
        beq md_none             ; no movement: keep the old reading
md_take pha
        lda mouse_new,x
        sta mouse_old,x         ; the old reading follows
        pla
        rts
md_none lda #0
        rts

; mouse_move: apply the movement, clamp, place the pointer sprites. Uses A, X, Y.
mouse_move
        ldx #0
        jsr mdelta              ; x: two pixels per step
        sta irq_t0
        lda #0
        bit irq_t0
        bpl +
        lda #$ff                ; sign extension
+       sta irq_t1              ; irq_t1:irq_t0 = signed step
        asl irq_t0
        rol irq_t1              ; x step * 2 (16-bit)
        clc
        lda mouse_x
        adc irq_t0
        sta mouse_x
        lda mouse_x+1
        adc irq_t1
        sta mouse_x+1
        bpl +                   ; below 0: 0
        lda #0
        sta mouse_x
        sta mouse_x+1
+       lda mouse_x             ; above 638: 638
        cmp #<638
        lda mouse_x+1
        sbc #>638
        bcc +
        lda #<638
        sta mouse_x
        lda #>638
        sta mouse_x+1
+       ldx #1
        jsr mdelta              ; y: the POT value grows upwards
        sta irq_t0
        bit irq_t0
        bmi mm_down
        lda mouse_y             ; up: y - step, not below 0
        sec
        sbc irq_t0
        bcs mm_y
        lda #0
        bra mm_y
mm_down lda irq_t0              ; down: y + |step|, not past the last row
        neg
        clc
        adc mouse_y
        bcs +
        cmp #SCR_H
        bcc mm_y
+       lda #SCR_H-1
mm_y    sta mouse_y
        ; sprites: X = 24 + x / 2 (320 grid), Y = 50 + y
        lda mouse_x+1
        sta irq_t1
        lda mouse_x
        lsr irq_t1
        ror                     ; x / 2
        clc
        adc #24
        sta $d000
        sta $d002               ; both sprites at the same place
        lda irq_t1
        adc #0
        beq +
        lda #$03
+       sta $d010               ; X bit 8 of both sprites
        lda mouse_y
        clc
        adc #50
        sta $d001
        sta $d003
        rts

; ---- keyboard ----------------------------------------------------------------------------
; Scans the C65 matrix: columns 0-7 through CIA-A port A, column 8 through port E bit 1,
; rows through CIA-A port B; CAPS LOCK on port E bit 0. Joystick port 1 lines (rows) are
; masked out. New key presses (and auto-repeat of the last one) go into the key buffer.
kmat    !fill 9, 0              ; 1 = pressed
kprev   !fill 9, 0              ; the matrix of the previous scan
kb_last !byte $ff               ; key number held for repeat, $FF none
kb_rep  !byte 0                 ; frames until the next repeat
kb_mods !byte 0                 ; bit 0 shift, bit 1 ctrl, bit 2 C=, bit 3 alt, bit 4 caps lock
kbuf    !fill 16, 0             ; key buffer (ring of 16)
kb_cand !byte $ff               ; a new key seen in one scan, waiting for the second
kb_hold !byte 0                 ; 1: keys ignored until all are released (key_hold)
kb_head !byte 0                 ; IRQ side
kb_tail !byte 0                 ; main side
joy1    !byte 0                 ; 1 = active: bit 0 up, 1 down, 2 left, 3 right, 4 fire
joy2    !byte 0

KB_DELAY = 25                   ; frames before repeat
KB_RATE  = 3                    ; frames between repeats

; kbd_scan: scan the matrix and both joystick ports; fill joy1, joy2, mouse_btn, kmat, kb_mods and the key
; buffer. A new key counts when two scans in a row see it. Uses A, X, Y, irq_t0, irq_t1.
kbd_scan
        lda #$ff                ; all columns high: rows show joystick port 1 only
        sta $dc02
        sta $dc00
        lda #0
        sta $dc03               ; port B inputs
        jsr kb_settle
        lda $dc01
        eor #$ff
        and #$1f
        sta joy1
        lda #0                  ; port A as inputs: joystick port 2
        sta $dc02
        jsr kb_settle
        lda $dc00
        eor #$ff
        and #$1f
        sta joy2
        lda #$ff
        sta $dc02               ; port A outputs again
        ldx mouse_port          ; mouse buttons: fire = left, up = right
        lda joy1
        cpx #1
        beq +
        lda joy2
+       tay
        and #$10                ; fire
        lsr
        lsr
        lsr
        lsr
        sta irq_t0
        tya
        and #$01                ; up
        asl
        ora irq_t0
        sta mouse_btn
        lda #$fe                ; columns 0-7
        ldx #0
-       sta $dc00
        pha
        jsr kb_settle
        lda $dc01
        eor #$ff                ; rows pressed = 1
        sta irq_t0
        lda joy1
        eor #$ff
        and irq_t0              ; joystick 1 lines are not keys
        sta kmat,x
        pla
        sec
        rol                     ; next column low
        inx
        cpx #8
        bne -
        lda #$ff
        sta $dc00
        lda #$02                ; column 8: port E bit 1 low
        tsb $d608
        trb $d607
        jsr kb_settle
        lda $dc01
        eor #$ff
        sta irq_t0
        lda joy1
        eor #$ff
        and irq_t0
        sta kmat+8
        lda #$02
        tsb $d607               ; column 8 off again
        jsr kb_settle           ; port 1 again: changed during the scan -> scan not used
        lda $dc01
        eor #$ff
        and #$1f
        cmp joy1
        beq +
        rts
+       ; modifiers
        lda #0
        sta irq_t0
        lda kmat+1              ; left shift C1/R7
        and #$80
        bne +
        lda kmat+6              ; right shift C6/R4
        and #$10
        beq ++
+       lda #$01
        tsb irq_t0
++      lda kmat+7              ; CTRL C7/R2
        and #$04
        beq +
        lda #$02
        tsb irq_t0
+       lda kmat+7              ; C= C7/R5
        and #$20
        beq +
        lda #$04
        tsb irq_t0
+       lda kmat+8              ; ALT C8/R2
        and #$04
        beq +
        lda #$08
        tsb irq_t0
+       lda $d607               ; CAPS LOCK: bit 0 low while locked
        and #$01
        bne +
        lda #$10
        tsb irq_t0
+       lda irq_t0
        sta kb_mods
        lda kb_hold             ; after a window opened: nothing until every key is up
        beq kb_scan_new
        ldx #8
-       lda kmat,x
        and kb_nomod,x
        bne +
        dex
        bpl -
        lda #0                  ; all up: keys count again from the next frame
        sta kb_hold
+       lda #$ff
        sta kb_last             ; no repeat while held off
        jmp kb_copy
kb_scan_new
        ; a new key?
        ldx #0
kb_find lda kprev,x
        eor #$ff
        and kmat,x              ; pressed now, not before
        and kb_nomod,x
        bne kb_new
        inx
        cpx #9
        bne kb_find
        ; none new: repeat the held key
        lda #$ff
        sta kb_cand
        ldx kb_last
        bmi kb_copy             ; no key held
        txa
        lsr
        lsr
        lsr
        tay                     ; column
        txa
        and #7                  ; row
        tax
        lda kbit,x
        and kmat,y
        bne +
        lda #$ff                ; released
        sta kb_last
        bra kb_copy
+       dec kb_rep
        bne kb_copy
        lda #KB_RATE
        sta kb_rep
        lda kb_last
        jsr kb_emit
        bra kb_copy
kb_new  ldy #$ff                ; the lowest new bit: row
-       iny
        lsr
        bcc -
        stx irq_t0              ; key number = column * 8 + row
        tya
        sta irq_t1
        lda irq_t0
        asl
        asl
        asl
        ora irq_t1
        cmp kb_cand             ; a new key counts when two scans in a row see it
        beq +
        sta kb_cand
        rts                     ; (kprev unchanged: still new at the next scan)
+       ldx #$ff                ; confirmed
        stx kb_cand
        sta kb_last             ; it becomes the repeating key
        lda #KB_DELAY
        sta kb_rep
        lda kb_last
        jsr kb_emit
kb_copy ldx #8
-       lda kmat,x
        sta kprev,x
        dex
        bpl -
        rts

; kb_settle: short wait for the keyboard lines to settle after a column change. Uses Y.
kb_settle
        ldy #6
-       dey
        bne -
        rts

; kb_emit: A = key number -> its code (shift table with shift, letters upper case with
; CAPS LOCK) into the key buffer. Uses A, X, Y.
kb_emit
        tax
        lda kb_mods
        and #$01                ; shift?
        beq +
        lda kb_shift,x
        bra ++
+       lda kb_norm,x
++      beq kb_eout             ; 0: no code for this key
        tay
        lda kb_mods             ; CTRL with a vertical cursor key: a page
        and #$02
        beq +
        cpy #K_UP
        bne ++
        ldy #K_PGUP
++      cpy #K_DOWN
        bne +
        ldy #K_PGDN
+       lda kb_mods
        and #$10
        beq +
        cpy #'a'
        bcc +
        cpy #'z'+1
        bcs +
        tya
        sec
        sbc #$20                ; to upper case
        tay
+       ldx kb_head
        tya
        sta kbuf,x
        inx
        txa
        and #$0f
        cmp kb_tail
        beq kb_eout             ; buffer full: dropped
        sta kb_head
kb_eout rts

kbit    !byte $01, $02, $04, $08, $10, $20, $40, $80 ; bit for row 0-7
; keys that count as key presses (modifiers left out): per column, rows
kb_nomod
        !byte $ff, $7f, $ff, $ff, $ff, $ff, $ef, $db, $fb

; key number (column * 8 + row) -> code, unshifted and shifted
kb_norm
        !byte K_DEL, K_RET, K_RIGHT, K_F1+6, K_F1, K_F1+2, K_F1+4, K_DOWN   ; C0
        !byte '3', 'w', 'a', '4', 'z', 's', 'e', 0                          ; C1
        !byte '5', 'r', 'd', '6', 'c', 'f', 't', 'x'                        ; C2
        !byte '7', 'y', 'g', '8', 'b', 'h', 'u', 'v'                        ; C3
        !byte '9', 'i', 'j', '0', 'm', 'k', 'o', 'n'                        ; C4
        !byte '+', 'p', 'l', '-', '.', ':', '@', ','                        ; C5
        !byte $5c, '*', ';', K_HOME, 0, '=', '^', '/'                       ; C6 (pound = backslash)
        !byte '1', '_', 0, '2', ' ', 0, 'q', K_ESC                          ; C7 (RUN/STOP = ESC)
        !byte 0, K_TAB, 0, K_HELP, K_F1+8, K_F1+10, K_F1+12, K_ESC          ; C8
kb_shift
        !byte K_INS, K_RET, K_LEFT, K_F1+7, K_F1+1, K_F1+3, K_F1+5, K_UP    ; C0
        !byte '#', 'W', 'A', '$', 'Z', 'S', 'E', 0                          ; C1
        !byte '%', 'R', 'D', '&', 'C', 'F', 'T', 'X'                        ; C2
        !byte $27, 'Y', 'G', '(', 'B', 'H', 'U', 'V'                        ; C3
        !byte ')', 'I', 'J', '0', 'M', 'K', 'O', 'N'                        ; C4
        !byte '{', 'P', 'L', '}', '>', '[', '@', '<'                        ; C5
        !byte '|', '`', ']', K_CLR, 0, '=', '~', '?'                        ; C6
        !byte '!', '_', 0, '"', ' ', 0, 'Q', K_ESC                          ; C7
        !byte 0, K_BTAB, 0, K_HELP, K_F1+9, K_F1+11, K_F1+13, K_ESC         ; C8

; key_hold: drop the keys in the buffer and ignore the keyboard until every key is up, so a
; key that opened a window (or its repeat) does not reach the new window. Uses A.
key_hold
        sei
        lda kb_head
        sta kb_tail             ; buffer emptied
        lda #1
        sta kb_hold
        cli
        rts

; key_get: next key code from the buffer in A, C = 1; C = 0 if none. Uses A, X.
key_get
        ldx kb_tail
        cpx kb_head
        beq +
        lda kbuf,x
        pha
        inx
        txa
        and #$0f
        sta kb_tail
        pla
        sec
        rts
+       clc
        rts
