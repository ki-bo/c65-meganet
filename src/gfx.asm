; -----------------------------------------------------------------------------
; Bitplane graphics: plane selection, clipping, rectangle fills, text.
; All routines expect B = $00 and leave Z = 0. Everything drawn is clipped to the
; clip rectangle (clip_x0..clip_x1-1, clip_y0..clip_y1-1); call clip_set after
; changing it.
; -----------------------------------------------------------------------------

; ---- plane selection ---------------------------------------------------------
; set_plane: A = plane (0 or 1). Plane 0 is bank 0 $08000 unmapped; plane 1 maps the
; upper blocks 4-5 ($8000-$BFFF) to $18000 (offset $10000). Lower blocks stay unmapped.
; Keeps X and Y; A changed; Z = 0 afterwards.
set_plane
        phx                     ; keep the caller's X and Y
        phy
        cmp #0                  ; plane 0?
        bne +                   ; no: plane 1
        lda #0                  ; plane 0: no offsets, Z = 0 (no mapping)
        tax
        tay
        taz
        map                     ; set the mapping (none)
        eom
        bra ++
+       lda #0                  ; plane 1: offset bits 7-0 = 0
        tax
        tay                     ; upper offset bits 15-8 = 0
        ldz #$31                ; map blocks 4 and 5, upper offset bits 19-16 = 1
        map
        eom
        ldz #0
++      ply                     ; restore the caller's Y
        plx
        rts

; masks: lmask[s] = pixels s..7 of a byte, rmask[e] = pixels 0..e
lmask   !byte $ff, $7f, $3f, $1f, $0f, $07, $03, $01    ; mask of the pixels from s to the right edge
rmask   !byte $80, $c0, $e0, $f0, $f8, $fc, $fe, $ff    ; mask of the pixels from the left edge to e

; ---- clipping -----------------------------------------------------------------
; clip_full: clip to the whole screen.
clip_full
        lda #0                  ; x0 = 0, y0 = 0
        sta clip_x0
        sta clip_x0+1
        sta clip_y0
        lda #<SCR_W             ; x1 = SCR_W
        sta clip_x1
        lda #>SCR_W
        sta clip_x1+1
        lda #SCR_H              ; y1 = SCR_H
        sta clip_y1
        ; fall through
; clip_set: nothing to derive (text and fills work from clip_x0 / clip_x1 directly); callers keep calling it.
clip_set
        rts

; clip_push / clip_pop: save and restore the clip rectangle (depth 6). Uses A, X.
clip_push
        ldx clip_sp             ; X = stack offset
        lda clip_x0             ; save x0, x1, y0, y1 (6 bytes)
        sta clip_stk,x
        lda clip_x0+1
        sta clip_stk+1,x
        lda clip_x1
        sta clip_stk+2,x
        lda clip_x1+1
        sta clip_stk+3,x
        lda clip_y0
        sta clip_stk+4,x
        lda clip_y1
        sta clip_stk+5,x
        txa                     ; advance the stack pointer by 6
        clc
        adc #6
        sta clip_sp
        rts
; clip_pop: restore the clip rectangle saved by clip_push. Uses A, X.
clip_pop
        sec                     ; back one level
        lda clip_sp
        sbc #6
        sta clip_sp
        tax                     ; X = offset of the saved level
        lda clip_stk,x          ; restore x0, x1, y0, y1
        sta clip_x0
        lda clip_stk+1,x
        sta clip_x0+1
        lda clip_stk+2,x
        sta clip_x1
        lda clip_stk+3,x
        sta clip_x1+1
        lda clip_stk+4,x
        sta clip_y0
        lda clip_stk+5,x
        sta clip_y1
        jmp clip_set            ; recompute the byte columns and masks
clip_sp  !byte 0                ; stack pointer (offset into clip_stk)

; clip_to_r: intersect the clip rectangle with R (rx, ry, rw, rh). C = 1 if empty.
; Uses A, X.
clip_to_r
        jsr r_to_g              ; G = R as x0, x1, y0, y1
        jsr g_clip              ; clip G to the clip rectangle
        bcs +                   ; empty: leave with C = 1
        lda gx0                 ; the clip rectangle becomes G
        sta clip_x0
        lda gx0+1
        sta clip_x0+1
        lda gx1
        sta clip_x1
        lda gx1+1
        sta clip_x1+1
        lda gy0
        sta clip_y0
        lda gy1
        sta clip_y1
        jsr clip_set            ; byte columns and masks of the new clip
        clc                     ; C = 0: not empty
+       rts

; ---- rectangles ----------------------------------------------------------------
; r_to_g: G = R as x0, x1 = x0 + w, y0, y1 = y0 + h (y1 at most 255). Uses A.
r_to_g
        lda rx                  ; x0 = rx, x1 = rx + rw
        sta gx0
        clc
        adc rw
        sta gx1
        lda rx+1
        sta gx0+1
        adc rw+1
        sta gx1+1
        lda ry                  ; y0 = ry, y1 = ry + rh
        sta gy0
        clc
        adc rh
        bcc +
        lda #$ff                ; overflow: y1 = 255
+       sta gy1
        rts

; g_clip: intersect G with the clip rectangle. C = 1 if the result is empty. Uses A.
g_clip
        lda gx0                 ; x0 = max(x0, clip_x0)
        cmp clip_x0
        lda gx0+1
        sbc clip_x0+1
        bcs +
        lda clip_x0
        sta gx0
        lda clip_x0+1
        sta gx0+1
+       lda gx1                 ; x1 = min(x1, clip_x1)
        cmp clip_x1
        lda gx1+1
        sbc clip_x1+1
        bcc +
        lda clip_x1
        sta gx1
        lda clip_x1+1
        sta gx1+1
