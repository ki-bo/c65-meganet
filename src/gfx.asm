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
        phx
        phy
        cmp #0
        bne +
        lda #0
        tax
        tay
        taz
        map
        eom
        bra ++
+       lda #0
        tax
        tay                     ; upper offset bits 15-8 = 0
        ldz #$31                ; map blocks 4 and 5, upper offset bits 19-16 = 1
        map
        eom
        ldz #0
++      ply
        plx
        rts

; ---- row table -------------------------------------------------------------------
; rowtab: address of the first byte of each pixel row. Uses A, X, t0, t1.
init_rowtab
        lda #<PLANE
        sta t0
        lda #>PLANE
        sta t1
        ldx #0
--      ldy #0                  ; the 8 rows of a cell row are consecutive bytes
-       tya
        clc
        adc t0
        sta ROWTAB_L,x
        lda t1
        adc #0
        sta ROWTAB_H,x
        inx
        cpx #SCR_H
        beq +
        iny
        cpy #8
        bne -
        clc                     ; next cell row: 640 bytes on
        lda t0
        adc #<640
        sta t0
        lda t1
        adc #>640
        sta t1
        bra --
+       rts

; masks: lmask[s] = pixels s..7 of a byte, rmask[e] = pixels 0..e
lmask   !byte $ff, $7f, $3f, $1f, $0f, $07, $03, $01
rmask   !byte $80, $c0, $e0, $f0, $f8, $fc, $fe, $ff

; ---- clipping -----------------------------------------------------------------
; clip_full: clip to the whole screen.
clip_full
        lda #0
        sta clip_x0
        sta clip_x0+1
        sta clip_y0
        lda #<SCR_W
        sta clip_x1
        lda #>SCR_W
        sta clip_x1+1
        lda #SCR_H
        sta clip_y1
        ; fall through
; clip_set: derive the byte columns and masks from clip_x0/clip_x1. Uses A.
clip_set
        lda clip_x0+1           ; first byte column = x0 >> 3
        sta t7
        lda clip_x0
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta cbc0
        lda clip_x0
        and #7
        tax
        lda lmask,x
        sta cm0
        sec                     ; last pixel = x1 - 1
        lda clip_x1
        sbc #1
        sta t6
        lda clip_x1+1
        sbc #0
        sta t7
        lda t6
        and #7
        tax
        lda rmask,x
        sta cm1
        lda t6
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta cbc1
        rts

; clip_push / clip_pop: save and restore the clip rectangle (depth 6). Uses A, X.
clip_push
        ldx clip_sp
        lda clip_x0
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
        txa
        clc
        adc #6
        sta clip_sp
        rts
clip_pop
        sec
        lda clip_sp
        sbc #6
        sta clip_sp
        tax
        lda clip_stk,x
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
        jmp clip_set
clip_sp  !byte 0
clip_stk !fill 36, 0

; clip_to_r: intersect the clip rectangle with R (rx, ry, rw, rh). C = 1 if empty.
; Uses A, X.
clip_to_r
        jsr r_to_g
        jsr g_clip
        bcs +
        lda gx0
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
        jsr clip_set
        clc
+       rts

; ---- rectangles ----------------------------------------------------------------
; r_to_g: G = R as x0, x1 = x0 + w, y0, y1 = y0 + h (y1 at most 255). Uses A.
r_to_g
        lda rx
        sta gx0
        clc
        adc rw
        sta gx1
        lda rx+1
        sta gx0+1
        adc rw+1
        sta gx1+1
        lda ry
        sta gy0
        clc
        adc rh
        bcc +
        lda #$ff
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
        lda gy0
        cmp clip_y0
        bcs +
        lda clip_y0
        sta gy0
+       lda gy1
        cmp clip_y1
        bcc +
        lda clip_y1
        sta gy1
+       lda gy0
        cmp gy1                 ; C = 1 if y0 >= y1
++      rts

; r_fill: fill R with colour A. Uses A, X, Y.
r_fill
        sta colour
        jsr r_to_g
        ; fall through
