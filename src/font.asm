; -----------------------------------------------------------------------------
; Font: 128 glyphs indexed by ASCII code at FONT. Printable characters come from the
; C65's own character ROM (the lower-case set at $2D800, screen-code order), copied
; once at start; the few ASCII characters the ROM set lacks, the server's status dots
; (codes 1 and 2) and the GUI symbols (codes 24-30) are drawn here. Codes 3-8 and 16 are
; the server's text marks (links, bold, buttons): draw_text takes them out before drawing.
; -----------------------------------------------------------------------------

; GUI symbols (control codes 24-30, outside the server's marks)
G_CHECK = 24                    ; check mark (ticked box)
G_CLOSE = 25                    ; close box of a window
G_UP    = 26                    ; scroll bar arrow up
G_DOWN  = 27                    ; scroll bar arrow down
G_DOT   = 28                    ; round dot (radio button)
G_LEFT  = 29                    ; arrow left
G_RIGHT = 30                    ; arrow right

; font_init: build FONT. Interrupts must be off. Maps the upper blocks 4 ($8000-$9FFF)
; to $2C000 for the copy and unmaps everything afterwards. Uses A, X, Y, Z (Z = 0 after).
font_init
        lda #0                  ; A = X = 0 for the map's low offsets
        tax
        ldy #$40                ; upper offset $24000: $8000 -> $2C000, $9800 -> $2D800
        ldz #$12                ; map block 4, upper offset bits 19-16 = 2
        map                     ; apply the mapping
        eom                     ; end of the map sequence
        lda #<FONT              ; ptr = FONT, the destination
        sta ptr
        lda #>FONT
        sta ptr+1
        ldx #0                  ; X = ASCII code
fi_code lda asciitab,x          ; the glyph source for this code
        bmi fi_own              ; bit 7 set: one of our own glyphs
        sta ptr2                ; ROM glyph: $9800 + screen code * 8
        lda #0                  ; high byte of screen code * 8 starts at 0
        sta ptr2+1
        asl ptr2                ; ptr2 = screen code * 8 (three shifts)
        rol ptr2+1
        asl ptr2
        rol ptr2+1
        asl ptr2
        rol ptr2+1
        clc                     ; add the ROM base $9800
        lda ptr2+1
        adc #$98
        sta ptr2+1
        bra fi_copy             ; copy it
fi_own  and #$7f                ; own glyph n: own_glyphs + n * 8
        asl                     ; times 8
        asl
        asl
        clc                     ; add the table's base
        adc #<own_glyphs
        sta ptr2
        lda #>own_glyphs
        adc #0
        sta ptr2+1
fi_copy ldy #0                  ; copy the 8 bytes of one glyph
-       lda (ptr2),y
        sta (ptr),y
        iny
        cpy #8
        bne -
        clc                     ; destination += 8
        lda ptr
        adc #8
        sta ptr
        bcc +
        inc ptr+1
+       inx                     ; next code, all 128 (bit 7 ends the loop)
        bpl fi_code
        lda #0                  ; unmap
        tax
        tay
        taz
        map                     ; apply the unmap
        eom
        rts                     ; return, Z = 0

; ASCII code -> ROM screen code (lower-case set), or $80 + own glyph number
asciitab
        !byte $80, $85, $91                              ; 0 blank, 1-2 status dots
        !fill 21, $80                                    ; 3-23: blank (3-8, 16: marks)
        !byte $81, $82, $83, $84, $85, $86, $87, $80     ; 24-30: GUI symbols, 31 blank
        !for c, 32, 63 { !byte c }                       ; space ... ?
        !byte 0                                          ; @
        !for c, 65, 90 { !byte c }                       ; A-Z
        !byte 27, $88, 29, $89, $8a                      ; [ \ ] ^ _
        !byte $8b                                        ; `
        !for c, 1, 26 { !byte c }                        ; a-z
        !byte $8c, $8d, $8e, $8f, $90                    ; { | } ~ DEL (block)

; own glyphs, 8 bytes each, top row first, bit 7 = leftmost pixel; numbered as in asciitab
own_glyphs
        !byte $00, $00, $00, $00, $00, $00, $00, $00     ; 0 blank
        !byte $00, $01, $03, $06, $cc, $78, $30, $00     ; 1 check mark
        !byte $00, $c6, $6c, $38, $38, $6c, $c6, $00     ; 2 close cross
        !byte $00, $10, $38, $7c, $fe, $00, $00, $00     ; 3 arrow up
        !byte $00, $00, $fe, $7c, $38, $10, $00, $00     ; 4 arrow down
        !byte $00, $3c, $7e, $7e, $7e, $3c, $00, $00     ; 5 dot
        !byte $08, $18, $38, $78, $38, $18, $08, $00     ; 6 arrow left
        !byte $20, $30, $38, $3c, $38, $30, $20, $00     ; 7 arrow right
        !byte $00, $c0, $60, $30, $18, $0c, $06, $00     ; 8 backslash
        !byte $18, $3c, $66, $00, $00, $00, $00, $00     ; 9 caret
        !byte $00, $00, $00, $00, $00, $00, $00, $ff     ; 10 underscore
        !byte $30, $18, $0c, $00, $00, $00, $00, $00     ; 11 backtick
        !byte $0e, $18, $18, $70, $18, $18, $0e, $00     ; 12 {
        !byte $18, $18, $18, $18, $18, $18, $18, $00     ; 13 |
        !byte $70, $18, $18, $0e, $18, $18, $70, $00     ; 14 }
        !byte $00, $00, $76, $dc, $00, $00, $00, $00     ; 15 ~
        !byte $ff, $ff, $ff, $ff, $ff, $ff, $ff, $ff     ; 16 block
        !byte $00, $3c, $42, $42, $42, $3c, $00, $00     ; 17 ring (away)
