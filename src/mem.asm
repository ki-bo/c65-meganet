; -----------------------------------------------------------------------------
; Memory layout, base-page variables and constants.
;
; Bank 0 (CPU view, B = $00 throughout):
;   $0000-$00FF  base page            $0100-$01FF  stack (8-bit, E = 1)
;   $0200-$03FF  row table (rowtab)   $0400-$07FF  small buffers
;   $0800-$0BFF  font, 128 glyphs of 8 bytes, indexed by ASCII code
;   $0C00-$0C7F  LBUF                 $0C80-$0DF9  rows gadgets' drawn state (rows.asm)
;   $0E00-$0E7F  pointer sprites      $0F00-$0F05  debug mailbox
;   $0F06-$0FC2  rows gadgets' changes and thumbs
;   $0FF8-$0FFF  sprite pointers (matrix $0800, H640)
;   $1000-$1FFF  UART receive ring (4 KB)
;   $2001-$7FFF  program
;   $8000-$BFFF  bitplane window: unmapped = plane 0 ($08000), mapped = plane 1 ($18000)
;   $C000-$CFFF  window and gadget tables
;   $D000-$DFFF  I/O
;   $E000-$FF7F  gadget text buffers (63 x 128 bytes)
; Bank 1: $18000-$1BE7F plane 1; the rest is free for steps 2 and 3.
;
; Screen: 640x200, two bitplanes, byte layout of the VIC bitmap: the byte of pixel
; (x, y) is at $8000 + (y >> 3) * 640 + (x & $FFF8) + (y & 7), bit 7 = leftmost pixel.
; Colour = plane1 * 2 + plane0.
; -----------------------------------------------------------------------------

; colours (palette entries 0-3)
C_BLACK = 0
C_WHITE = 1
C_GREY  = 2
C_NAVY  = 3

SCR_W   = 640
SCR_H   = 200

PLANE   = $8000                 ; CPU window of the planes
ROWTAB_L = $0200                ; row y: low byte of the address of its first byte
ROWTAB_H = $0300
FONT    = $0800
SPR_DATA = $0e00                ; sprite 0 (white fill) at $0E00, sprite 1 (black outline) $0E40
SPR_PTRS = $0ff8
RXRING  = $1000                 ; 4 KB, $1000-$1FFF
RXRING_END = $2000
GTEXT   = $e000                 ; gadget text buffers: gadget n at GTEXT + n * 128 (length byte + text)

; ---- base page --------------------------------------------------------------
; drawing
ptr     = $02                   ; word: plane byte pointer
ptr2    = $04                   ; word: second pointer (glyph)
sptr    = $06                   ; word: string pointer
rx      = $08                   ; word: rectangle x
ry      = $0a                   ; rectangle y
rw      = $0b                   ; word: rectangle width
rh      = $0d                   ; rectangle height
colour  = $0e                   ; fill colour
gx0     = $10                   ; word: clipped rectangle x0 (inclusive)
gx1     = $12                   ; word: x1 (exclusive)
gy0     = $14                   ; y0 (inclusive)
gy1     = $15                   ; y1 (exclusive)
clip_x0 = $16                   ; word: clip rectangle
clip_x1 = $18                   ; word (exclusive)
clip_y0 = $1a
clip_y1 = $1b                   ; (exclusive)
cbc0    = $1c                   ; clip: first and last byte column, their masks
cbc1    = $1d
cm0     = $1e
cm1     = $1f
tx      = $20                   ; word: text x
ty      = $22                   ; text y
tlen    = $23                   ; text length
fgc     = $24                   ; text colours
bgc     = $25
tflags  = $26                   ; bit 0 bold, bit 1 stars, bit 2 styles in mk_a (gfx.asm)
pval    = $27                   ; plane value of the fill ($00/$FF)
pmF     = $28                   ; text: plane value of the foreground
pmD     = $29                   ; text: foreground XOR background
bc      = $2a                   ; byte column
bc1     = $2b
m0      = $2c                   ; masks
m1      = $2d
rows    = $2e
plane   = $2f
t0      = $30                   ; scratch t0-t7
t1      = $31
t2      = $32
t3      = $33
t4      = $34
t5      = $35
t6      = $36
t7      = $37
tchar   = $38                   ; text: index of the character drawn
gsh     = $39                   ; text: shift (x & 7)
gy      = $3a                   ; text: row
tattr   = $3b                   ; text: the style of the cell being built (bit 0 bold, 1 link, 2 button)
; GUI
gi      = $40                   ; current gadget index
wi      = $41                   ; current window slot
ax      = $42                   ; word: absolute x of the current gadget's client area origin
ay      = $44
gptr    = $45                   ; word: current gadget's text buffer
u0      = $47                   ; GUI scratch u0-u7
u1      = $48
u2      = $49
u3      = $4a
u4      = $4b
u5      = $4c
u6      = $4d
u7      = $4e
; IRQ (only the IRQ handler touches these)
irq_rxh = $50                   ; word: receive ring head (next byte written)
irq_t0  = $52
irq_t1  = $53
irq_t2  = $54
; main side of the ring
rxt     = $56                   ; word: receive ring tail (next byte read)
mptr    = $58                   ; word: modem/protocol scratch pointer
frames  = $5a                   ; word: frame counter (raster interrupt, 50 or 60 a second)
rx_count = $5c                  ; word: bytes received online
m_skiplf = $5e                  ; bit 0: skip one LF (after CONNECT)
; stores, wrapping, frames
stp     = $60                   ; word: pointer into a mapped store
wsrc    = $62                   ; word: wrap: the rest of the text
wrem    = $64                   ; wrap: characters left
wcols   = $65                   ; wrap: columns
wlen    = $66                   ; wrap: length of the piece
wpiece  = $6a                   ; word: wrap: start of the piece
fp      = $6c                   ; word: frame read pointer
v0      = $70                   ; scratch v0-v7 (rows gadgets, menus, messages)
v1      = $71
v2      = $72
v3      = $73
v4      = $74
v5      = $75
v6      = $76
v7      = $77
dfs     = $78                   ; deframer state
dlen    = $79                   ; word: payload bytes still to come
dtype   = $7b                   ; frame type
dskip   = $7c                   ; 1: frame skipped
dwp     = $7d                   ; word: deframer write pointer (2 bytes: $7d-$7e)

LBUF    = $0c00                 ; a line copied out of a store (length-prefixed, 128 bytes)
FBUF    = $c800                 ; one received frame's payload, 2 KB
FBUF_MAX = $0800

; sizes the work buffers (main.asm) depend on
NSTORE  = 11                    ; number of stores (4 KB each)
RG_SZ   = 20                    ; ring record size (see ring.asm)
GH_MAX  = 4                     ; ghosts kept