; fill_g: fill G (clipped) with colour. Uses A, X, Y.
fill_g
        jsr g_clip
        bcc +
        rts
+       lda gx0+1               ; first and last byte column, their masks
        sta t7
        lda gx0
        and #7
        tax
        lda lmask,x
        sta m0
        lda gx0
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta bc
        sec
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
        sta m1
        lda t6
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta bc1
        sec
        lda gy1
        sbc gy0
        sta rows
        lda bc                  ; one byte column: the edge path with both masks
        cmp bc1
        bne +
        lda m0
        and m1
        jmp edge_col
+       lda m0                  ; the left edge
        cmp #$ff
        beq +
        jsr edge_col            ; (A = m0)
        inc bc                  ; (the middle starts one on)
+       lda m1                  ; the right edge
        cmp #$ff
        beq +
        lda bc1
        pha
        lda m1
        sta t4
        pla
        jsr edge_col_m
        dec bc1
+       lda bc1                 ; the full bytes between: DMA
        cmp bc
        bcc +
        jmp dma_fill
+       rts

; edge_col: byte column bc (A = mask) of rows gy0.. (rows), colour; edge_col_m: column A,
; mask t4. Both planes through the DAT port. Uses A, X, Y, t4-t7.
edge_col
        sta t4
        lda bc
edge_col_m
        sta $d03c               ; BPX (BPY8 = 0)
        lda t4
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
        ldy gy0
        ldx rows
        lda fplanes             ; plane 0 only: the shorter loop
        cmp #1
        beq ec_p0
-       sty $d03d               ; BPY
        lda $d040
        and t5
        ora t6
        sta $d040
        lda $d041
        and t5
        ora t7
        sta $d041
        iny
        dex
        bne -
        rts
ec_p0   sty $d03d
        lda $d040
        and t5
        ora t6
        sta $d040
        iny
        dex
        bne ec_p0
        rts

; fplanes: the planes fills and text write (bit 0 plane 0, bit 1 plane 1). 3 normally; 1
; where plane 1 is known to be 0 and stays 0 (black or white on white).
fplanes !byte 3

; dma_fill: columns bc..bc1 (full bytes), rows gy0.. (rows), colour: one XY-mode FILL job
; per plane and per block of rows (at most 256 bytes a job, so the UART is served in
; between). Uses A, X, Y, t0-t7.
dma_fill
        sec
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
        ldx dl_cnt
        jsr div16_8
        sta t3                  ; t3 = rows a job
        lda gy0
        sta t4                  ; t4 = the next row
        lda rows
        sta t5                  ; t5 = rows left
df_blk  lda t5
        cmp t3
        bcc +
        lda t3
+       sta dl_cnt+1            ; rows of this job
        lda t4                  ; destination XY pointer: Y << 7 | X
        lsr
        sta dl_dst+1
        lda #0
        ror
        ora bc
        sta dl_dst
        lda #0                  ; plane 0
        sta dl_dst+2
        lda colour
        and #1
        beq +
        lda #$ff
+       sta dl_src
        jsr dma_go
        lda fplanes             ; plane 1, unless left out
        and #2
        beq ++
        lda #1
        sta dl_dst+2
        lda colour
        and #2
        beq +
        lda #$ff
+       sta dl_src
        jsr dma_go
++
        lda t4
        clc
        adc dl_cnt+1
        sta t4
        lda t5
        sec
        sbc dl_cnt+1
        sta t5
        bne df_blk
        rts

dma_go
        lda #0
        sta $d702
        lda #>dma_list
        sta $d701
        lda #<dma_list
        sta $d700               ; the CPU waits until the job is done
        rts

dma_list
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
; lines top down; moving down counts both pointers down from the block's last byte (S_DIR,
; D_DIR), so the overlap is safe either way. The partial edge bytes go through the DAT port
; under their masks, so the pixels beside the block stay. Uses A, X, Y, t0-t7.
blit_v
        lda bl_h
        bne +
        rts
