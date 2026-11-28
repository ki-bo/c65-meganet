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
rg_tab  !fill RG_SZ * NSTORE, 0
cr                              ; the current ring (ring_load / ring_save)
cr_tb   !byte 0, 0, 0           ; table base (23-bit DMA address)
cr_tx   !byte 0, 0, 0           ; text base
cr_sz   !byte 0, 0, 0           ; text size
cr_mk   !word 0                 ; N - 1
cr_lo   !word 0
cr_hi   !word 0
cr_wp   !byte 0, 0, 0           ; write offset in the text
cr_xk   !byte 0, 0
cr_st   !byte $ff               ; its store

rec_mb  !byte 0                 ; RAM expansion: 1 = present (1 MB), 0 = none
xk_own  !fill 4, $ff            ; expansion slot -> store, $FF free

; ---- DMA ------------------------------------------------------------------------------------
; xdma: copy xd_n bytes (1-256) from xd_s to xd_d (23-bit addresses). Uses A.
xdma
        lda #0
        sta $d702
        lda #>xd_list
        sta $d701
        lda #<xd_list
        sta $d700
        rts
xd_list !byte $00               ; COPY, both sides linear
xd_n    !word 0
xd_s    !byte 0, 0, 0
xd_d    !byte 0, 0, 0
        !byte 0, 0, 0

; ---- the RAM expansion ----------------------------------------------------------------------
; rec_probe: rec_mb = 1 if a RAM expansion answers. $D0A0 written 0 reads back with bit 7
; clear only with the controller there; then a pattern written by DMA to $400C00 must read
; back from there and must not show up in bank 0 at $0C00 (without the RAM, $40xxxx mirrors
; internal RAM). Uses A, X.
rec_probe
        lda #0
        sta rec_mb
        sta $d0a0
        lda $d0a0
        bmi pb_out
        ldx #3                  ; LBUF (the mirror's place) cleared, the pattern written
-       lda #0
        sta LBUF,x
        dex
        bpl -
        lda #4
        sta xd_n
        lda #0
        sta xd_n+1
        jsr pb_a
        lda #<pb_pat
        sta xd_s
        lda #>pb_pat
        sta xd_s+1
        lda #0
        sta xd_s+2
        jsr xdma
        jsr pb_a                ; read back into LBUF+4
        ldx #2
-       lda xd_d,x
        sta xd_s,x
        dex
        bpl -
        lda #<(LBUF+4)
        sta xd_d
        lda #>(LBUF+4)
        sta xd_d+1
        lda #0
        sta xd_d+2
        jsr xdma
        ldx #3
-       lda LBUF,x              ; the mirror untouched
        bne pb_out
        lda LBUF+4,x            ; the pattern back
        cmp pb_pat,x
        bne pb_out
        dex
        bpl -
        inc rec_mb
pb_out  rts
pb_a    lda #<LBUF              ; xd_d = $400C00
        sta xd_d
        lda #>LBUF
        sta xd_d+1
        lda #$40
        sta xd_d+2
        rts
pb_pat  !byte $5a, $c6, $a5, $3c

; ---- ring records -----------------------------------------------------------------------------
; ring_load / ring_save: store X <-> cr. Keep X. Use A, Y.
ring_load
        stx cr_st
        jsr rg_idx
-       lda rg_tab,y
        sta cr,x
        iny
        inx
        cpx #RG_SZ
        bne -
        ldx cr_st
        rts
ring_save
        ldx cr_st
        jsr rg_idx
-       lda cr,x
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
        sta cr_t
        asl
        asl
        clc
        adc cr_t
        tay
        ldx #0
        rts

