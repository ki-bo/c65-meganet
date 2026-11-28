; -----------------------------------------------------------------------------
; Text view lines: a packed ring per view, reached by DMA only.
; A ring is a table of line offsets (3 bytes each, N entries, N a power of two) and a text
; area of SZ bytes holding the lines one after the other as length byte + text, wrapping at
; its end. Line numbers count up from 0 (lo = the oldest kept, hi = the next); line L's
; offset is table entry L & (N - 1), so stepping back or jumping to any line costs one
; 3-byte read. Room runs out: the oldest lines go.
; Backends: the view's 4 KB store (N = 256, 3328 bytes of text: about 158 lines of typical
; chat, at most 255), or with a RAM expansion one of four 256 KB slots at $400000 (N = 8192,
; 237568 bytes of text: at most 8191 lines).
; -----------------------------------------------------------------------------

RG_SZ   = 20                    ; ring record: tb 0-2, tx 3-5, sz 6-8, mk 9-10, lo 11-12,
                                ; hi 13-14, wp 15-17, xk 18 (expansion slot, $FF none)
rg_tab  !fill RG_SZ * NSTORE, 0  ; one ring record per store
cr                              ; the current ring (ring_load / ring_save)
cr_tb   !byte 0, 0, 0           ; table base (23-bit DMA address)
cr_tx   !byte 0, 0, 0           ; text base
cr_sz   !byte 0, 0, 0           ; text size
cr_mk   !word 0                 ; N - 1
cr_lo   !word 0                 ; oldest kept line number
cr_hi   !word 0                 ; next line number (newest + 1)
cr_wp   !byte 0, 0, 0           ; write offset in the text
cr_xk   !byte 0, 0              ; expansion slot, $FF none (second byte unused)
cr_st   !byte $ff               ; its store

rec_mb  !byte 0                 ; RAM expansion: 1 = present (1 MB), 0 = none
xk_own  !fill 4, $ff            ; expansion slot -> store, $FF free

; ---- DMA ------------------------------------------------------------------------------------
; xdma: copy xd_n bytes (1-256) from xd_s to xd_d (23-bit addresses). Uses A.
xdma
        lda #0                  ; DMA list bank 0
        sta $d702               ; (the list is in bank 0)
        lda #>xd_list           ; list address high
        sta $d701
        lda #<xd_list           ; list address low: this starts the transfer
        sta $d700               ; (the CPU waits for the DMA)
        rts                     ; return
xd_list !byte $00               ; COPY, both sides linear
xd_n    !word 0                 ; byte count
xd_s    !byte 0, 0, 0           ; source address (23 bits)
xd_d    !byte 0, 0, 0           ; destination address (23 bits)
        !byte 0, 0, 0           ; modulo bytes (unused)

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

; ---- ring records -----------------------------------------------------------------------------
; ring_load / ring_save: store X <-> cr. Keep X. Use A, Y.
ring_load
        stx cr_st               ; remember the store
        jsr rg_idx              ; Y = offset of its record, X = 0
-       lda rg_tab,y            ; copy the record into cr
        sta cr,x
        iny
        inx
        cpx #RG_SZ
        bne -
        ldx cr_st               ; X = the store again
        rts
ring_save
        ldx cr_st
        jsr rg_idx
-       lda cr,x                ; copy cr back into the record
        sta rg_tab,y
        iny
        inx
        cpx #RG_SZ
        bne -
        ldx cr_st
        rts
rg_idx  txa                     ; Y = X * 20, X = 0
        asl
        asl
        sta cr_t                ; t = X * 4
        asl
        asl
        clc                     ; X * 16 + X * 4 = X * 20
        adc cr_t
        tay
        ldx #0                  ; X = 0 index into cr
        rts