+       lda bl_x0+1             ; first and last byte column, their masks
        sta t7
        lda bl_x0
        and #7
        tax
        lda lmask,x
        sta m0
        lda bl_x0
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta bc
        sec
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
        sta m1
        lda t6
        lsr t7
        ror
        lsr t7
        ror
        lsr t7
        ror
        sta bc1
        lda bc                  ; one column: masked through DAT
        cmp bc1
        bne +
        lda m0
        and m1
        sta t4
        lda bc
        jmp bl_edge
+       lda m0                  ; the left edge
        cmp #$ff
        beq +
        sta t4
        lda bc
        jsr bl_edge
        inc bc
+       lda m1                  ; the right edge
        cmp #$ff
        beq +
        sta t4
        lda bc1
        jsr bl_edge
        dec bc1
+       lda bc1                 ; the full bytes between
        cmp bc
        bcs +
        rts
+       sec
        sbc bc
        inc
        sta bv_cnt              ; columns
        lda #129                ; XY modulo: 128 - columns + 1
        sec
        sbc bv_cnt
        sta bv_mod
        lda #<128               ; rows a job = 128 / columns
        sta t0
        lda #>128
        sta t1
        ldx bv_cnt
        jsr div16_8
        sta t3
        lda bl_h
        sta t5                  ; t5 = lines left
        bit bl_s
        bmi bv_down
        lda #$00                ; up: COPY counting up, from the top
        sta bv_list
        lda bl_y
        sta t4                  ; t4 = the next destination line
bv_up   lda t5
        cmp t3
        bcc +
        lda t3
+       sta bv_cnt+1
        lda t4                  ; destination XY: the block's first line, first column
        ldx bc
        jsr bv_xy
        sta bv_dst+1
        stx bv_dst
        lda t4                  ; source XY: s lines further
        clc
        adc bl_s
        ldx bc
        jsr bv_xy
        sta bv_src+1
        stx bv_src
        jsr bv_go
        lda t4
        clc
        adc bv_cnt+1
        sta t4
        lda t5
        sec
        sbc bv_cnt+1
        sta t5
        bne bv_up
        rts
bv_down lda #$30                ; down: both pointers count down, from the last byte
        sta bv_list
        lda bl_y
        clc
        adc bl_h
        sta t4                  ; t4 = one past the last destination line left
-       lda t5
        cmp t3
        bcc +
        lda t3
+       sta bv_cnt+1
        lda t4                  ; destination XY: the block's last line, last column
        dec
        ldx bc1
        jsr bv_xy
        sta bv_dst+1
        stx bv_dst
        lda t4                  ; source XY: s lines further (s < 0: above)
        dec
        clc
        adc bl_s
        ldx bc1
        jsr bv_xy
        sta bv_src+1
        stx bv_src
        jsr bv_go
        lda t4
        sec
        sbc bv_cnt+1
        sta t4
        lda t5
        sec
        sbc bv_cnt+1
        sta t5
        bne -
        rts

; bv_xy: line A, byte column X -> the XY pointer: A = high (line >> 1), X = low
; ((line & 1) << 7 | column). Uses t6.
bv_xy
        stx t6
        lsr
        tax
        lda #0
        ror
        ora t6
        sta t6
        txa
        ldx t6
        rts

bv_go
        lda #0
        sta $d702
        lda #>bv_list
        sta $d701
        lda #<bv_list
        sta $d700               ; the CPU waits until the job is done
        rts

bv_list !byte $00               ; COPY; $30: both pointers count down
bv_cnt  !word 0                 ; columns, rows
bv_src  !byte 0, 0, 0           ; XY pointer, bank 0 (plane 0)
bv_dst  !byte 0, 0, 0
        !byte $0f               ; source and destination XY
bv_mod  !byte 0                 ; XY modulo
        !byte $48               ; location 4 ($8000), H640

; bl_edge: byte column A of the block under mask t4, plane 0 through the DAT port, line by
; line in the safe order. Keeps t4. Uses A, X, Y, t5.
bl_edge
        sta $d03c               ; BPX (BPY8 = 0)
        lda t4
        eor #$ff
        sta t5                  ; t5 = bits kept
        ldx bl_h
        bit bl_s
        bmi be_down
        ldy bl_y                ; up: top down