; ring_init: an empty ring for store X (gadget gi's view): an expansion slot if one is
; free, else the store itself. Keeps X. Uses A, Y.
ring_init
        jsr ring_load
        lda #$ff
        sta cr_xk
        lda rec_mb
        beq ri_store
        ldy #0
-       lda xk_own,y
        cmp #$ff
        beq +
        iny
        cpy #4
        bne -
        bra ri_store
+       txa
        sta xk_own,y
        sty cr_xk
        tya                     ; table at $400000 + k * $40000, N = 8192 (24 KB)
        asl
        asl
        ora #$40
        sta cr_tb+2
        sta cr_tx+2
        lda #0
        sta cr_tb
        sta cr_tb+1
        sta cr_tx
        sta cr_sz
        lda #$60                ; text from $6000 on: $3A000 bytes
        sta cr_tx+1
        lda #$a0
        sta cr_sz+1
        lda #$03
        sta cr_sz+2
        lda #$ff
        sta cr_mk
        lda #$1f
        sta cr_mk+1
        bra ri_empty
ri_store
        txa                     ; the store: s 0-7 at $10000 + s * $1000, 8-10 at $1C000 + ..
        cmp #8
        bcc +
        adc #3                  ; (C = 1) s + 4: $1C000 for s = 8
+       asl
        asl
        asl
        asl
        sta cr_tb+1
        lda #1
        sta cr_tb+2
        sta cr_tx+2
        lda #0
        sta cr_tb
        sta cr_mk+1
        sta cr_sz+2
        sta cr_tx               ; text 768 bytes on (the table: 256 x 3)
        sta cr_sz
        lda cr_tb+1
        clc
        adc #3
        sta cr_tx+1
        lda #$0d                ; text: $D00 bytes
        sta cr_sz+1
        lda #$ff
        sta cr_mk
ri_empty
        jsr cr_empty
        jmp ring_save

cr_empty
        lda #0
        sta cr_lo
        sta cr_lo+1
        sta cr_hi
        sta cr_hi+1
        sta cr_wp
        sta cr_wp+1
        sta cr_wp+2
        rts

; ring_clear: store X's ring empty. Keeps X. Uses A, Y.
ring_clear
        jsr ring_load
        jsr cr_empty
        jmp ring_save

; ring_free: store X gives back its expansion slot. Keeps X. Uses A, Y.
ring_free
        jsr ring_load
        ldy cr_xk
        bmi +
        lda #$ff
        sta xk_own,y
        sta cr_xk
        jsr ring_save
+       rts

; ---- lines ----------------------------------------------------------------------------------
; cr_ent: line cr_l -> xd_s or xd_d (A = 0 / 3: which) = the address of its table entry.
; Uses A, Y.
cr_ent
        tay
        lda cr_l                ; (L & mk) * 3
        and cr_mk
        sta cr_t
        lda cr_l+1
        and cr_mk+1
        sta cr_t+1
        lda cr_t
        asl
        sta cr_u
        lda cr_t+1
        rol
        sta cr_u+1
        clc
        lda cr_u
        adc cr_t
        sta cr_u
        lda cr_u+1
        adc cr_t+1
        sta cr_u+1
        clc
        lda cr_tb
        adc cr_u
        sta xd_s,y
        lda cr_tb+1
        adc cr_u+1
        sta xd_s+1,y
        lda cr_tb+2
        adc #0
        sta xd_s+2,y
        rts

; cr_getoff: line cr_l -> cr_o = its offset in the text. Uses A, Y.
cr_getoff
        lda #0
        jsr cr_ent
        lda #<cr_o
        sta xd_d
        lda #>cr_o
        sta xd_d+1
        lda #0
        sta xd_d+2
        lda #3
        sta xd_n
        lda #0
        sta xd_n+1
        jmp xdma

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
        cmp cr_n
        bcs +
        sta cr_k                ; the first part: up to the end
        jsr cr_job
        lda cr_p                ; the rest from offset 0
        clc
        adc cr_k
        sta cr_p
        bcc ++
        inc cr_p+1
++      sec
        lda cr_n
        sbc cr_k
        sta cr_k
        lda #0
        sta cr_o
        sta cr_o+1
        sta cr_o+2
        jmp cr_job
+       lda cr_n
        sta cr_k
        ; fall through
cr_job                          ; cr_k bytes between cr_p and text offset cr_o
        lda cr_k
        sta xd_n
        lda #0
        sta xd_n+1
        ldy #0                  ; Y = the ring side in xd_s (0) or xd_d (3)
        ldx #3
        lda cr_w
        beq +
        ldy #3
        ldx #0
+       clc
        lda cr_tx
        adc cr_o
        sta xd_s,y
        lda cr_tx+1
        adc cr_o+1
        sta xd_s+1,y
        lda cr_tx+2
        adc cr_o+2
        sta xd_s+2,y
        lda cr_p
        sta xd_s,x
        lda cr_p+1
        sta xd_s+1,x
        lda #0
        sta xd_s+2,x
        ldx cr_st
        jmp xdma

; rv_line: line cr_l (absolute) of the loaded ring -> LBUF (length at most 79). Uses A, X, Y.
rv_line
        jsr cr_getoff
        lda #<LBUF
        sta cr_p
        lda #>LBUF
        sta cr_p+1
        lda #80
        sta cr_n
        lda #0
        sta cr_w
        jsr cr_xfer
        lda LBUF
        cmp #80
        bcc +
        lda #79
        sta LBUF
+       rts

; ring_put: LBUF (length-prefixed) as the newest line of the loaded ring; the oldest
; lines go while there is no room. Saves the ring. Uses A, X, Y.
ring_put
        lda LBUF
        cmp #80
        bcc +
        lda #79
        sta LBUF
+       inc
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
        cmp cr_mk
        lda cr_t+1
        sbc cr_mk+1
        bcs rg_drop             ; held > mk
        lda cr_lo               ; used = (wp - off(lo)) mod sz, room = sz - used
        sta cr_l
        lda cr_lo+1
        sta cr_l+1
        jsr cr_getoff
        sec
        lda cr_wp
        sbc cr_o
        sta cr_u
        lda cr_wp+1
        sbc cr_o+1
        sta cr_u+1
        lda cr_wp+2
        sbc cr_o+2
        sta cr_u+2
        bcs +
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
        bcc rg_put
rg_drop inc cr_lo
        lbne rg_room
        inc cr_lo+1
        lbra rg_room
rg_put  lda cr_hi               ; table[hi] = wp
        sta cr_l
        lda cr_hi+1
        sta cr_l+1
        lda #3
        jsr cr_ent
        lda #<cr_wp
        sta xd_s
        lda #>cr_wp
        sta xd_s+1
        lda #0
        sta xd_s+2
        lda #3
        sta xd_n
        lda #0
        sta xd_n+1
        jsr xdma
        ldx #2                  ; the bytes at wp
-       lda cr_wp,x
        sta cr_o,x
        dex
        bpl -
        lda #<LBUF
        sta cr_p
        lda #>LBUF
        sta cr_p+1
        lda #1
        sta cr_w
        jsr cr_xfer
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
        lda cr_wp
        cmp cr_sz
        lda cr_wp+1
        sbc cr_sz+1
        lda cr_wp+2
        sbc cr_sz+2
        bcc +
        sec
        lda cr_wp
        sbc cr_sz
        sta cr_wp
        lda cr_wp+1
        sbc cr_sz+1
        sta cr_wp+1
        lda cr_wp+2
        sbc cr_sz+2
        sta cr_wp+2
+       inc cr_hi
        bne +
        inc cr_hi+1
+       jmp ring_save

cr_l    !word 0                 ; a line number
cr_o    !byte 0, 0, 0           ; an offset in the text
cr_p    !word 0                 ; a bank-0 address
cr_n    !byte 0                 ; bytes
cr_k    !byte 0
cr_w    !byte 0                 ; 0 read, 1 write
cr_t    !word 0
cr_u    !byte 0, 0, 0
