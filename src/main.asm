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

; ---- start-up overlay ---------------------------------------------------------------------
; Everything that runs only once at start (the code below up to init_end, the font build, the
; palette and sprite images, the table set-up) lies at the start of the program and is dead after
; ent2 begins. Its space is reused as the program's work buffers (BUFS ... BUFS_END, below): ent2
; clears them before anything uses them. The code here must not use a buffer.
BUFS    = ENTRY
tx_buf  = BUFS                  ; the frame being built: u16 length, type, payload (256)
rg_tab  = tx_buf + 256          ; one ring record per store (RG_SZ * NSTORE)
sbuf    = rg_tab + RG_SZ * NSTORE ; string building, length-prefixed (64)
m_line  = sbuf + 64             ; length-prefixed result line, 80 characters at most (81)
m_host  = m_line + 81           ; length-prefixed "host:port" to dial (64)
ed_tmp  = m_host + 64           ; an edit area line's tail (64)
toast_txt = ed_tmp + 64         ; length-prefixed toast text (64)
r_stk   = toast_txt + 64        ; rectangle stack: 6 bytes a level, 8 levels (48)
clip_stk = r_stk + 48           ; clip stack: 6 bytes a level, 6 levels (36)
gh_r    = clip_stk + 36         ; ghost rectangles, 6 bytes each (GH_MAX * 6)
oc_c    = gh_r + GH_MAX * 6     ; occlusion: the outer clip (6)
oc_base = oc_c + 6              ; the whole rectangle
oc_o    = oc_base + 6           ; the rectangle taken away
oc_p    = oc_o + 6              ; a piece
oc_e    = oc_p + 6              ; a new piece
rf_need = oc_e + 6              ; one flag per screen row: 1 = draw it (32)
kbuf    = rf_need + 32          ; key buffer, ring of 16
zcol    = kbuf + 16             ; a blank character cell (the carry in of the first column) (8)
kmat    = zcol + 8              ; keyboard matrix, 1 = pressed (9)
kprev   = kmat + 9              ; the matrix of the previous scan (9)
st_count = kprev + 9            ; rows / lines held per store (NSTORE)
st_owner = st_count + NSTORE    ; store -> gadget, $FF free (NSTORE)
xk_own  = st_owner + NSTORE     ; expansion slot -> store, $FF free (4)
BUFS_END = xk_own + 4
BUFS_FF  = st_owner             ; from here the buffers start as $FF (st_owner ... BUFS_END)
MD_TAB  = $80                   ; the mouse step table lives in base page $80-$FF (md_init builds it)
md_tab  = MD_TAB