-       jsr be_line
        iny
        dex
        bne -
        rts
be_down lda bl_y                ; down: bottom up
        clc
        adc bl_h
        tay
-       dey
        jsr be_line
        dex
        bne -
        rts
be_line tya                     ; line Y from line Y + s, under the mask
        clc
        adc bl_s
        sta $d03d
        lda $d040
        and t4
        sta be_t
        sty $d03d
        lda $d040
        and t5
        ora be_t
        sta $d040
        rts
be_t    !byte 0

bl_x0   !word 0                 ; blit_v parameters
bl_x1   !word 0
bl_y    !byte 0
bl_h    !byte 0
bl_s    !byte 0

; r_frame: 1-pixel bevel on R's border: top and left in A, bottom and right in X.
; R unchanged. Uses A, X, Y, t-registers.
r_frame
        stx rf_br
        sta rf_tl
        jsr r_save
        lda #1                  ; top
        sta rh
        lda rf_tl
        jsr r_fill
        jsr r_restore_keep
        lda #1                  ; left
        sta rw
        lda #0
        sta rw+1
        lda rf_tl
        jsr r_fill
        jsr r_restore_keep
        clc                     ; bottom
        lda ry
        adc rh
        sec
        sbc #1
        sta ry
        lda #1
        sta rh
        lda rf_br
        jsr r_fill
        jsr r_restore_keep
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
        jsr r_fill
        jmp r_restore
rf_tl   !byte 0
rf_br   !byte 0

; r_inset: shrink R by one pixel on each side. Uses A.
r_inset
        inw rx
        inc ry
        sec
        lda rw
        sbc #2
        sta rw
        lda rw+1
        sbc #0
        sta rw+1
        dec rh
        dec rh
        rts

; r_save / r_restore: a stack of R (depth 8). r_restore_keep restores without popping.
r_save
        ldx r_sp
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
        txa
        clc
        adc #6
        sta r_sp
        rts
r_restore
        jsr r_restore_keep
        sec
        lda r_sp
        sbc #6
        sta r_sp
        rts
r_restore_keep
        lda r_sp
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
r_sp    !byte 0
r_stk   !fill 48, 0

; ---- text --------------------------------------------------------------------------
; colmask: A = byte column -> A = the clip mask of that column. Uses nothing else.
colmask
        cmp cbc0
        bcc cm_zero
        cmp cbc1
        beq cm_last
        bcs cm_zero
        cmp cbc0
        bne +
        lda cm0
        rts
+       lda #$ff
        rts
cm_last cmp cbc0
        bne +
        lda cm0
        and cm1
        rts
+       lda cm1
        rts
cm_zero lda #0
        rts

; draw_text: tlen characters (ASCII, bit 7 ignored) from sptr at (tx, ty), opaque in
; fgc on bgc, 8x8 cells; tflags bit 0 = bold. tx is advanced past the text.
; Uses A, X, Y, t-registers, ptr, ptr2.
draw_text
        lda #0
        sta tchar
dt_next
        lda tchar
        cmp tlen
        bcc +
        rts
+       lda tx                  ; stop at the clip's right edge
        cmp clip_x1
        lda tx+1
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
        lda clip_x0
        cmp t0
        lda clip_x0+1
        sbc t1
        lbcs dt_adv             ; clip_x0 >= x + 8
        ldy tchar               ; glyph address = FONT + (c & $7F) * 8
        lda (sptr),y
        and #$7f
        sta ptr2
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
        lda tx+1                ; byte column and shift
        sta t1
        lda tx
        and #7
        sta gsh
        lda tx
        lsr t1
        ror
        lsr t1
        ror
        lsr t1
        ror
        sta bc
        jsr colmask             ; m0: the left byte, m1: the right byte
        ldx gsh
        and lmask,x
        sta m0
        lda gsh
        beq +
        lda bc
        clc
        adc #1
        jsr colmask
        ldx gsh
        sta t0
        lda lmask,x
        eor #$ff
        and t0
