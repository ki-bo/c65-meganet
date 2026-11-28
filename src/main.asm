; -----------------------------------------------------------------------------
; C65 MegaNet chat client: start-up and main loop.
; Copyright (C) 2026 Robert Steffens. GPL-3.0-or-later; see LICENSE.
; Build: acme -f cbm -l build/meganet.sym -r build/meganet.lst -o build/meganet.prg src/main.asm
; Started from BASIC (RUN); takes the machine over: ROM banked out, own interrupts,
; 640x200 bitplanes. Conventions: B = $00 and Z = 0 throughout the main program.
; -----------------------------------------------------------------------------
!cpu 4502
!source "src/mem.asm"

; length-prefixed strings
!macro pstr .t {
        !byte .e - * - 1
        !text .t
.e
}
!macro pstr_cr .t {
        !byte .e - * - 1
        !text .t
        !byte 13
.e
}

; BASIC line "10 BANK 0 : SYS 8214" (BANK 0 first, so SYS runs with the bank 0 set-up)
ENTRY = $2016
* = $2001
        !word bas_l2
        !word 10
        !byte $fe, $02, '0', 0  ; BANK 0
bas_l2  !word bas_end
        !word 20
        !byte $9e               ; SYS
        !text "8214"
        !byte 0
bas_end !word 0
!if * > ENTRY { !error "BASIC stub overlaps ENTRY" }
        !fill ENTRY - *, 0

entry
        sei
        cld
        see                     ; 8-bit stack in page 1
        ldy #$01
        tys
        ldx #$ff
        txs
        lda #0                  ; base-page variables start at 0
        ldx #$7d
-       sta $02,x
        dex
        bpl -
        ldx #5                  ; the debug mailbox off (it keeps its bytes across a reset)
-       sta DBG,x
        dex
        bpl -
        lda #$7f                ; CIA interrupts off
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #$a5                ; VIC-III registers on
        sta $d02f
        lda #$96
        sta $d02f
        lda #0                  ; no MAP, base page 0
        tax
        tay
        taz
        map
        eom
        tab
        lda #$07
        sta $00
        lda #$35                ; RAM everywhere, I/O at $D000
        sta $01
        lda #0
        sta $d030               ; no ROM banking
        sta $d01a
        lda #$0f
        sta $d019
        lda #<nmi_entry         ; vectors
        sta $fffa
        lda #>nmi_entry
        sta $fffb
        lda #<entry
        sta $fffc
        lda #>entry
        sta $fffd
        lda #<irq_entry
        sta $fffe
        lda #>irq_entry
        sta $ffff
        jsr font_init           ; (this code lies below $8000: the copy maps $8000-$9FFF)
        jsr init_rowtab
        jsr gui_init
        jsr clip_full
        ; screen: 640x200, bitplanes 0 ($08000) and 1 ($18000), FAST
        lda #$1b
        sta $d011
        lda #$c8
        sta $d016
        lda #$20                ; matrix $0800: sprite pointers at $0FF8
        sta $d018
        lda #$03
        sta $d032
        lda #$88
        sta $d033
        sta $d034
        lda #0
        sta $d03b               ; no complement
        sta $d020
        sta $d021
        ldx #3                  ; palette 0-3, in RAM ($D030 PAL)
-       lda pal_r,x
        sta $d100,x
        lda pal_g,x
        sta $d200,x
        lda pal_b,x
        sta $d300,x
        dex
        bpl -
        lda #$04
        sta $d030
        lda #$d0                ; H640, FAST, BPM
        sta $d031
        ; pointer sprites: 0 white fill over 1 black outline
        ldx #127
-       lda spr_img,x
        sta SPR_DATA,x
        dex
        bpl -
        lda #SPR_DATA / 64
        sta SPR_PTRS
        lda #SPR_DATA / 64 + 1
        sta SPR_PTRS+1
        lda #C_WHITE
        sta $d027
        lda #C_BLACK
        sta $d028
        lda #0
        sta $d01c
        sta $d017
        sta $d01d
        sta $d01b
        lda #$03
        sta $d015
        ; keyboard and mouse port
        lda #$ff
        sta $dc02
        lda #0
        sta $dc03
        lda mouse_sel
        sta $dc00
        jsr uart_init
        jsr rec_probe           ; the RAM expansion, before any text view takes a ring
        ; raster interrupt below the picture
        lda #252
        sta $d012
        lda #$1b
        sta $d011
        lda #$01
        sta $d01a
        lda #$0f
        sta $d019
        jsr redraw_all
        jsr connect_open
        cli
        jsr modem_init          ; ATZ, then the modem's phone book

main_loop
        jsr modem_poll
        jsr key_get
        bcc +
        pha
        jsr menu_key
        pla
        bcs +
        jsr gui_key
+       jsr gui_mouse
        jsr sb_tick             ; a held scroll arrow repeats, a held thumb follows
        jsr menu_hover
        jsr toast_tick
        jsr app_tick
        lda rxt                 ; nothing waiting in the ring: draw what changed
        cmp irq_rxh
        bne +
        lda rxt+1
        cmp irq_rxh+1
        bne +
        jsr flush_dirty
        bra main_loop
+       lda frames              ; or at least every 16 frames
        and #$0f
        bne main_loop
        jsr flush_dirty
        bra main_loop

; palette: black, white, grey, navy (4-bit components)
pal_r   !byte 0, 15, 12, 0
pal_g   !byte 0, 15, 12, 0
pal_b   !byte 0, 15, 12, 8

; pointer: sprite 0 = the white inside, sprite 1 = the whole arrow in black
spr_img
        !byte %00000000,0,0
        !byte %00000000,0,0
        !byte %01000000,0,0
        !byte %01100000,0,0
        !byte %01110000,0,0
        !byte %01111000,0,0
        !byte %01111100,0,0
        !byte %01100000,0,0
        !byte %01000000,0,0
        !fill 64 - 27, 0
        !byte %10000000,0,0
        !byte %11000000,0,0
        !byte %11100000,0,0
        !byte %11110000,0,0
        !byte %11111000,0,0
        !byte %11111100,0,0
        !byte %11111110,0,0
        !byte %11111111,0,0
        !byte %11110000,0,0
        !byte %11011000,0,0
        !byte %10011000,0,0
        !byte %00001100,0,0
        !byte %00001100,0,0
        !fill 64 - 39, 0

!source "src/gfx.asm"
!source "src/font.asm"
!source "src/irq.asm"
!source "src/uart.asm"
!source "src/modem.asm"
!source "src/gui.asm"
!source "src/app.asm"
!source "src/store.asm"
!source "src/net.asm"
!source "src/menu.asm"
!source "src/widgets.asm"
!source "src/rows.asm"
!source "src/ring.asm"

prg_end
!if prg_end > $8000 { !error "program reaches the plane window at $8000" }
