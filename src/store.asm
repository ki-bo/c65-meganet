; -----------------------------------------------------------------------------
; Stores: the rows of list boxes, drop-downs, edit areas and text views, in bank 1.
; Store s (0-10) is 4 KB: s 0-7 at $10000 + s * $1000, s 8-10 at $1C000 + (s - 8) * $1000
; (above plane 1, below the colour RAM at $1F800), seen at $8000 while mapped (st_map;
; set_plane 0 unmaps). Rows are length-prefixed: a list 64 rows of 64 bytes, a drop-down
; 128 rows of 32, an edit area 32 lines of 64. A text view keeps its lines packed in a ring
; (ring.asm), in its store or in the RAM expansion.
; Each such gadget owns one store (g_st); a gadget without one shows nothing. A drop-down's
; pop-up list shares its store without owning it.
; -----------------------------------------------------------------------------

NSTORE  = 11
LROWS   = 64
DROWS   = 128
ELINES  = 32

g_st    = $c680                 ; gadget -> store, $FF none
g_dirty = $c6c0                 ; gadget drawn again at the main loop's next quiet moment

st_owner !fill NSTORE, $ff      ; store -> gadget, $FF free
st_count !fill NSTORE, 0        ; rows / lines held
st_rmax  !byte 0

; st_map: A = store -> its 4 KB at $8000. Keeps X, Y; Z = 0 after.
st_map
        phx
        phy
        ldz #$10                ; map block 4, offset bits 19-16 = 0
        cmp #8
        bcc +
        sbc #8                  ; s 8-10: offset $14000 + (s - 8) * $1000
        ldz #$11
        asl
        asl
        asl
        asl
        adc #$40
        bra ++
+       asl                     ; s 0-7: offset $8000 + s * $1000
        asl
        asl
        asl
        adc #$80
++      tay
        lda #0
        tax
        map
        eom
        ldz #0
        ply
        plx
        rts

; st_alloc: a store for gadget gi (g_st set, empty). Uses A, X.
st_alloc
        ldx #NSTORE-1
-       lda st_owner,x
        cmp #$ff
        beq +
        dex
        bpl -
        ldx gi                  ; none free
        lda #$ff
        sta g_st,x
        rts
+       lda gi
        sta st_owner,x
        lda #0
        sta st_count,x
        txa
        ldx gi
        sta g_st,x
        lda g_kind,x            ; a text view: an empty ring
        cmp #K_TEXTVIEW
        bne +
        lda g_st,x
        tax
        jsr ring_init
+       rts

; st_free: free the store of gadget X (if it owns one). Keeps X. Uses A, Y.
st_free
        ldy g_st,x
        cpy #$ff
        beq +
        lda #$ff
        sta g_st,x
        txa
        cmp st_owner,y
        bne +
        lda #$ff
        sta st_owner,y
        lda g_kind,x            ; a text view gives back its expansion slot
        cmp #K_TEXTVIEW
        bne +
        phx
        tya
        tax
        jsr ring_free
        plx
+       rts

; st_row_ptr: store X, row A -> stp = its address in the mapped store. Uses A, Y.
st_row_ptr
        ldy st_owner,x          ; (keeps X)
        pha
        lda g_kind,y
        cmp #K_DROPDOWN
        bne sr_64
        pla                     ; drop-down: $8000 + row * 32
        sta t0
        lsr
        lsr
        lsr
        clc
        adc #$80
        sta stp+1
        lda t0
        and #7
        asl
        asl
        asl
        asl
        asl
        sta stp
        rts
sr_64   pla                     ; list, edit area: $8000 + row * 64
        sta t0
        lsr
        lsr
        clc
        adc #$80
        sta stp+1
        lda t0
        and #3
        lsr
        ror
        ror
        sta stp
        rts

; st_get: store X, row/line A -> LBUF (length-prefixed). Uses A, Y.
st_get
        jsr st_row_ptr
        txa
        jsr st_map
        ldy #0
        lda (stp),y
        cmp #80
        bcc +
        lda #79
+       sta LBUF
        tay
        beq +
-       lda (stp),y
        sta LBUF,y
        dey
        bne -
+       lda #0
        jmp set_plane           ; unmap