+       sta m1
        ora m0
        lbeq dt_adv
        ldy #0                  ; the 8 rows, shifted right by gsh: gbh = left byte, gbl = right
dt_glyph
        lda (ptr2),y
        bbr0 tflags,+
        sta t0                  ; bold: the row ORed with itself one pixel on
        lsr
        ora t0
+       sta t0
        lda #0
        sta t1
        ldx gsh
        beq +
dt_sh   lsr t0
        ror t1
        dex
        bne dt_sh
+       lda t0
        sta gbh,y
        lda t1
        sta gbl,y
        iny
        cpy #8
        bne dt_glyph
        lda #0
        sta plane
dt_plane
        lda plane
        jsr set_plane
        lda fgc                 ; plane values of foreground and background
        ldx plane
        beq +
        lsr
+       and #1
        beq +
        lda #$ff
+       sta pmF
        lda bgc
        ldx plane
        beq +
        lsr
+       and #1
        beq +
        lda #$ff
+       sta pval                ; pval = background byte
        eor pmF
        sta pmD                 ; pmD = fg XOR bg
        ldx #0                  ; X = glyph row
dt_row
        txa
        clc
        adc ty
        bcs dt_rnext            ; below the screen
        cmp clip_y0
        bcc dt_rnext
        cmp clip_y1
        bcs dt_rnext
        tay                     ; ptr = row address + (tx & $FFF8)
        lda tx
        and #$f8
        clc
        adc ROWTAB_L,y
        sta ptr
        lda tx+1
        adc ROWTAB_H,y
        sta ptr+1
        ldy #0
        lda m0
        beq +
        lda gbh,x               ; byte = bg ^ (glyph & (fg ^ bg)), written under mask m0
        and pmD
        eor pval
        eor (ptr),y
        and m0
        eor (ptr),y
        sta (ptr),y
+       lda m1
        beq dt_rnext
        ldy #8
        lda gbl,x
        and pmD
        eor pval
        eor (ptr),y
        and m1
        eor (ptr),y
        sta (ptr),y
dt_rnext
        inx
        cpx #8
        bne dt_row
        lda plane
        bne +
        inc plane
        lda fplanes             ; plane 1 left out: done
        and #2
        lbne dt_plane
+       lda #0
        jsr set_plane
dt_adv  clc
        lda tx
        adc #8
        sta tx
        bcc +
        inc tx+1
+       inc tchar
        jmp dt_next
gbh     !fill 8, 0
gbl     !fill 8, 0

; text_ps: draw the length-prefixed string at sptr (see draw_text). Uses as draw_text.
text_ps
        ldy #0
        lda (sptr),y
        sta tlen
        inw sptr
        jmp draw_text

; big_text: tlen characters from sptr scaled 4x across and 2x down in colour fgc
; (transparent background), at (tx, ty). Uses A, X, Y, t-registers, R.
big_text
        lda #0
        sta tchar
bt_char
        lda tchar
        cmp tlen
        bcc +
        rts
+       ldy tchar
        lda (sptr),y
        and #$7f
        sta ptr2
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
        lda (ptr2),y
        sta t3                  ; t3 = row bits, shifted out to the left
        lda #0
        sta t4                  ; t4 = pixel column
bt_px
        asl t3
        bcc bt_pnext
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
        lda #4
        sta rw
        lda #0
        sta rw+1
        lda #2
        sta rh
        lda t2                  ; r_fill uses t-registers 4-7: keep ours
        pha
        lda t3
        pha
        lda t4
        pha
        lda fgc
        jsr r_fill
        pla
        sta t4
        pla
        sta t3
        pla
        sta t2
bt_pnext
        inc t4
        lda t4
        cmp #8
        bne bt_px
        inc t2
        lda t2
        cmp #8
        bne bt_row
        clc
        lda tx
        adc #32
        sta tx
        bcc +
        inc tx+1
+       inc tchar
        lbra bt_char