+       lda gx0                 ; empty if x0 >= x1
        cmp gx1
        lda gx0+1
        sbc gx1+1
        bcs ++
        lda gy0                 ; y0 = max(y0, clip_y0)
        cmp clip_y0
        bcs +
        lda clip_y0
        sta gy0
+       lda gy1                 ; y1 = min(y1, clip_y1)
        cmp clip_y1
        bcc +
        lda clip_y1
        sta gy1
+       lda gy0                 ; C = 1 if y0 >= y1
        cmp gy1                 ; C = 1 if y0 >= y1
++      rts

; r_fill: fill R with colour A. Uses A, X, Y.
r_fill
        sta colour              ; colour = A
        jsr r_to_g              ; G = R
        ; fall through
; fill_g: fill G (clipped) with colour. Uses A, X, Y.
fill_g
        jsr g_clip              ; clip G
        bcc +                   ; C = 1: nothing to draw
        rts                     ; empty
+       lda gx0+1               ; first and last byte column, their masks
        sta t7
        lda gx0
        and #7
        tax
        lda lmask,x
        sta m0                  ; m0 = mask of the first column
        lda gx0
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta bc                  ; bc = first byte column
        sec                     ; t7:t6 = x1 - 1
        lda gx1
        sbc #1
        sta t6
        lda gx1+1
        sbc #0
        sta t7
        lda t6
        and #7
        tax
        lda rmask,x
        sta m1                  ; m1 = mask of the last column
        lda t6
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta bc1                 ; bc1 = last byte column
        sec                     ; rows = y1 - y0
        lda gy1
        sbc gy0
        sta rows
        lda bc                  ; one byte column: the edge path with both masks
        cmp bc1
        bne +
        lda m0
        and m1
        jmp edge_col            ; one column: both masks, edge path
+       lda m0                  ; the left edge
        cmp #$ff
        beq +
        jsr edge_col            ; (A = m0)
        inc bc                  ; (the middle starts one on)
+       lda m1                  ; the right edge
        cmp #$ff
        beq +
        lda bc1                 ; the right edge: column bc1, mask m1
        pha
        lda m1
        sta t4
        pla
        jsr edge_col_m
        dec bc1                 ; the middle ends one column earlier
+       lda bc1                 ; the full bytes between: DMA
        cmp bc
        lbcs dma_fill
        rts                     ; no full bytes

; edge_col: byte column bc (A = mask) of rows gy0.. (rows), colour; edge_col_m: column A,
; mask t4. Both planes through the DAT port. Uses A, X, Y, t4-t7.
; (edge_col is entered with A = mask, column bc; edge_col_m with A = column, mask in t4.)
edge_col
        sta t4                  ; t4 = mask
        lda bc                  ; A = byte column
edge_col_m
        sta $d03c               ; BPX (BPY8 = 0)
        lda t4                  ; t5 = the bits kept
        eor #$ff
        sta t5                  ; t5 = bits kept
        lda colour              ; t6 / t7 = the bits set in plane 0 / 1
        and #1
        beq +
        lda t4
+       sta t6
        lda colour
        and #2
        beq +
        lda t4
+       sta t7
        ldy gy0                 ; Y = first row
        ldx rows                ; X = row count
        lda fplanes             ; plane 0 only: the shorter loop
        cmp #1
        beq ec_p0
-       sty $d03d               ; BPY
        lda $d040               ; plane 0 byte of this row
        and t5                  ; keep the bits outside the mask
        ora t6                  ; add the colour bits
        sta $d040               ; write it back
        lda $d041               ; plane 1 byte, same
        and t5
        ora t7
        sta $d041
        iny                     ; next row
        dex                     ; rows left
        bne -
        rts                     ; done
ec_p0   sty $d03d               ; plane 0 loop
        lda $d040
        and t5
        ora t6
        sta $d040
        iny
        dex
        bne ec_p0
        rts                     ; done

; fplanes: the planes fills and text write (bit 0 plane 0, bit 1 plane 1). 3 normally; 1
; where plane 1 is known to be 0 and stays 0 (black or white on white).
fplanes !byte 3                 ; 3 = both planes, 1 = plane 0 only

; dma_fill: columns bc..bc1 (full bytes), rows gy0.. (rows), colour: one XY-mode FILL job
; per plane and per block of rows (at most 256 bytes a job, so the UART is served in
; between). Uses A, X, Y, t0-t7.
dma_fill
        sec                     ; columns = bc1 - bc + 1
        lda bc1
        sbc bc
        clc
        adc #1
        sta dl_cnt              ; columns
        lda #129                ; XY modulo: 128 - columns + 1
        sec
        sbc dl_cnt
        sta dl_mod
        lda #<256               ; rows a job = 256 / columns (a job well under one
        sta t0                  ; UART byte time, 520 us at 19200 baud)
        lda #>256
        sta t1
        ldx dl_cnt              ; X = columns
        jsr div16_8             ; A = 256 / columns
        sta t3                  ; t3 = rows a job
        lda gy0
        sta t4                  ; t4 = the next row
        lda rows
        sta t5                  ; t5 = rows left
df_blk  lda t5                  ; rows of this job = min(rows left, t3)
        cmp t3
        bcc +
        lda t3
+       sta dl_cnt+1            ; rows of this job
        lda t4                  ; destination XY pointer: Y << 7 | X
        lsr                     ; (line >> 1 is the XY high byte)
        sta dl_dst+1            ; XY pointer high
        lda #0                  ; (bit 0 of the line becomes bit 7 of the low byte)
        ror
        ora bc
        sta dl_dst              ; XY pointer low
        lda #0                  ; plane 0
        sta dl_dst+2            ; bank 0 = plane 0
        lda colour              ; fill byte $ff if the colour has bit 0
        and #1
        beq +
        lda #$ff
