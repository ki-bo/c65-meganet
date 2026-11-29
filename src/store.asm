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

LROWS   = 64                    ; list box rows kept
DROWS   = 128                   ; drop-down rows kept
ELINES  = 32                    ; edit area lines kept

g_st    = $c680                 ; gadget -> store, $FF none
g_dirty = $c6c0                 ; gadget drawn again at the main loop's next quiet moment

st_rmax  !byte 0                ; row size limit used by st_put (31 or 63)

; st_map: A = store -> its 4 KB at $8000. Keeps X, Y; Z = 0 after.
st_map
        phx                     ; save X, Y
        phy
        ldz #$10                ; map block 4, offset bits 19-16 = 0
        cmp #8                  ; store 8 or higher?
        bcc +                   ; no: stores 0-7
        sbc #8                  ; s 8-10: offset $14000 + (s - 8) * $1000
        ldz #$11                ; map offset bits 19-16 = 1
        asl                     ; times $1000 = (s - 8) << 4 in the offset's high byte
        asl
        asl
        asl
        adc #$40                ; plus $40 ($14000)
        bra ++                  ; to the map
+       asl                     ; s 0-7: offset $8000 + s * $1000
        asl                     ; s * $10 = offset high byte
        asl
        asl
        adc #$80                ; plus $80 ($8000)
++      tay                     ; Y = offset bits 15-8 of the mapped block
        lda #0                  ; A = X = 0 for the low offsets
        tax
        map                     ; apply the mapping
        eom                     ; end of the map sequence
        ldz #0                  ; Z = 0 again (convention)
        ply                     ; restore Y, X
        plx
        rts

; st_mapx: map store X, or the one below it when st_row_ptr put the row there (st_sec). Keeps X, Y;
; Z = 0 after. Uses A.
st_mapx
        txa
        ldy st_sec
        beq +
        dec
+       jmp st_map
st_sec  !byte 0

; st_alloc: a store for gadget gi (g_st set, empty). Uses A, X.
st_alloc
        ldx #NSTORE-1           ; from the last store down
-       lda st_owner,x          ; owned by nobody?
        cmp #$ff
        beq +                   ; yes: take it
        dex                     ; next store
        bpl -
        ldx gi                  ; none free
        lda #$ff
        sta g_st,x
        rts
+       lda gi                  ; owner = gi
        sta st_owner,x
        lda #0                  ; empty
        sta st_count,x
        txa                     ; X = store number into A
        ldx gi
        sta g_st,x              ; g_st of the gadget = the store
        lda g_kind,x            ; a text view: an empty ring
        cmp #K_TEXTVIEW
        bne +                   ; not a text view: done
        lda g_st,x              ; X = the store
        tax
        jsr ring_init           ; set up its (empty) ring
+       rts

; st_free: free the store of gadget X (if it owns one). Keeps X. Uses A, Y.
st_free
        ldy g_st,x              ; Y = the gadget's store
        cpy #$ff                ; none: nothing to free
        beq +
        lda #$ff
        sta g_st,x              ; the gadget has none now
        txa                     ; A = gadget number
        cmp st_owner,y          ; the store's owner must be this gadget
        bne +
        lda #$ff                ; free it
        sta st_owner,y
        cpy #0                  ; a list's second store (rows 64-127, the one below) goes with it
        beq sf_kind
        txa
        cmp st_owner-1,y
        bne sf_kind
        lda #$ff
        sta st_owner-1,y
sf_kind lda g_kind,x            ; a text view gives back its expansion slot
        cmp #K_TEXTVIEW
        bne +                   ; not a text view: done
        phx                     ; keep X
        tya                     ; X = store number
        tax
        jsr ring_free           ; free the ring's expansion slot
        plx
+       rts