; entry: start-up after the BASIC SYS. Sets up the machine, the screen, the sprites, the keyboard and mouse
; port, the UART and the raster interrupt, then goes on at ent2. Never returns. Uses everything.
entry
        sei                     ; no interrupts until everything is set up
        cld
        see                     ; 8-bit stack in page 1
        ldy #$01
        tys                     ; stack page = $01
        ldx #$ff
        txs                     ; stack pointer to the top
        lda #0                  ; base-page variables start at 0
        ldx #$7d                ; clear $02-$7F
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
        lda $dc0d               ; read to clear any pending flags
        lda $dd0d
        lda #$a5                ; VIC-III registers on
        sta $d02f
        lda #$96
        sta $d02f               ; (the second key unlocks VIC-III)
        lda #0                  ; no MAP, base page 0
        tax
        tay
        taz                     ; Z = 0 for the whole program
        map
        eom
        tab                     ; B = 0
        lda #$07                ; CPU port: data direction register
        sta $00
        lda #$35                ; RAM everywhere, I/O at $D000
        sta $01
        lda #0
        sta $d030               ; no ROM banking
        sta $d01a               ; no raster interrupt yet
        lda #$0f
        sta $d019               ; clear pending VIC interrupt flags
        lda #<nmi_entry         ; vectors
        sta $fffa
        lda #>nmi_entry
        sta $fffb
        lda #<irq_entry
        sta $fffe
        lda #>irq_entry
        sta $ffff
        jsr font_init           ; (this code lies below $8000: the copy maps $8000-$9FFF)
        jsr init_rowtab         ; row address table
        jsr gui_init            ; empty window and gadget tables
        jsr clip_full           ; clip rectangle = the whole screen
        ; screen: 640x200, bitplanes 0 ($08000) and 1 ($18000), FAST
        lda #$1b
        sta $d011
        lda #$c8
        sta $d016
        lda #$20                ; matrix $0800: sprite pointers at $0FF8
        sta $d018
        lda #$03
        sta $d032               ; bitplane enable: planes 0 and 1
        lda #$88
        sta $d033               ; plane 0 at $08000, plane 1 at $18000 (bit-plane address registers)
        sta $d034
        lda #0
        sta $d03b               ; no complement
        sta $d020               ; border and background black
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
        ldx #127                ; two sprites of 64 bytes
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
        lda #0                  ; no multicolour, no expansion, sprites in front
        sta $d01c
        sta $d017
        sta $d01d
        sta $d01b
        lda #$03
        sta $d015               ; both pointer sprites on
        ; keyboard and mouse port
        lda #$ff                ; CIA-A port A: all outputs (keyboard columns, mouse port select)
        sta $dc02
        lda #0                  ; port B: all inputs (keyboard rows)
        sta $dc03
        lda mouse_sel
        sta $dc00               ; select the mouse port
        jsr uart_init
        jsr rec_probe           ; the RAM expansion, before any text view takes a ring
        jsr md_init             ; the mouse step table
        ; raster interrupt below the picture (the interrupt itself starts with cli in ent2)
        lda #252
        sta $d012
        lda #$1b
        sta $d011               ; (bit 8 of the raster compare = 0)
        lda #$01
        sta $d01a               ; raster interrupt on
        lda #$0f
        sta $d019
        jmp ent2

; md_init: md_tab (page $80) = movement for a raw POT difference d = 0..127 (mod 128): d < 64: d >> 1;
; otherwise v = d | $C1 (bit 0 forced, sign bits set): $FF (d = -2, -1) no movement, else v >> 1 with
; the sign kept. Uses A, X.
md_init
        ldx #127
-       txa
        cmp #64
        bcc +                   ; d < 64: d >> 1
        ora #$c1
        cmp #$ff
        bne ++
        lda #0                  ; no movement
        bra md_st
++      sec                     ; (v >> 1) | $80
        ror
        bra md_st
+       lsr
md_st   sta md_tab,x
        dex
        bpl -
        rts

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

; the font build and the other one-time set-up routines
!source "src/font.asm"
!source "src/init.asm"
init_end
!if init_end - ENTRY < BUFS_END - BUFS { !error "the work buffers do not fit into the start-up overlay: ", BUFS_END - BUFS, " bytes against ", init_end - ENTRY }

; ent2: the permanent part of the start-up (the overlay above is dead from here): clears the work
; buffers, then draws the first screen, opens the connect window and runs the main loop.
ent2
        lda #<BUFS              ; clear BUFS ... BUFS_END (sptr = pointer)
        sta sptr
        lda #>BUFS
        sta sptr+1
        lda #0
        ldx #>(BUFS_END - BUFS) ; whole pages first
        beq +
-       ldy #0
--      sta (sptr),y
        iny
        bne --
        inc sptr+1
        dex
        bne -
+       ldy #<(BUFS_END - BUFS) ; then the rest, last byte first
        beq +
-       dey
        sta (sptr),y
        bne -
+
        lda #$ff                ; the buffers that start as $FF
        ldx #BUFS_END - BUFS_FF - 1
-       sta BUFS_FF,x
        dex
        bpl -
        jsr redraw_all
        jsr connect_open        ; the connect window
        cli                     ; interrupts on
        jsr modem_init          ; ATZ, then the modem's phone book

