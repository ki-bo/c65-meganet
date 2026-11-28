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
; clip_set: derive the byte columns and masks from clip_x0/clip_x1. Uses A.
clip_set
        lda clip_x0+1           ; first byte column = x0 >> 3
        sta t7
        lda clip_x0
        lsr t7
        ror                     ; (the shifts give x0 >> 3)
        lsr t7
        ror
        lsr t7
        ror
        sta cbc0                ; cbc0 = first byte column inside the clip
        lda clip_x0
        and #7
        tax                     ; X = x0 & 7
        lda lmask,x
        sta cm0                 ; cm0 = mask of the first column
        sec                     ; last pixel = x1 - 1
        lda clip_x1
        sbc #1
        sta t6                  ; t7:t6 = x1 - 1
        lda clip_x1+1
        sbc #0
        sta t7
        lda t6
        and #7
        tax                     ; X = (x1 - 1) & 7
        lda rmask,x
        sta cm1                 ; cm1 = mask of the last column
        lda t6
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta cbc1                ; cbc1 = last byte column inside the clip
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
clip_stk !fill 36, 0            ; 6 bytes a level, 6 levels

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
        bcc +
        jmp dma_fill            ; full bytes between: DMA fill
+       rts                     ; no full bytes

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

; dma_go: run the DMA job at dma_list and wait for it. Uses A.
dma_go
        lda #0                  ; DMA list in bank 0
        sta $d702
        lda #>dma_list          ; list address high
        sta $d701
        lda #<dma_list          ; list address low: starts the job
        sta $d700               ; the CPU waits until the job is done
        rts                     ; done

dma_list                        ; DMA job of dma_fill: one FILL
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
        !byte $48               ; location 4 ($8000), H640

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
r_stk   !fill 48, 0             ; 6 bytes a level, 8 levels

; ---- text --------------------------------------------------------------------------
; colmask: A = byte column -> A = the pixel mask of that column inside the clip (0 = outside).
; colmask: A = byte column -> A = the clip mask of that column. Uses nothing else.
colmask
        cmp cbc0                ; left of the clip?
        bcc cm_zero             ; yes: no pixels
        cmp cbc1                ; last clip column?
        beq cm_last             ; yes
        bcs cm_zero             ; right of the clip: no pixels
        cmp cbc0                ; first clip column?
        bne +
        lda cm0                 ; partial mask of the first column
        rts
+       lda #$ff                ; a column inside the clip: all pixels
        rts
cm_last cmp cbc0                ; last column: also the first one?
        bne +
        lda cm0                 ; both edge masks
        and cm1
        rts
+       lda cm1                 ; right edge mask
        rts
cm_zero lda #0                  ; outside the clip
        rts

; draw_text: tlen characters (ASCII, bit 7 ignored) from sptr at (tx, ty), opaque in
; fgc on bgc, 8x8 cells; tflags bit 0 = bold. tx is advanced past the text.
; Uses A, X, Y, t-registers, ptr, ptr2.
draw_text
        lda #0                  ; tchar = 0
        sta tchar
dt_next
        lda tchar               ; all characters drawn?
        cmp tlen
        bcc +                   ; no
        rts                     ; done
+       lda tx                  ; stop at the clip's right edge
        cmp clip_x1
        lda tx+1                ; (16-bit compare tx with clip_x1)
        sbc clip_x1+1
        bcc +
        rts
+       clc                     ; skip a cell left of the clip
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
        lbcs dt_adv             ; clip_x0 >= x + 8
        ldy tchar               ; glyph address = FONT + (c & $7F) * 8
        lda (sptr),y            ; the character
        and #$7f                ; bit 7 ignored
        sta ptr2                ; ptr2 = c * 8 ...
        lda #0
        sta ptr2+1
        asl ptr2
        rol ptr2+1
        asl ptr2
        rol ptr2+1
        asl ptr2
        rol ptr2+1
        clc                     ; ... + FONT (the font is page aligned)
        lda ptr2+1
        adc #>FONT
        sta ptr2+1              ; ptr2 = glyph address
        lda tx+1                ; byte column and shift
        sta t1
        lda tx
        and #7
        sta gsh                 ; gsh = x & 7: shift of the glyph in its byte
        lda tx
        lsr t1
        ror
        lsr t1
        ror
        lsr t1
        ror
        sta bc                  ; bc = x >> 3
        jsr colmask             ; m0: the left byte, m1: the right byte
        ldx gsh
        and lmask,x             ; only the pixels the glyph covers in the left byte
        sta m0                  ; m0 = left byte mask
        lda gsh                 ; no shift: no right byte
        beq +
        lda bc
        clc
        adc #1                  ; the next byte column
        jsr colmask             ; its clip mask
        ldx gsh
        sta t0
        lda lmask,x
        eor #$ff                ; the pixels the glyph covers in the right byte
        and t0                  ; within the clip
