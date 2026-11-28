; -----------------------------------------------------------------------------
; Font: 128 glyphs indexed by ASCII code at FONT. Printable characters come from the
; C65's own character ROM (the lower-case set at $2D800, screen-code order), copied
; once at start; the few ASCII characters the ROM set lacks, and the GUI symbols in
; codes 1-7, are drawn here.
; -----------------------------------------------------------------------------

; GUI symbols (ASCII control codes 1-7)
G_CHECK = 1
G_CLOSE = 2
G_UP    = 3
G_DOWN  = 4
G_DOT   = 5
G_LEFT  = 6
G_RIGHT = 7

; font_init: build FONT. Interrupts must be off. Maps the upper blocks 4 ($8000-$9FFF)
; to $2C000 for the copy and unmaps everything afterwards. Uses A, X, Y, Z (Z = 0 after).
font_init
        lda #0
        tax
        ldy #$40                ; upper offset $24000: $8000 -> $2C000, $9800 -> $2D800
        ldz #$12                ; map block 4, upper offset bits 19-16 = 2
        map
        eom
        lda #<FONT
        sta ptr
        lda #>FONT
        sta ptr+1
        ldx #0                  ; X = ASCII code
fi_code lda asciitab,x
        bmi fi_own
        sta ptr2                ; ROM glyph: $9800 + screen code * 8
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
        adc #$98
        sta ptr2+1
        bra fi_copy
fi_own  and #$7f                ; own glyph n: own_glyphs + n * 8
        asl
        asl
        asl
        clc
        adc #<own_glyphs
        sta ptr2
        lda #>own_glyphs
        adc #0
        sta ptr2+1
fi_copy ldy #0
-       lda (ptr2),y
        sta (ptr),y
        iny
        cpy #8
        bne -
        clc
        lda ptr
        adc #8
        sta ptr
        bcc +
        inc ptr+1
+       inx
        bpl fi_code
        lda #0                  ; unmap
        tax
        tay
        taz
        map
        eom
        rts

; ASCII code -> ROM screen code (lower-case set), or $80 + own glyph number
asciitab
        !byte $80, $81, $82, $83, $84, $85, $86, $87     ; 0-7: blank, GUI symbols
        !fill 24, $80                                    ; 8-31: blank
        !for c, 32, 63 { !byte c }                       ; space ... ?
        !byte 0                                          ; @
        !for c, 65, 90 { !byte c }                       ; A-Z
        !byte 27, $88, 29, $89, $8a                      ; [ \ ] ^ _
        !byte $8b                                        ; `
        !for c, 1, 26 { !byte c }                        ; a-z
        !byte $8c, $8d, $8e, $8f, $90                    ; { | } ~ DEL (block)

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