+       sta dl_src              ; fill byte
        jsr dma_go              ; run the job
        lda fplanes             ; plane 1, unless left out
        and #2
        beq ++                  ; plane 1 left out
        lda #1                  ; bank 1 = plane 1
        sta dl_dst+2            ; destination plane 1
        lda colour              ; fill byte $ff if the colour has bit 1
        and #2
        beq +
        lda #$ff
+       sta dl_src              ; fill byte
        jsr dma_go              ; run the job
++
        lda t4                  ; next block of rows
        clc
        adc dl_cnt+1
        sta t4
        lda t5
        sec
        sbc dl_cnt+1
        sta t5
        bne df_blk              ; rows left: next job
        rts

; dma_go: run the chained DMA jobs dma_pre and dma_list and wait for them. Uses A, X.
; An XY FILL takes the barrel shift of the job before it, not its own (real C65), and the text
; COPYs are shifted. So a 1-byte FILL with shift 0 into the first cell runs first; the real
; FILL then follows a job with shift 0 and writes its fill byte (and overwrites that cell).
dma_go
        ldx #2                  ; the first job's destination: the real job's
-       lda dl_dst,x
        sta dp_dst,x
        dex
        bpl -
        lda #0                  ; DMA list in bank 0
        sta $d702
        lda #>dma_pre           ; list address high
        sta $d701
        lda #<dma_pre           ; list address low: starts the jobs
        sta $d700               ; the CPU waits until both are done
        rts                     ; done

dma_pre                         ; job 1: FILL of one byte, shift 0, chained to job 2
        !byte $43               ; FILL, CHAIN (CMD_LO bit 6)
        !word $0101             ; 1 column, 1 row
        !byte 0, 0, 0           ; fill byte (any: job 2 overwrites it)
dp_dst  !byte 0, 0, 0           ; XY pointer, bank: as job 2's
        !byte $0c               ; destination XY
        !byte 128               ; XY modulo for 1 column
        !byte $48               ; location 4 ($8000), H640, shift 0
dma_list                        ; job 2 of dma_fill: the FILL
        !byte $03               ; FILL
dl_cnt  !word 0                 ; columns, rows
dl_src  !byte 0, 0, 0           ; fill byte
dl_dst  !byte 0, 0, 0           ; XY pointer, bank (plane)
        !byte $0c               ; destination XY
dl_mod  !byte 0                 ; XY modulo
        !byte $48               ; location 4 ($8000), H640

; blit_v: move a block of plane 0 vertically: the byte columns of pixels bl_x0 .. bl_x1 - 1,
; destination lines bl_y .. bl_y + bl_h - 1, each taken from line + bl_s (signed; > 0: the
; picture moves up). Plane 0 only (callers use it where plane 1 is 0, or redraw what plane 1
; holds). The full bytes go by DMAgic COPY in XY mode, at most 128 bytes a job (a COPY takes
; two bus cycles a byte, so a job stays well under one UART byte time). Moving up copies the
; lines top down; moving down copies pieces of at most |s| lines from the bottom piece up,
; each top down, so a piece never reads a line already written (no job counts down). The
; partial edge bytes go through the DAT port under their masks, so the pixels beside the
; block stay. Uses A, X, Y, t0-t7.
blit_v
        lda bl_h                ; no lines: nothing to do
        bne +                   ; continue
        rts                     ; nothing to move
+       lda bl_x0+1             ; first and last byte column, their masks
        sta t7                  ; t7:A = x0
        lda bl_x0
        and #7
        tax
        lda lmask,x
        sta m0                  ; m0 = mask of the first column
        lda bl_x0
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta bc                  ; bc = first byte column
        sec                     ; t7:t6 = x1 - 1
        lda bl_x1
        sbc #1
        sta t6
        lda bl_x1+1
        sbc #0
        sta t7
        lda t6
        and #7
        tax
        lda rmask,x
        sta m1                  ; m1 = mask of the last column
        lda t6
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta bc1                 ; bc1 = last byte column
        lda bc                  ; one column: masked through DAT
        cmp bc1
        bne +
        lda m0
        and m1
        sta t4
        lda bc
        jmp bl_edge             ; one column, masked through DAT
+       lda m0                  ; the left edge
        cmp #$ff
        beq +
        sta t4
        lda bc
        jsr bl_edge             ; left edge column
        inc bc                  ; the middle starts one column on
+       lda m1                  ; the right edge
        cmp #$ff
        beq +
        sta t4
        lda bc1
        jsr bl_edge             ; right edge column
        dec bc1                 ; the middle ends one column earlier
+       lda bc1                 ; the full bytes between
        cmp bc
        bcs +
        rts                     ; no full bytes between
+       sec                     ; columns = bc1 - bc + 1
        sbc bc
        inc
        sta bv_cnt              ; columns
        lda #129                ; XY modulo: 128 - columns + 1
        sec                     ; XY modulo = 128 - columns + 1
        sbc bv_cnt
        sta bv_mod              ; XY modulo
        lda #<128               ; rows a job = 128 / columns
        sta t0                  ; t1:t0 = 128
        lda #>128
        sta t1
        ldx bv_cnt              ; X = columns
        jsr div16_8             ; A = 128 / columns
        sta t3                  ; t3 = lines a job
        lda bl_h                ; t5 = lines left
        sta t5                  ; t5 = lines left
        bit bl_s                ; sign of the shift
        bmi bv_down             ; negative: moving down
        lda #$00                ; up: COPY counting up, from the top
        sta bv_list             ; COPY command, counting up
        lda bl_y                ; t4 = the next destination line
        sta t4                  ; t4 = the next destination line
bv_up   lda t5
        cmp t3
        bcc +                   ; lines this job = min(lines left, t3)
        lda t3