+       sta m1                  ; m1 = right byte mask
        ora m0                  ; nothing visible?
        lbeq dt_adv             ; then next character
        ldy #0                  ; the 8 rows, shifted right by gsh: gbh = left byte, gbl = right
dt_glyph
        lda (ptr2),y            ; glyph row
        bbr0 tflags,+           ; not bold: skip
        sta t0                  ; bold: the row ORed with itself one pixel on
        lsr                     ; row shifted one pixel right
        ora t0                  ; row ORed with itself: bold
+       sta t0                  ; t0 = row (left part)
        lda #0                  ; t1 = bits shifted out to the right
        sta t1
        ldx gsh                 ; X = shift
        beq +                   ; no shift
dt_sh   lsr t0                  ; shift the 16-bit row right
        ror t1                  ; bits go to the right byte
        dex                     ; shifts left
        bne dt_sh               ; loop
+       lda t0
        sta gbh,y               ; gbh = left byte of the row
        lda t1
        sta gbl,y               ; gbl = right byte of the row
        iny                     ; next row
        cpy #8                  ; 8 rows
        bne dt_glyph            ; loop
        lda #0                  ; plane 0 first
        sta plane               ; current plane
dt_plane
        lda plane
        jsr set_plane           ; map the plane
        lda fgc                 ; plane values of foreground and background
        ldx plane               ; X = plane
        beq +                   ; plane 0: fg as is
        lsr                     ; plane 1: use colour bit 1
+       and #1                  ; this plane's bit
        beq +
        lda #$ff                ; set: all pixels
+       sta pmF                 ; pmF = foreground byte
        lda bgc
        ldx plane               ; X = plane
        beq +
        lsr
+       and #1                  ; this plane's bit
        beq +
        lda #$ff
+       sta pval                ; pval = background byte
        eor pmF                 ; fg XOR bg
        sta pmD                 ; pmD = fg XOR bg
        ldx #0                  ; X = glyph row
dt_row
        txa                     ; screen row = ty + glyph row
        clc
        adc ty                  ; add ty
        bcs dt_rnext            ; below the screen
        cmp clip_y0             ; above the clip?
        bcc dt_rnext            ; skip the row
        cmp clip_y1             ; below the clip?
        bcs dt_rnext            ; skip the row
        tay                     ; ptr = row address + (tx & $FFF8)
        lda tx
        and #$f8
        clc
        adc ROWTAB_L,y
        sta ptr                 ; ptr low
        lda tx+1                ; add the high byte
        adc ROWTAB_H,y
        sta ptr+1               ; ptr high
        ldy #0                  ; left byte at offset 0
        lda m0                  ; nothing visible there?
        beq +                   ; skip the left byte
        lda gbh,x               ; byte = bg ^ (glyph & (fg ^ bg)), written under mask m0
        and pmD
        eor pval
        eor (ptr),y
        and m0                  ; only the bits under the mask change
        eor (ptr),y
        sta (ptr),y             ; write the byte
+       lda m1                  ; right byte visible?
        beq dt_rnext            ; no
        ldy #8                  ; next byte column
        lda gbl,x               ; right byte of the glyph row
        and pmD
        eor pval
        eor (ptr),y
        and m1                  ; only the bits under the mask change
        eor (ptr),y
        sta (ptr),y             ; write the byte
dt_rnext
        inx                     ; next glyph row
        cpx #8                  ; 8 rows
        bne dt_row              ; loop
        lda plane               ; first plane done?
        bne +                   ; second plane done
        inc plane               ; do plane 1
        lda fplanes             ; plane 1 left out: done
        and #2
        lbne dt_plane           ; next plane
+       lda #0                  ; back to plane 0 for the other drawing code
        jsr set_plane           ; map plane 0
dt_adv  clc
        lda tx                  ; tx += 8
        adc #8
        sta tx
        bcc +
        inc tx+1
+       inc tchar               ; next character
        jmp dt_next             ; loop
gbh     !fill 8, 0              ; glyph rows, left bytes
gbl     !fill 8, 0              ; glyph rows, right bytes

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