; ring_init: an empty ring for store X (gadget gi's view): an expansion slot if one is
; free, else the store itself. Keeps X. Uses A, Y.
ring_init
        jsr ring_load           ; load the record (junk or old)
        lda #$ff                ; no expansion slot yet
        sta cr_xk
        lda rec_mb              ; an expansion present?
        beq ri_store            ; no: use the store
        ldy #0                  ; look for a free slot of four
-       lda xk_own,y
        cmp #$ff
        beq +                   ; free: take it
        iny
        cpy #4
        bne -
        bra ri_store            ; all taken: use the store
+       txa                     ; X = the store
        sta xk_own,y            ; slot owner = this store
        sty cr_xk               ; remember the slot in the record
        tya                     ; table at $400000 + k * $40000, N = 8192 (24 KB)
        asl
        asl
        ora #$40
        sta cr_tb+2             ; table high byte, bank = $40 + k * 4
        sta cr_tx+2
        lda #0
        sta cr_tb
        sta cr_tb+1
        sta cr_tx
        sta cr_sz
        lda #$60                ; text from $6000 on: $3A000 bytes
        sta cr_tx+1
        lda #$a0
        sta cr_sz+1             ; size $03A000 (237568)
        lda #$03
        sta cr_sz+2
        lda #$ff
        sta cr_mk               ; mask N - 1 = $1FFF
        lda #$1f
        sta cr_mk+1
        bra ri_empty            ; table and text set
ri_store
        txa                     ; the store: s 0-7 at $10000 + s * $1000, 8-10 at $1C000 + ..
        cmp #8                  ; store 8 or higher?
        bcc +
        adc #3                  ; (C = 1) s + 4: $1C000 for s = 8
+       asl                     ; s * $1000 as a high byte in A
        asl
        asl
        asl
        sta cr_tb+1             ; table base high byte, bank 1
        lda #1                  ; bank 1
        sta cr_tb+2
        sta cr_tx+2
        lda #0                  ; table base low byte 0
        sta cr_tb
        sta cr_mk+1             ; mask high byte 0 (N - 1 = $FF)
        sta cr_sz+2             ; size bank byte 0
        sta cr_tx               ; text 768 bytes on (the table: 256 x 3)
        sta cr_sz
        lda cr_tb+1
        clc                     ; text base = table base + 768
        adc #3
        sta cr_tx+1
        lda #$0d                ; text: $D00 bytes
        sta cr_sz+1
        lda #$ff
        sta cr_mk               ; mask N - 1 = $FF
ri_empty
        jsr cr_empty            ; line counters and write offset to 0
        jmp ring_save           ; save the record and return

cr_empty
        lda #0                  ; no lines, write offset 0
        sta cr_lo
        sta cr_lo+1
        sta cr_hi
        sta cr_hi+1
        sta cr_wp
        sta cr_wp+1
        sta cr_wp+2
        rts                     ; return

; ring_clear: store X's ring empty. Keeps X. Uses A, Y.
ring_clear
        jsr ring_load           ; load the record
        jsr cr_empty            ; empty it
        jmp ring_save           ; save and return

; ring_free: store X gives back its expansion slot. Keeps X. Uses A, Y.
ring_free
        jsr ring_load           ; load the record
        ldy cr_xk               ; Y = slot ($FF none)
        bmi +                   ; none: nothing to give back
        lda #$ff
        sta xk_own,y            ; slot free
        sta cr_xk               ; record: no slot
        jsr ring_save           ; save the ring
+       rts

; ---- lines ----------------------------------------------------------------------------------
; cr_ent: line cr_l -> xd_s or xd_d (A = 0 / 3: which) = the address of its table entry.
; Uses A, Y.
cr_ent
        tay                     ; Y = destination offset in the DMA list (0 source, 3 destination)
        lda cr_l                ; (L & mk) * 3
        and cr_mk
        sta cr_t
        lda cr_l+1
        and cr_mk+1
        sta cr_t+1
        lda cr_t                ; cr_u = index * 2
        asl
        sta cr_u
        lda cr_t+1
        rol
        sta cr_u+1
        clc                     ; plus index = * 3
        lda cr_u
        adc cr_t
        sta cr_u
        lda cr_u+1
        adc cr_t+1
        sta cr_u+1
        clc                     ; add the table base (a 3 byte address)
        lda cr_tb
        adc cr_u
        sta xd_s,y
        lda cr_tb+1
        adc cr_u+1
        sta xd_s+1,y
        lda cr_tb+2
        adc #0
        sta xd_s+2,y
        rts                     ; return

; cr_getoff: line cr_l -> cr_o = its offset in the text. Uses A, Y.
cr_getoff
        lda #0                  ; source side: the table entry
        jsr cr_ent
        lda #<cr_o              ; destination = cr_o in bank 0
        sta xd_d
        lda #>cr_o
        sta xd_d+1
        lda #0
        sta xd_d+2
        lda #3                  ; 3 bytes
        sta xd_n
        lda #0
        sta xd_n+1
        jmp xdma                ; DMA it and return

; cr_xfer: cr_n bytes (1-255) between bank 0 at cr_p and the text at offset cr_o (cr_w = 0
; read, 1 write), split at the end of the text. Uses A, Y.
cr_xfer
        sec                     ; room to the end: sz - o
        lda cr_sz
        sbc cr_o
        sta cr_u
        lda cr_sz+1
        sbc cr_o+1
        sta cr_u+1
        lda cr_sz+2
        sbc cr_o+2
        bne +                   ; 64 KB or more: all fits
        lda cr_u+1
        bne +
        lda cr_u
        cmp cr_n                ; room >= n: all fits
        bcs +
        sta cr_k                ; the first part: up to the end
        jsr cr_job              ; transfer it
        lda cr_p                ; the rest from offset 0
        clc
        adc cr_k
        sta cr_p
        bcc ++
        inc cr_p+1
++      sec                     ; second part: n - first part
        lda cr_n
        sbc cr_k
        sta cr_k
        lda #0                  ; continue from offset 0 of the text
        sta cr_o
        sta cr_o+1
        sta cr_o+2
        jmp cr_job              ; transfer the rest and return
+       lda cr_n                ; all in one piece
        sta cr_k
        ; fall through
cr_job                          ; cr_k bytes between cr_p and text offset cr_o
        lda cr_k
        sta xd_n                ; count
        lda #0
        sta xd_n+1
        ldy #0                  ; Y = the ring side in xd_s (0) or xd_d (3)
        ldx #3
        lda cr_w                ; read (0) or write (1)?
        beq +
        ldy #3                  ; write: ring is the destination
        ldx #0
+       clc                     ; address of the ring side = tx + o
        lda cr_tx
        adc cr_o
        sta xd_s,y
        lda cr_tx+1
        adc cr_o+1
        sta xd_s+1,y
        lda cr_tx+2
        adc cr_o+2
        sta xd_s+2,y
        lda cr_p                ; other side: bank-0 address cr_p, bank 0
        sta xd_s,x
        lda cr_p+1
        sta xd_s+1,x
        lda #0
        sta xd_s+2,x
        ldx cr_st               ; X = the store again
        jmp xdma                ; run the DMA and return

; rv_line: line cr_l (absolute) of the loaded ring -> LBUF (length at most 79). Uses A, X, Y.
rv_line
        jsr cr_getoff           ; cr_o = the line's text offset
        lda #<LBUF
        sta cr_p
        lda #>LBUF
        sta cr_p+1
        lda #80                 ; read 80 bytes (the length byte and up to 79)
        sta cr_n
        lda #0
        sta cr_w                ; read
        jsr cr_xfer
        lda LBUF                ; the length byte
        cmp #80                 ; cap at 79
        bcc +
        lda #79
        sta LBUF
+       rts

; ring_put: LBUF (length-prefixed) as the newest line of the loaded ring; the oldest
; lines go while there is no room. Saves the ring. Uses A, X, Y.
ring_put
        lda LBUF                ; the length
        cmp #80                 ; cap at 79
        bcc +
        lda #79
        sta LBUF
+       inc                     ; n = length + 1
        sta cr_n                ; bytes: length + text
rg_room sec                     ; lines held = hi - lo
        lda cr_hi
        sbc cr_lo
        sta cr_t
        lda cr_hi+1
        sbc cr_lo+1
        sta cr_t+1
        ora cr_t
        lbeq rg_put              ; empty: room
        lda cr_t                ; table full (held > N - 2: one entry stays spare)?
        cmp cr_mk               ; compare held with the mask (16 bit)
        lda cr_t+1
        sbc cr_mk+1
        bcs rg_drop             ; held > mk
        lda cr_lo               ; used = (wp - off(lo)) mod sz, room = sz - used
        sta cr_l
        lda cr_lo+1
        sta cr_l+1
        jsr cr_getoff           ; cr_o = offset of the oldest line
        sec                     ; used = wp - off(lo)
        lda cr_wp
        sbc cr_o
        sta cr_u
        lda cr_wp+1
        sbc cr_o+1
        sta cr_u+1
        lda cr_wp+2
        sbc cr_o+2
        sta cr_u+2
        bcs +                   ; not wrapped
        clc                     ; wrapped: + sz
        lda cr_u
        adc cr_sz
        sta cr_u
        lda cr_u+1
        adc cr_sz+1
        sta cr_u+1
        lda cr_u+2
        adc cr_sz+2
        sta cr_u+2
+       sec                     ; room = sz - used
        lda cr_sz
        sbc cr_u
        sta cr_u
        lda cr_sz+1
        sbc cr_u+1
        sta cr_u+1
        lda cr_sz+2
        sbc cr_u+2
        bne rg_put              ; 64 KB or more
        lda cr_u+1
        bne rg_put
        lda cr_n                ; room must exceed the bytes (wp may not reach off(lo))
        cmp cr_u
        bcc rg_put              ; n < room: fits; else drop the oldest
rg_drop inc cr_lo               ; drop the oldest line
        lbne rg_room            ; loop to the room check
        inc cr_lo+1             ; carry into the high byte
        lbra rg_room            ; check again
rg_put  lda cr_hi               ; table[hi] = wp
        sta cr_l
        lda cr_hi+1
        sta cr_l+1
        lda #3                  ; DMA destination offset 3
        jsr cr_ent              ; table entry address -> xd_d
        lda #<cr_wp             ; source = cr_wp (3 bytes)
        sta xd_s
        lda #>cr_wp
        sta xd_s+1
        lda #0
        sta xd_s+2
        lda #3                  ; 3 bytes
        sta xd_n
        lda #0
        sta xd_n+1
        jsr xdma                ; write the table entry
        ldx #2                  ; the bytes at wp
-       lda cr_wp,x
        sta cr_o,x
        dex
        bpl -
        lda #<LBUF
        sta cr_p
        lda #>LBUF
        sta cr_p+1
        lda #1                  ; write
        sta cr_w
        jsr cr_xfer             ; write the bytes (may split at the end)
        clc                     ; wp += n, mod sz
        lda cr_wp
        adc cr_n
        sta cr_wp
        lda cr_wp+1
        adc #0
        sta cr_wp+1
        lda cr_wp+2
        adc #0
        sta cr_wp+2
        lda cr_wp               ; wrap if wp >= sz
        cmp cr_sz
        lda cr_wp+1
        sbc cr_sz+1
        lda cr_wp+2
        sbc cr_sz+2
        bcc +                   ; not past the end: keep
        sec                     ; wp -= sz
        lda cr_wp
        sbc cr_sz
        sta cr_wp
        lda cr_wp+1
        sbc cr_sz+1
        sta cr_wp+1
        lda cr_wp+2
        sbc cr_sz+2
        sta cr_wp+2
+       inc cr_hi               ; one more line (hi + 1)
        bne +                   ; no carry
        inc cr_hi+1
+       jmp ring_save           ; save the ring and return

cr_l    !word 0                 ; a line number
cr_o    !byte 0, 0, 0           ; an offset in the text
cr_p    !word 0                 ; a bank-0 address
cr_n    !byte 0                 ; bytes
cr_k    !byte 0                 ; first part of a split transfer
cr_w    !byte 0                 ; 0 read, 1 write
cr_t    !word 0                 ; scratch
cr_u    !byte 0, 0, 0           ; scratch