; st_put: store X, row/line A <- the piece wpiece / wlen (cut to the row size). Uses A, Y.
st_put
        pha
        ldy st_owner,x
        lda #31
        sta st_rmax
        lda g_kind,y
        cmp #K_DROPDOWN
        beq +
        lda #63
        sta st_rmax
+       pla
        jsr st_row_ptr
        txa
        jsr st_map
        ldy #0
        lda wlen
        cmp st_rmax             ; the row size of the store's kind
        bcc +
        lda st_rmax
+       sta (stp),y
        tay
        beq +
-       dey
        lda (wpiece),y
        iny
        sta (stp),y
        dey
        bne -
+       lda #0
        jmp set_plane

; ---- word wrap ---------------------------------------------------------------------------
; wrap_next: the next piece of wsrc / wrem at wcols columns: wpiece / wlen; wsrc and
; wrem move past it and the spaces after it. Call while wrem > 0. Uses A, Y.
wrap_next
        lda wsrc
        sta wpiece
        lda wsrc+1
        sta wpiece+1
        lda wrem
        cmp wcols
        beq +
        bcs wn_cut
+       sta wlen                ; the rest fits
        bra wn_adv
wn_cut  ldy wcols               ; the last space at or before column wcols
-       lda (wsrc),y
        cmp #' '
        beq +
        dey
        bne -
        ldy wcols               ; none: cut at the width
+       sty wlen
wn_adv  clc
        lda wsrc
        adc wlen
        sta wsrc
        bcc +
        inc wsrc+1
+       sec
        lda wrem
        sbc wlen
        sta wrem
-       lda wrem                ; spaces after the piece
        beq +
        ldy #0
        lda (wsrc),y
        cmp #' '
        bne +
        inw wsrc
        dec wrem
        bra -
+       rts

; ---- text views ---------------------------------------------------------------------------
; view_cols: gadget gi -> A = its columns (w - 17) / 8, 1-79. Uses A, X.
view_cols
        ldx gi
        sec
        lda g_wl,x
        sbc #17
        sta t0
        lda g_wh,x
        sbc #0
        bcc vc_one
        lsr
        ror t0
        lsr
        ror t0
        lsr
        ror t0
        lda t0
        beq vc_one
        cmp #80
        bcc +
        lda #79
+       rts
vc_one  lda #1
        rts

; rows_vis: gadget gi -> A = visible rows (h - 6) / 8, at least 1. Uses A, X.
rows_vis
        ldx gi
        lda g_h,x
        sec
        sbc #6
        bcc +
        lsr
        lsr
        lsr
        bne ++
+       lda #1
++      rts

; list_rows: LIST_ROWS for list gi: v0/v1 = total, v2 = first (rows past 127 dropped),
; v3 = n, fp = the strings. fp is moved past all of them. Uses everything but gi.
list_rows
        ldx gi
        ldy g_st,x
        lda #LROWS              ; rows kept: a list 64, a drop-down 128
        sta lr_max
        lda g_kind,x
        cmp #K_DROPDOWN
        bne +
        lda #DROWS
        sta lr_max
+       lda v1                  ; total, at most lr_max
        bne +
        lda v0
        cmp lr_max
        bcc ++
        beq ++
+       lda lr_max
++      cpy #$ff
        beq +
        sta st_count,y
+       lda v3
        beq lr_done
lr_row  ldy #0                  ; the string at fp
        lda (fp),y
        sta wlen
        clc
        lda fp
        adc #1
        sta wpiece
        lda fp+1
        adc #0
        sta wpiece+1
        sec                     ; fp past it
        lda fp
        adc wlen
        sta fp
        bcc +
        inc fp+1
+       lda wlen                ; rows of 63 at most
        cmp #64
        bcc +
        lda #63
        sta wlen
+       ldx gi
        ldy g_st,x
        cpy #$ff
        beq +
        lda v2
        cmp lr_max
        bcs +                   ; rows past the store: not kept
        phy
        plx
        lda v2
        jsr st_put
        lda v2                  ; this row changed (for the cheap redraw)
        tax
        jsr rows_chg
+       inc v2
        dec v3
        bne lr_row
lr_done jsr rv_info             ; the top row kept in range (the total may have shrunk)
        jsr rv_setscr
        ldx gi
        jmp dirty2
lr_max  !byte 0