; st_row_ptr: store X, row A -> stp = its address in the mapped store. Uses A, Y.
st_row_ptr
        ldy st_owner,x          ; (keeps X)
        pha                     ; keep the row number
        lda #0
        sta st_sec              ; 1 = the row lies in the store below (a list's rows 64-127)
        lda g_kind,y            ; its kind: drop-down rows are 32 bytes, others 64
        cmp #K_DROPDOWN
        bne sr_64               ; list / edit area
        pla                     ; drop-down: $8000 + row * 32
        sta t0                  ; t0 = row
        lsr                     ; row / 8 = high byte part (row * 32 / 256)
        lsr
        lsr
        clc
        adc #$80                ; plus $80: $8000 base of the mapped store
        sta stp+1
        lda t0                  ; row & 7 ...
        and #7
        asl
        asl
        asl
        asl
        asl
        sta stp                 ; ... times 32 = low byte
        rts
sr_64   pla                     ; list, edit area: $8000 + row * 64
        cmp #64
        bcc +
        sbc #64                 ; rows 64-127 of a list: row - 64 in the store below
        ldy #1
        sty st_sec
+       sta t0                  ; t0 = row
        lsr                     ; row / 4
        lsr
        clc
        adc #$80                ; plus $80
        sta stp+1
        lda t0                  ; row & 3 ...
        and #3
        lsr
        ror
        ror                     ; ... times 64 = low byte
        sta stp
        rts

; st_get: store X, row/line A -> LBUF (length-prefixed). Uses A, Y.
st_get
        jsr st_row_ptr          ; stp = row address
        jsr st_mapx             ; map the store
        ldy #0
        lda (stp),y             ; the stored length
        cmp #80                 ; cap at 79 (LBUF holds 80)
        bcc +
        lda #79
+       sta LBUF                ; LBUF length byte
        tay                     ; Y = length, copy the text backwards
        beq +                   ; empty: nothing to copy
-       lda (stp),y
        sta LBUF,y              ; into LBUF
        dey
        bne -
+       lda #0
        jmp set_plane           ; unmap

; st_put: store X, row/line A <- the piece wpiece / wlen (cut to the row size). Uses A, Y.
st_put
        pha                     ; keep the row number
        ldy st_owner,x          ; Y = the gadget owning store X
        lda #31                 ; row size limit: drop-down 31
        sta st_rmax
        lda g_kind,y
        cmp #K_DROPDOWN         ; drop-down?
        beq +
        lda #63                 ; list / edit area: 63
        sta st_rmax
+       pla                     ; back to the row number
        jsr st_row_ptr          ; stp = row address
        jsr st_mapx             ; map the store
        ldy #0
        lda wlen                ; wlen = the piece's length
        cmp st_rmax             ; the row size of the store's kind
        bcc +                   ; fits: keep
        lda st_rmax             ; too long: cut to the row size
+       sta (stp),y             ; store the length byte
        tay                     ; Y = length
        beq +                   ; empty: no text
-       dey                     ; copy the text, last character first
        lda (wpiece),y
        iny
        sta (stp),y
        dey
        bne -
+       lda #0                  ; unmap (A = 0) and return
        jmp set_plane

; ---- word wrap ---------------------------------------------------------------------------
; wrap_next: the next piece of wsrc / wrem at wcols columns: wpiece / wlen; wsrc and
; wrem move past it and the spaces after it. Call while wrem > 0. Uses A, Y.
wrap_next
        lda wsrc                ; the piece starts at wsrc
        sta wpiece
        lda wsrc+1
        sta wpiece+1
        lda wrem                ; A = the characters left
        cmp wcols               ; fits in wcols?
        beq +
        bcs wn_cut              ; longer: find a cut
+       sta wlen                ; the rest fits
        bra wn_adv              ; the whole rest is the piece
wn_cut  ldy wcols               ; the last space at or before column wcols
-       lda (wsrc),y            ; scan back for a space
        cmp #' '
        beq +
        dey                     ; next column back
        bne -
        ldy wcols               ; none: cut at the width
+       sty wlen                ; the piece length
wn_adv  clc                     ; advance wsrc past the piece
        lda wsrc
        adc wlen
        sta wsrc
        bcc +
        inc wsrc+1
+       sec                     ; wrem -= wlen
        lda wrem
        sbc wlen
        sta wrem
-       lda wrem                ; spaces after the piece
        beq +                   ; nothing left
        ldy #0                  ; skip the spaces after the piece
        lda (wsrc),y
        cmp #' '
        bne +
        inw wsrc
        dec wrem                ; one less to do
        bra -
+       rts                     ; return

; ---- text views ---------------------------------------------------------------------------
; view_cols: gadget gi -> A = its columns (w - 17) / 8, 1-79. Uses A, X.
view_cols
        ldx gi                  ; the gadget's width in pixels (low, high)
        sec                     ; minus 17 (frame and scroll bar)
        lda g_wl,x
        sbc #17
        sta t0
        lda g_wh,x
        sbc #0
        bcc vc_one              ; too narrow: 1 column
        lsr                     ; divide by 8: 16-bit shift right 3 times
        ror t0
        lsr
        ror t0
        lsr
        ror t0
        lda t0                  ; columns = (w - 17) / 8
        beq vc_one
        cmp #80                 ; at most 79
        bcc +
        lda #79
+       rts
vc_one  lda #1                  ; too narrow: 1 column
        rts

; rows_vis: gadget gi -> A = visible rows (h - 6) / 8, at least 1. Uses A, X.
rows_vis
        ldx gi                  ; gadget's height
        lda g_h,x
        sec
        sbc #6                  ; minus 6 (frame)
        bcc +                   ; too small: 1 row
        lsr                     ; divide by 8
        lsr
        lsr
        bne ++                  ; not 0: done
+       lda #1                  ; at least 1
++      rts

; list_rows: LIST_ROWS for list gi: v0/v1 = total, v2 = first (rows past 127 dropped),
; v3 = n, fp = the strings. fp is moved past all of them. Uses everything but gi.
list_rows
        ldx gi                  ; X = gadget
        ldy g_st,x              ; Y = its store
        lda #LROWS              ; rows kept: a list 64, a drop-down 128
        sta lr_max              ; lr_max = rows kept
        lda g_kind,x
        cmp #K_DROPDOWN         ; a drop-down keeps more
        bne lr_list
        lda #DROWS
        sta lr_max
        bra +
lr_list jsr st_second           ; a list that owns a second store keeps 128 rows too
        bcc +
        lda #DROWS
        sta lr_max
+       lda v1                  ; total, at most lr_max
        bne +
        lda v0                  ; total low byte
        cmp lr_max              ; below the limit: keep it
        bcc ++                  ; exactly the limit: keep it
        beq ++
+       lda lr_max              ; use the limit
++      cpy #$ff                ; no store: nothing to remember
        beq +
        sta st_count,y          ; rows held by the store
+       lda v3                  ; n rows to take
        beq lr_done             ; none: done
lr_row  ldy #0                  ; the string at fp
        lda (fp),y              ; length byte of the string
        sta wlen
        clc                     ; piece = fp + 1, the text
        lda fp
        adc #1
        sta wpiece
        lda fp+1                ; carry into the high byte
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
+       ldx gi                  ; gadget again
        ldy g_st,x
        cpy #$ff
        beq +
        lda v2                  ; the row number v2
        cmp lr_max
        bcs +                   ; rows past the store: not kept
        phy
        plx
        lda v2
        jsr st_put
        lda v2                  ; this row changed (for the cheap redraw)
        tax
        jsr rows_chg
+       inc v2                  ; next row
        dec v3                  ; one less to do
        bne lr_row
lr_done jsr rv_info             ; the top row kept in range (the total may have shrunk)
        jsr rv_setscr
        ldx gi                  ; X = gadget
        jmp dirty2              ; redraw the gadget at the next chance and return
lr_max  !byte 0                 ; rows kept for the gadget being filled

; st_second: list gi (X = gi, Y = its store): C = 1 if it owns the store below its own, which holds its
; rows 64-127 (st_row_ptr / st_mapx). The list takes that store when it has to keep more than 64 rows
; (total v1:v0) and the store is free. Keeps X, Y. Uses A.
st_second
        cpy #$ff                ; no store
        beq ss_no
        cpy #0                  ; none below store 0
        beq ss_no
        lda st_owner-1,y        ; the store below: its owner
        cmp gi
        beq ss_yes              ; ours already
        cmp #$ff
        bne ss_no               ; somebody else's
        lda v1                  ; free: more than 64 rows to keep?
        bne +
        lda v0
        cmp #LROWS+1
        bcc ss_no
+       lda gi
        sta st_owner-1,y
ss_yes  sec
        rts
ss_no   clc
        rts