+       sta bv_cnt+1            ; COPY count: lines
        lda t4                  ; destination XY: the block's first line, first column
        ldx bc                  ; X = first column
        jsr bv_xy               ; destination XY pointer
        sta bv_dst+1            ; store high
        stx bv_dst              ; store low
        lda t4                  ; source XY: s lines further
        clc
        adc bl_s                ; add the shift
        ldx bc
        jsr bv_xy               ; source XY pointer
        sta bv_src+1            ; store high
        stx bv_src              ; store low
        jsr bv_go               ; run the copy
        lda t4                  ; advance the destination line
        clc
        adc bv_cnt+1
        sta t4
        lda t5                  ; lines left
        sec
        sbc bv_cnt+1
        sta t5
        bne bv_up               ; more lines: next job
        rts                     ; done
bv_down lda #$00                ; down: COPY counting up, in pieces from the bottom: a piece
        sta bv_list             ; of at most |s| lines reads only lines above it, which no
        lda bl_s                ; earlier piece has written (no counting down in XY mode)
        neg                     ; A = |s|
        cmp t3
        bcs +                   ; piece size = min(t3, |s|)
        sta t3                  ; t3 = lines a job: at most |s|
+       lda bl_y                ; t4 = one past the last destination line
        clc
        adc bl_h
        sta t4                  ; t4 = one past the last destination line left
-       lda t5                  ; piece = min(lines left, t3)
        cmp t3
        bcc +
        lda t3
+       sta bv_cnt+1            ; COPY count: lines
        lda t4                  ; the piece: its first line
        sec
        sbc bv_cnt+1
        sta t4                  ; t4 = first line of the piece
        ldx bc                  ; destination XY: the piece's first line, first column
        jsr bv_xy               ; destination XY pointer
        sta bv_dst+1
        stx bv_dst
        lda t4                  ; source XY: s lines further (s < 0: above)
        clc
        adc bl_s
        ldx bc
        jsr bv_xy
        sta bv_src+1
        stx bv_src
        jsr bv_go               ; run the copy
        lda t5                  ; lines left
        sec
        sbc bv_cnt+1
        sta t5
        bne -                   ; more pieces from below
        rts                     ; done

; bv_xy: line A, byte column X -> the XY pointer: A = high (line >> 1), X = low
; ((line & 1) << 7 | column). Uses t6.
bv_xy
        stx t6                  ; t6 = column
        lsr                     ; A = line >> 1, carry = line bit 0
        tax                     ; X = high byte
        lda #0                  ; (carry becomes bit 7)
        ror                     ; A = (line & 1) << 7
        ora t6                  ; ... or column
        sta t6                  ; t6 = low byte
        txa                     ; A = high byte
        ldx t6                  ; X = low byte
        rts                     ; done

; bv_go: run the DMA job at bv_list and wait for it. Uses A.
bv_go
        lda #0                  ; DMA list in bank 0
        sta $d702
        lda #>bv_list           ; list address high
        sta $d701
        lda #<bv_list           ; list address low: starts the job
        sta $d700               ; the CPU waits until the job is done
        rts                     ; done

bv_list !byte $00               ; COPY, counting up
bv_cnt  !word 0                 ; columns, rows
bv_src  !byte 0, 0, 0           ; XY pointer, bank 0 (plane 0)
bv_dst  !byte 0, 0, 0           ; destination XY pointer, bank 0
        !byte $0f               ; source and destination XY
bv_mod  !byte 0                 ; XY modulo
bv_misc !byte $48               ; XY_MISC: location 4 ($8000), H640, shift 0 (draw_text sets it)

; bl_edge: byte column A of the block under mask t4, plane 0 through the DAT port, line by
; line in the safe order. Keeps t4. Uses A, X, Y, t5.
bl_edge
        sta $d03c               ; BPX (BPY8 = 0)
        lda t4                  ; t5 = bits kept (inverted mask)
        eor #$ff                ; invert the mask
        sta t5                  ; t5 = bits kept
        ldx bl_h                ; X = lines
        bit bl_s                ; sign of the shift
        bmi be_down             ; negative: bottom up
        ldy bl_y                ; up: top down
-       jsr be_line             ; move one line
        iny                     ; next line
        dex                     ; lines left
        bne -                   ; loop
        rts                     ; done
be_down lda bl_y                ; down: bottom up
        clc                     ; Y = bl_y + bl_h
        adc bl_h
        tay                     ; Y = one past the last line
-       dey                     ; previous line
        jsr be_line             ; move one line
        dex                     ; lines left
        bne -                   ; loop
        rts                     ; done
be_line tya                     ; line Y from line Y + s, under the mask
        clc                     ; A = Y + s
        adc bl_s                ; source line
        sta $d03d               ; select the source line
        lda $d040               ; source byte
        and t4                  ; keep the masked bits
        sta be_t                ; hold them
        sty $d03d               ; select the destination line
        lda $d040               ; destination byte
        and t5                  ; keep the bits outside the mask
        ora be_t                ; add the moved bits
        sta $d040               ; write it back
        rts                     ; done
be_t    !byte 0                 ; scratch: the masked source bits

bl_x0   !word 0                 ; blit_v parameters
bl_x1   !word 0
bl_y    !byte 0                 ; first destination line
bl_h    !byte 0                 ; height in lines
bl_s    !byte 0                 ; shift in lines (signed)

; r_frame: 1-pixel bevel on R's border: top and left in A, bottom and right in X.
; R unchanged. Uses A, X, Y, t-registers.
r_frame
        stx rf_br               ; bottom/right colour
        sta rf_tl               ; top/left colour
        jsr r_save              ; push R
        lda #1                  ; top
        sta rh
        lda rf_tl
        jsr r_fill              ; fill it
        jsr r_restore_keep      ; R back (stack kept)
        lda #1                  ; left
        sta rw
        lda #0
        sta rw+1
        lda rf_tl
        jsr r_fill              ; fill it
        jsr r_restore_keep      ; R back (stack kept)
        clc                     ; bottom
        lda ry
        adc rh
        sec
        sbc #1
        sta ry
        lda #1
        sta rh
        lda rf_br
        jsr r_fill              ; fill it
        jsr r_restore_keep      ; R back (stack kept)
        clc                     ; right
        lda rx
        adc rw
        sta rx
        lda rx+1
        adc rw+1
        sta rx+1
        lda rx
        bne +
        dec rx+1