; main_loop: poll the modem, handle the key, then the mouse, then the periodic ticks; redraw dirty
; windows when the receive ring is empty (or every 16 frames while data keeps coming).
main_loop
        jsr modem_poll          ; bytes from the UART
        jsr key_get
        bcc +                   ; no key
        pha
        jsr menu_key            ; the menu bar sees the key first
        pla
        bcs +                   ; C = 1: the menu used it
        jsr gui_key
+       jsr gui_mouse
        jsr sb_tick             ; a held scroll arrow repeats, a held thumb follows
        jsr menu_hover
        jsr toast_tick
        jsr app_tick
        lda rxt                 ; nothing waiting in the ring: draw what changed
        cmp irq_rxh
        bne +                   ; ring not empty
        lda rxt+1
        cmp irq_rxh+1
        bne +
        jsr flush_dirty         ; ring empty: draw what changed
        bra main_loop
+       lda frames              ; or at least every 16 frames
        and #$0f
        bne main_loop
        jsr flush_dirty
        bra main_loop

; the other modules, in this order (the plane window must stay above the program end)
!source "src/gfx.asm"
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

; ---- the tables at $C000-$C7FF: each ends at or before the next one starts ----------------
!macro tab_end .end, .next {
        !if .end > .next { !error "table overlap: one ends at ", .end, ", the next starts at ", .next }
}
+tab_end w_used + WMAX, w_id
+tab_end w_id + WMAX, w_xl
+tab_end w_xl + WMAX, w_xh
+tab_end w_xh + WMAX, w_y
+tab_end w_y + WMAX, w_wl
+tab_end w_wl + WMAX, w_wh
+tab_end w_wh + WMAX, w_h
+tab_end w_h + WMAX, w_fl
+tab_end w_fl + WMAX, w_done
+tab_end w_done + WMAX, zlist
+tab_end zlist + WMAX, zcount
+tab_end zcount + 1, w_pend
+tab_end w_pend + WMAX, oc_a
+tab_end oc_a + OCN * 6, w_title
+tab_end oc_b + OCN * 6, $0f00
+tab_end w_title + WMAX * 64, g_win
+tab_end g_win + GMAX, g_id
+tab_end g_id + GMAX, g_kind
+tab_end g_kind + GMAX, g_xl
+tab_end g_xl + GMAX, g_xh
+tab_end g_xh + GMAX, g_y
+tab_end g_y + GMAX, g_wl
+tab_end g_wl + GMAX, g_wh
+tab_end g_wh + GMAX, g_h
+tab_end g_h + GMAX, g_fl
+tab_end g_fl + GMAX, g_vl
+tab_end g_vl + GMAX, g_vh
+tab_end g_vh + GMAX, g_scr
+tab_end g_scr + GMAX, g_car
+tab_end g_car + GMAX, g_st
+tab_end g_st + GMAX, g_dirty
+tab_end g_dirty + GMAX, mn_id
+tab_end mn_id + MMAX, mn_par
+tab_end mn_par + MMAX, mn_xl
+tab_end mn_xl + MMAX, mn_xh
+tab_end mn_xh + MMAX, mn_w
+tab_end mn_w + MMAX, FBUF
+tab_end FBUF + FBUF_MAX, $d000
+tab_end MLAB + MMAX * 24, FONT
+tab_end GTEXT + GMAX * 128, $ff80
; the rows gadgets' drawn state in bank 0 (rows.asm)
+tab_end g_scrh + GMAX, g_dok
+tab_end g_dok + GMAX, g_dtl
+tab_end g_dtl + GMAX, g_dth
+tab_end g_dth + GMAX, g_dn
+tab_end g_dn + GMAX, g_dsel
+tab_end g_dsel + GMAX, $0e00
+tab_end g_c0 + GMAX, g_c1
+tab_end g_c1 + GMAX, g_dtb
+tab_end g_dtb + GMAX, $0ff8