+       dec rx
        lda #1
        sta rw
        lda #0
        sta rw+1
        lda rf_br
        jsr r_fill              ; fill it
        jmp r_restore           ; R back, stack popped
rf_tl   !byte 0                 ; top and left colour
rf_br   !byte 0                 ; bottom and right colour

; r_inset: shrink R by one pixel on each side. Uses A.
r_inset
        inw rx                  ; rx += 1
        inc ry                  ; ry += 1
        sec                     ; rw -= 2
        lda rw
        sbc #2
        sta rw
        lda rw+1
        sbc #0
        sta rw+1
        dec rh                  ; rh -= 2 (twice)
        dec rh
        rts                     ; done

; r_save / r_restore: a stack of R (depth 8). r_restore_keep restores without popping.
; (r_save pushes R: rx, ry, rw, rh; depth 8. Uses A, X.)
r_save
        ldx r_sp                ; X = stack offset
        lda rx
        sta r_stk,x
        lda rx+1
        sta r_stk+1,x
        lda ry
        sta r_stk+2,x
        lda rw
        sta r_stk+3,x
        lda rw+1
        sta r_stk+4,x
        lda rh
        sta r_stk+5,x
        txa                     ; advance the stack pointer by 6
        clc
        adc #6
        sta r_sp
        rts
; (r_restore: pop R. r_restore_keep: R = top of the stack without popping. Uses A, X.)
r_restore
        jsr r_restore_keep
        sec
        lda r_sp
        sbc #6
        sta r_sp
        rts
r_restore_keep
        lda r_sp                ; offset of the top entry = r_sp - 6
        sec
        sbc #6
        tax
        lda r_stk,x
        sta rx
        lda r_stk+1,x
        sta rx+1
        lda r_stk+2,x
        sta ry
        lda r_stk+3,x
        sta rw
        lda r_stk+4,x
        sta rw+1
        lda r_stk+5,x
        sta rh
        rts
r_sp    !byte 0                 ; stack offset

; ---- text --------------------------------------------------------------------------
; ---- text: a line buffer, one DMA job per block of rows ------------------------------------------
; A piece of text (at most DT_MAXN characters) is first built unshifted in a line buffer in the
; bitplane layout, a character's 8 rows being 8 consecutive bytes: BUF, the 384 bytes right above
; plane 0's picture (the VIC never shows them). It holds the final plane values, foreground and
; background already mixed. Its full screen bytes then go to the plane by DMAgic COPY in XY mode,
; both sides XY (the buffer is at XY line 200, column 0), the barrel shifter set to tx & 7. The shifter
; puts zeros into the first byte of a row, so the first full byte gets its missing top bits from the
; CPU, and the partial bytes at both ends (text start and end, the clip's edges) are merged by the CPU
; under their masks through the DAT port. The text's background is part of the line, so the old
; row turns into the new one with no empty moment.
BUF     = PLANE + 16000         ; the line buffer, character k at BUF + k * 8
DT_MAXN = 47                    ; characters in a piece (BUF holds 48 cells)
dtn     !byte 0                 ; characters in this piece
dtlob   !byte 0                 ; first byte column the visible text touches
dtf0    !byte 0                 ; first full byte column
dtcn    !byte 0                 ; full byte columns (the DMA's width)
dtm     !byte 0                 ; the mask dt_edge merges under

; ---- the server's text marks ----------------------------------------------------------------
; Server text (labels, list rows, text view lines) may carry marks that take no room: 3 / 4 a
; link on / off (underlined), 5 / 6 bold on / off, 7 or 16 / 8 a button on / off (inverted). Codes
; 1 and 2 are the status dots, ordinary glyphs. mk_conv takes the marks out into MK_C and keeps
; each cell's style in mk_a (bit 0 bold, bit 1 link, bit 2 button); tflags bit 2 says so.
MK_C    = $ff80                 ; the text without its marks (MK_MAX cells, up to $FFCF)
MK_MAX  = 80
mk_a    !fill MK_MAX, 0         ; the style of each cell of MK_C
mk_st   !byte 0                 ; the style while converting
; what each mark (3-8; 16 counts as 7) does to the style: bit 7 clear = set these bits, set =
; clear them
mk_tab  !byte $02, $82, $01, $81, $04, $84

; mk_is: A = a character -> C = 1 and A = its mk_tab entry (N = its bit 7) if it is a mark, else
; C = 0 and A kept. Keeps X, Y. Uses t0.
mk_is
        sta t0
        cmp #$10                ; the second button mark acts as the first
        bne +
        lda #7
+       sec                     ; marks are 3-8
        sbc #3
        cmp #6
        bcs +
        phx                     ; a mark: its entry
        tax
        lda mk_tab,x
        plx
        ora #0                  ; (N from the entry again: PLX set it from X)
        sec
        rts
+       lda t0                  ; no mark: the character again
        clc
        rts

; mk_conv: the tlen characters at sptr for draw_text. With marks among them: the text without
; them goes to MK_C (at most MK_MAX cells), each cell's style to mk_a, sptr / tlen point there and
; tflags bit 2 is set. Without marks tflags bit 2 is cleared, unless sptr is MK_C already (then
; it was converted before). Uses A, X, Y, t0.
mk_conv
        lda sptr                ; already converted: keep it
        cmp #<MK_C
        bne +
        lda sptr+1
        cmp #>MK_C
        beq tm_out
+       rmb2 tflags             ; no styles unless marks turn up
        ldy tlen                ; any mark? (from the last character down)
        beq tm_out
-       dey
        lda (sptr),y
        jsr mk_is
        bcs tm_go               ; yes: convert
        tya
        bne -
tm_out  rts
tm_go   ldx #0                  ; X = cells written, Y = characters read
        ldy #0
        stx mk_st               ; plain at the start
tm_lp   cpy tlen                ; all read?
        beq tm_end
        lda (sptr),y
        iny
        jsr mk_is
        bcc tm_chr              ; a character
        bmi +                   ; a mark: set or clear its style bits
        tsb mk_st
        bra tm_lp
+       and #$7f
        trb mk_st
        bra tm_lp
tm_chr  cpx #MK_MAX             ; full: the rest is beyond the screen
        bcs tm_lp
        sta MK_C,x              ; the character and its style
        lda mk_st
        sta mk_a,x
        inx
        bra tm_lp
tm_end  stx tlen                ; the converted text for draw_text
        lda #<MK_C
        sta sptr
        lda #>MK_C
        sta sptr+1
        smb2 tflags
        rts

; draw_text: tlen characters (ASCII, bit 7 ignored) from sptr at (tx, ty), opaque in fgc on bgc,
; 8x8 cells, only inside the clip; tflags bit 0 = bold, bit 1 = draw stars instead of the characters,
; bit 2 = styles per cell in mk_a (set by mk_conv, which runs first: the server's marks take no
; room). tx is advanced past the text (up to the
; clip's right edge). Plane 0 only when fplanes = 1. Leaves plane 0 mapped. Uses A, X, Y, t-registers,
; ptr, ptr2, bc, bc1, m0, m1, rows, plane, gsh, gy, tchar, pval, pmD, tattr.
draw_text
        jsr mk_conv             ; the server's marks out (sptr / tlen may change)
        lda tlen                ; no characters: nothing to do
        bne +
        rts
+       lda #0                  ; the CPU sees plane 0 (the line buffer is above its picture)
        jsr set_plane
        lda #0                  ; tchar = the first character of the next piece
        sta tchar
dt_next
        lda tchar               ; all characters done?
        cmp tlen
        bcc +                   ; no
        rts                     ; done
+       lda tx                  ; at or past the clip's right edge: done
        cmp clip_x1
        lda tx+1                ; (16-bit compare tx with clip_x1)
        sbc clip_x1+1
        bcc +
        rts
+       clc                     ; a cell left of the clip is skipped: t1:t0 = tx + 8
        lda tx
        adc #8
        sta t0
        lda tx+1
        adc #0
        sta t1
        lda clip_x0             ; (16-bit compare clip_x0 with tx + 8)
        cmp t0
        lda clip_x0+1
        sbc t1
        bcc dt_piece            ; clip_x0 < tx + 8: the cell shows
        lda t0                  ; skipped: tx += 8, next character
        sta tx
        lda t1
        sta tx+1
        inc tchar
        bra dt_next
dt_piece                        ; a piece: the characters from tchar whose cells reach the clip
        sec                     ; n = characters left, at most DT_MAXN
        lda tlen
        sbc tchar
        cmp #DT_MAXN+1
        bcc +
        lda #DT_MAXN
+       sta dtn
        lda tx                  ; s = tx & 7, the first byte column bc = tx >> 3
        and #7
        sta gsh
        lda tx+1
        sta t1
        lda tx
        jsr dt_shr3             ; A = t1:A >> 3
        sta bc
        lda tx                  ; lo = max(tx, clip_x0) in t1:t0
        sta t0
        lda tx+1
        sta t1
        lda t0
        cmp clip_x0
        lda t1
        sbc clip_x0+1
        bcs +
        lda clip_x0
        sta t0
        lda clip_x0+1
        sta t1
+       lda t0                  ; m0 = the mask from lo's pixel on, dtlob = lo's byte column
        and #7
        tax
        lda lmask,x
        sta m0
        lda t0
        jsr dt_shr3             ; A = t1:A >> 3
        sta dtlob
        lda dtn                 ; t1:t0 = 8 * n
        jsr dt_x8
        sec                     ; the text's last pixel = tx + 8 * n - 1
        lda t0
        sbc #1
        sta t0
        lda t1
        sbc #0
        sta t1
        clc
        lda tx
        adc t0
        sta t0
        lda tx+1
        adc t1
        sta t1
        sec                     ; t7:t6 = the clip's last pixel
        lda clip_x1
        sbc #1
        sta t6
        lda clip_x1+1
        sbc #0
        sta t7
        lda t0                  ; last = min(text's last pixel, clip's last pixel)
        cmp t6
        lda t1
        sbc t7
        bcc +
        lda t6
        sta t0
        lda t7
        sta t1
+       lda t0                  ; m1 = the mask up to the last pixel, bc1 = its byte column
        and #7
        tax
        lda rmask,x
        sta m1
        lda t0
        jsr dt_shr3             ; A = t1:A >> 3
        sta bc1
        lda ty                  ; the rows: ys = max(ty, clip_y0)
        cmp clip_y0
        bcs +
        lda clip_y0
+       sta t2                  ; t2 = first line
        lda ty                  ; ye = min(ty + 8, clip_y1)
        clc
        adc #8
        bcc +
        lda #$ff                ; (below the screen)
+       cmp clip_y1
        bcc +
        lda clip_y1
+       sec
        sbc t2                  ; rows = ye - ys
        lbcc dt_adv             ; none visible
        lbeq dt_adv
        sta rows
        lda t2                  ; gy = the first glyph row shown
        sec
        sbc ty
        sta gy
        lda #0                  ; plane 0 first
        sta plane
dt_plane
        lda fgc                 ; this plane's bit of the foreground and background: $FF or $00
        ldx plane
        beq +
        lsr                     ; plane 1: colour bit 1
+       and #1
        beq +
        lda #$ff
+       sta t0                  ; t0 = foreground byte
        lda bgc
        ldx plane
        beq +
        lsr
+       and #1
        beq +
        lda #$ff
+       sta pval                ; pval = background byte
        eor t0
        sta pmD                 ; pmD = foreground XOR background
        jsr dt_build            ; the line buffer for this plane
        jsr dt_blit             ; and onto the screen
        lda plane               ; plane 1 next, unless left out
        bne dt_adv
        inc plane
        lda fplanes
        and #2
        bne dt_plane
dt_adv  lda dtn                 ; tx += 8 * n, tchar += n
        clc
        adc tchar
        sta tchar
        lda dtn
        jsr dt_x8
        clc
        lda tx
        adc t0
        sta tx
        lda tx+1
        adc t1
        sta tx+1
        jmp dt_next             ; next piece

; dt_shr3: A = (t1:A) >> 3 (t1 shifted too). dt_x8: t1:t0 = A * 8. Uses A.
dt_shr3
        lsr t1
        ror
        lsr t1
        ror
        lsr t1
        ror
        rts
dt_x8
        sta t0
        lda #0
        sta t1
        asl t0
        rol t1
        asl t0
        rol t1
        asl t0
        rol t1
        rts

; dt_build: the piece's n characters from sptr + tchar into BUF for this plane (pval, pmD): each
; glyph row as bg ^ (glyph & (fg ^ bg)), bold = the row ORed with itself one pixel on, a link's
; bottom row set (underlined), a button's rows inverted. Uses A, X, Y, ptr, ptr2, t0, t5, tattr.
dt_build
        lda #<BUF               ; ptr = BUF, character cell 0
        sta ptr
        lda #>BUF
        sta ptr+1
        ldx tchar               ; X = the character, t5 = one past the last
        txa
        clc
        adc dtn
        sta t5
db_chr  lda tflags              ; tattr = this cell's style: bold from tflags bit 0, the rest
        and #1                  ; from mk_a when tflags bit 2 says so
        bbr2 tflags,+
        ora mk_a,x
+       sta tattr
        txa
        tay
        lda (sptr),y            ; the character
        bbr1 tflags,+           ; (tflags bit 1: every character is a star)
        lda #'*'
+       and #$7f                ; bit 7 ignored
        sta t0
        asl                     ; ptr2 = FONT + c * 8 (the font is page aligned)
        asl
        asl
        sta ptr2
        lda t0
        lsr
        lsr
        lsr
        lsr
        lsr
        ora #>FONT
        sta ptr2+1
        ldy #7                  ; the 8 rows
db_row  lda (ptr2),y
        bbr0 tattr,+            ; not bold: as is
        sta t0                  ; bold: the row ORed with itself one pixel on
        lsr
        ora t0
+       bbr1 tattr,+            ; a link: its bottom row underlined
        cpy #7
        bne +
        lda #$ff
+       bbr2 tattr,+            ; a button: inverted
        eor #$ff
+       and pmD                 ; bg ^ (glyph & (fg ^ bg))
        eor pval
        sta (ptr),y             ; into the cell
        dey
        bpl db_row
        clc                     ; next cell: ptr += 8
        lda ptr
        adc #8
        sta ptr
        bcc +
        inc ptr+1
+       inx                     ; next character
        cpx t5
        bne db_chr
        rts

; dt_blit: BUF onto this plane's screen: the full byte columns by DMA, then the CPU's bytes. Uses
; A, X, Y, t0-t6, ptr, ptr2.
dt_blit
        sec                     ; dtcn = touched byte columns - the partial ones at the ends
        lda bc1
        sbc dtlob
        inc
        sta dtcn
        ldx dtlob               ; X = the first full column
        lda m0                  ; the first byte partial: not a full one
        cmp #$ff
        beq +
        dec dtcn
        inx
+       stx dtf0
        lda m1                  ; the last byte partial too
        cmp #$ff
        beq +
        dec dtcn
+       lda dtcn                ; no full byte (0, or below 0 for one partial byte): edges only
        beq db_edges
        bmi db_edges
        jsr dt_dma              ; the full bytes by DMA
        lda gsh                 ; shifted: the first full byte lacks the previous cell's bits
        beq db_edges
        lda #$ff                ; rewrite it whole (its cell and the one before)
        sta dtm
        lda dtf0
        jsr dt_edge
db_edges
        lda dtlob               ; one byte only: its mask is m0 & m1
        cmp bc1
        bne +
        lda m0
        and m1
        cmp #$ff                ; full: the DMA did it
        beq db_end
        sta dtm
        lda dtlob
        jmp dt_edge
+       lda m0                  ; the first byte partial?
        cmp #$ff
        beq +
        sta dtm
        lda dtlob
        jsr dt_edge
+       lda m1                  ; the last byte partial?
        cmp #$ff
        beq db_end
        sta dtm
        lda bc1
        jmp dt_edge
db_end  rts

; dt_dma: the dtcn full byte columns from dtf0, glyph rows gy .. gy + rows - 1, by COPY jobs of at
; most 128 bytes (a UART byte is never kept waiting): source XY line 200 + row, column dtf0 - bc (the
; line buffer), destination XY line ty + row, column dtf0, in this plane's bank; the shifter = gsh.
; Uses A, X, Y, t0-t6 and the blit list.
dt_dma
        lda dtcn                ; columns, XY modulo = 128 - columns + 1
        sta bv_cnt
        lda #129
        sec
        sbc dtcn
        sta bv_mod
        lda gsh                 ; location 4, H640, the shift
        ora #$48
        sta bv_misc
        lda plane               ; destination bank = the plane
        sta bv_dst+2
        lda #<128               ; rows a job = 128 / columns
        sta t0
        lda #>128
        sta t1
        ldx dtcn
        jsr div16_8
        sta t3
        lda gy                  ; t4 = next glyph row, t5 = rows left
        sta t4
        lda rows
        sta t5
dd_job  lda t5                  ; rows of this job = min(rows left, t3)
        cmp t3
        bcc +
        lda t3
+       sta bv_cnt+1
        sec                     ; source pointer: line 200 + row, column dtf0 - bc
        lda dtf0
        sbc bc
        tax
        lda t4
        clc
        adc #200
        jsr bv_xy
        sta bv_src+1
        stx bv_src
        ldx dtf0                ; destination pointer: line ty + row, column dtf0
        lda t4
        clc
        adc ty
        jsr bv_xy
        sta bv_dst+1
        stx bv_dst
        jsr bv_go               ; run the job
        lda t4                  ; next block of rows
        clc
        adc bv_cnt+1
        sta t4
        lda t5
        sec
        sbc bv_cnt+1
        sta t5
        bne dd_job
        lda #0                  ; the blit list as blit_v expects it: bank 0, no shift
        sta bv_dst+2
        lda #$48
        sta bv_misc
        rts

; dt_edge: screen byte column A of this plane, glyph rows gy .. gy + rows - 1, merged under the mask
; dtm: the new byte = (previous cell << (8 - s)) | (this cell >> s), the cells being the line buffer's
; at column A - bc and the one before (blank before the first). Read and written through the DAT port.
; Uses A, X, Y, t0-t3, ptr, ptr2.
dt_edge
        sta $d03c               ; DAT column (BPX)
        sec
        sbc bc                  ; the cell: A = column - bc
        sta t2
        jsr dt_x8               ; ptr = BUF + 8 * cell
        clc
        lda t0
        adc #<BUF
        sta ptr
        lda t1
        adc #>BUF
        sta ptr+1
        lda #<zcol              ; ptr2 = the cell before: blank for the first
        sta ptr2
        lda #>zcol
        sta ptr2+1
        lda t2
        beq +
        lda ptr                 ; not the first: ptr - 8
        sec
        sbc #8
        sta ptr2
        lda ptr+1
        sbc #0
        sta ptr2+1
+       ldy gy                  ; Y = glyph row
        lda rows
        sta t3                  ; t3 = rows left
de_row  lda (ptr2),y            ; t1:t0 = previous cell : this cell, shifted right by s
        sta t1
        lda (ptr),y
        sta t0
        ldx gsh
        beq +
-       lsr t1
        ror t0
        dex
        bne -
+       tya                     ; the screen row = ty + glyph row
        clc
        adc ty
        sta $d03d               ; DAT row (BPY)
        ldx plane               ; the plane's DAT port
        lda dtm                 ; the bits kept: old & ~mask
        eor #$ff
        and $d040,x
        sta t1
        lda t0                  ; the new bits: byte & mask
        and dtm
        ora t1
        sta $d040,x
        iny                     ; next row
        dec t3
        bne de_row
        rts

; text_ps: draw the length-prefixed string at sptr like draw_text. Uses as draw_text.
; text_ps: draw the length-prefixed string at sptr (see draw_text). Uses as draw_text.
text_ps
        ldy #0
        lda (sptr),y            ; length byte
        sta tlen                ; tlen = length
        inw sptr                ; text starts after the length byte
        jmp draw_text           ; draw it

; big_text: tlen characters from sptr scaled 4x across and 2x down in colour fgc
; (transparent background), at (tx, ty). Uses A, X, Y, t-registers, R.
big_text
        lda #0
        sta tchar               ; tchar = 0
bt_char
        lda tchar               ; all characters done?
        cmp tlen
        bcc +
        rts
+       ldy tchar               ; the character
        lda (sptr),y
        and #$7f
        sta ptr2                ; ptr2 = glyph address as in draw_text
        lda #0
        sta ptr2+1
        asl ptr2
        rol ptr2+1
        asl ptr2
        rol ptr2+1
        asl ptr2
        rol ptr2+1
        clc
        lda ptr2+1
        adc #>FONT
        sta ptr2+1
        lda #0
        sta t2                  ; t2 = glyph row
bt_row
        ldy t2
        lda (ptr2),y            ; glyph row bits
        sta t3                  ; t3 = row bits, shifted out to the left
        lda #0
        sta t4                  ; t4 = pixel column
bt_px
        asl t3                  ; next pixel into the carry
        bcc bt_pnext            ; clear: nothing to draw
        lda t4                  ; R = (tx + col * 4, ty + row * 2, 4, 2)
        asl
        asl
        clc
        adc tx
        sta rx
        lda tx+1
        adc #0
        sta rx+1
        lda t2
        asl
        clc
        adc ty
        sta ry
        lda #4                  ; width 4
        sta rw
        lda #0
        sta rw+1
        lda #2                  ; height 2
        sta rh
        lda t2                  ; r_fill uses t-registers 4-7: keep ours
        pha
        lda t3
        pha
        lda t4
        pha
        lda fgc
        jsr r_fill              ; draw the 4x2 block
        pla
        sta t4
        pla
        sta t3
        pla
        sta t2
bt_pnext
        inc t4                  ; next pixel column
        lda t4                  ; 8 pixels?
        cmp #8
        bne bt_px
        inc t2                  ; next glyph row
        lda t2                  ; 8 rows?
        cmp #8
        bne bt_row
        clc
        lda tx                  ; tx += 32 (8 pixels of 4 wide)
        adc #32
        sta tx
        bcc +
        inc tx+1
+       inc tchar               ; next character
        lbra bt_char            ; loop
