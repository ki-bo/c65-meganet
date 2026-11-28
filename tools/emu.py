#!/usr/bin/env python3
"""Desk check for the client: runs build/meganet.prg on a rough C65 model and writes screenshots.

A debugging aid for the program's own logic only (no evidence about the machine): the 65CE02 instructions from
a 65CE02 reference model (semantic_sweep.py, class Ref, in the folder $C65_REF_TOOLS/ce02), MAP, a 640x200 two-plane
bitplane picture, the raster interrupt, the CIA-A keyboard matrix, 1351 POT values, the UART with a fake Hayes
modem that dials TCP (127.0.0.1 only) with the bytes timed at 19200 baud.

Usage: emu.py [--rom ROM] [--out DIR] script...
The C65 ROM (911119) is not part of this repository: --rom FILE or $C65_ROM.
Environment: EMU_REC=0 runs without the RAM expansion ($D0A0 reads $FF, $40xxxx mirrors bank 0/1);
EMU_PROF=LABEL counts the cycles spent inside the routine at LABEL (shown by idle and stats);
EMU_TRACE=LABEL,... prints a line at each pass of these labels;
EMU_BOOK=0 gives a modem without a phone book (AT&Z commands answer ERROR);
EMU_GUARD=C700-C800 (the default; 0 = off) reports CPU or DMA writes there from outside menu.asm, and
any DMA or DAT write below line 199 of the picture; at each pass of main_loop the clip and rectangle
stacks must be empty and the clip inside the screen (CHECK lines).
script steps (run in order):
  frames:N            run N frames
  shot:NAME           write DIR/NAME.png
  type:TEXT           type TEXT (\\r = RETURN, \\t = TAB, \\e = ESC, \\b = DEL)
  poke:HEX,V,V...     bank-0 bytes (decimal or 0x..)
  hold:NAME,N         a key held N frames
  key:NAME            one key: RET TAB ESC DEL UP DOWN LEFT RIGHT HOME F1 ...; with modifiers
                      joined by '+': CTRL+UP (a page up), LSHIFT+HOME
  idle:MAX            run frames until the server is quiet, the receive ring empty and nothing
                      waits to be drawn (at most MAX frames); print the frames, cycles and DMA work
  sh:COMMAND          start COMMAND in the background (e.g. tools/probe.py as a second user)
  colours:X0,Y0,X1,Y1 count the pixels of each colour in the rectangle (x1, y1 exclusive)
  touch:PATH          create the file PATH (a trigger for probe.py's waitfile step)
  rxhold:1 / rxhold:0 hold the server's bytes back / let them come (several replies in one burst)
  waitrx:MAX          run frames until the server sends something (at most MAX frames)
  pokesym:LABEL,V     a byte at a label of build/meganet.sym
  stats               print the frames, cycles and DMA work since the last stats/idle
  mouse:X,Y           move the pointer to (X, Y) (640x200)
  click / rclick      left / right button press and release
  peek:LABEL[,N]      print N bytes at a label of build/meganet.sym
"""
import os, select, socket, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
if not os.environ.get('C65_REF_TOOLS'):
    sys.exit('emu.py: set C65_REF_TOOLS to the folder that holds ce02/semantic_sweep.py')
sys.path.insert(0, os.path.join(os.environ['C65_REF_TOOLS'], 'ce02'))
from semantic_sweep import Ref, OPS  # noqa: E402

CYC_LINE = 227                      # FAST cycles a raster line (rough)
LINES = 312
CYC_BYTE = 3546895 // 1920          # 19200 baud 8N1

# key name -> (column, row) of the C65 matrix
WATCH = int(os.environ.get('EMU_WATCH', '-1'), 16)
_g = os.environ.get('EMU_GUARD', 'C700-C800')
GUARD = (0, 0) if _g == '0' else tuple(int(x, 16) for x in _g.split('-'))
MATRIX = {}
_rows = [
    ['DEL', 'RET', 'RIGHT', 'F7', 'F1', 'F3', 'F5', 'DOWN'],
    ['3', 'w', 'a', '4', 'z', 's', 'e', 'LSHIFT'],
    ['5', 'r', 'd', '6', 'c', 'f', 't', 'x'],
    ['7', 'y', 'g', '8', 'b', 'h', 'u', 'v'],
    ['9', 'i', 'j', '0', 'm', 'k', 'o', 'n'],
    ['+', 'p', 'l', '-', '.', ':', '@', ','],
    ['POUND', '*', ';', 'HOME', 'RSHIFT', '=', '^', '/'],
    ['1', '_', 'CTRL', '2', ' ', 'CBM', 'q', 'ESC0'],
    ['NOSCRL', 'TAB', 'ALT', 'HELP', 'F9', 'F11', 'F13', 'ESC'],
]
for c, col in enumerate(_rows):
    for r, k in enumerate(col):
        MATRIX[k] = (c, r)
SHIFTED = {'!': '1', '"': '2', '#': '3', '$': '4', '%': '5', '&': '6', "'": '7', '(': '8', ')': '9',
           '[': ':', ']': ';', '<': ',', '>': '.', '?': '/', '{': '+', '}': '-', '|': 'POUND', '~': '^'}


class Mem:
    def __init__(self, emu): self.e = emu
    def __getitem__(self, a): return self.e.read(a)


class Emu:
    def __init__(self, prg, rom):
        self.ram = bytearray(0x20000)
        self.rom = bytearray(open(rom, 'rb').read())[:0x20000]
        data = open(prg, 'rb').read()
        load = data[0] | data[1] << 8
        self.ram[load:load + len(data) - 2] = data[2:]
        self.a = self.x = self.y = self.z = self.b = 0
        self.sp, self.p = 0x01FF, 0x24
        self.pc = 0x2016
        self.lo_off = self.hi_off = self.map_en = 0
        self.inhibit = False
        self.vic = bytearray(0x80)
        self.pal = [[0, 0, 0] for _ in range(256)]
        self.d019 = 0
        self.cyc = 0
        self.line = 0
        self.dc00 = 0xFF
        self.dc02 = 0
        self.pe = 0xFF
        self.pddr = 0
        self.keys = set()
        self.btn = 0
        self.pot = [0x40, 0x40]
        self.mouse_target = None
        self.mx, self.my = 320, 100   # where the program should think the pointer is
        self.rxq = bytearray()
        self.rx_next = 0
        self.rx_full = None
        self.rx_hold = False                # rxhold:1 holds the server's bytes back (a burst after rxhold:0)
        self.urien = 0
        self.d701 = self.d702 = 0
        self.dma_bytes = 0
        self.dma_jobs = 0
        self.prof_at = self.prof_sp = None
        self.trace = {}
        self.prof_cyc = self.prof_calls = self.prof_c0 = 0
        self.rec = bytearray(0x100000) if os.environ.get('EMU_REC', '1') != '0' else None
        self.d0a0 = 0
        self.modem = Modem(self)
        self.mem = Mem(self)
        self.sym = {}
        self.guard_ok = self.guard_end = 0
        self.chk_at, self.chk_sp, self.chk_last = None, (0, 0), None
        self.guard_seen = {}
        self.rowlog = None; self.rows_rec = []; self.shadow = {}; self.empty_at = []; self.dma_who = 'DMA'

    # EMU_ROWLOG=x0,x1,y0,y1: every write (CPU, DAT, DMA fill or copy) into plane 0 inside that pixel
    # rectangle is recorded; the step rowlog: prints the order per pixel row and clears the record
    def rlog(self, who, off, v):
        r = self.rowlog
        if r and 0 <= off < 16000:
            y = (off // 640) * 8 + off % 8; col = (off % 640) // 8
            if r[0] <= col * 8 + 7 and col * 8 < r[1] and r[2] <= y < r[3]:
                self.rows_rec.append((self.cyc, who, y, col, v))
                self.shadow[(y, col)] = v           # the row as it will stand after this write
                cols = range(r[0] // 8, (r[1] + 7) // 8)
                if all(self.shadow.get((y, c), self.ram[0x8000 + (y >> 3) * 640 + c * 8 + (y & 7)]) == 0xFF for c in cols):
                    self.empty_at.append((y, who))   # nothing but the plain background in the row's logged bytes

    # memory
    def phys(self, a):
        blk = a >> 13
        if self.map_en & (1 << blk):
            off = self.hi_off if blk >= 4 else self.lo_off
            return ((((a >> 8) + off) & 0xFFF) << 8) | (a & 0xFF), True
        return a, False

    def read(self, a):
        a &= 0xFFFF
        p, m = self.phys(a)
        if not m and 0xD000 <= a < 0xE000:
            return self.io_read(a)
        if p < 0x20000:
            return self.ram[p]
        if p < 0x40000:
            return self.rom[p - 0x20000]
        return 0xFF

    def write(self, a, v):
        a &= 0xFFFF
        p, m = self.phys(a)
        if not m and 0xD000 <= a < 0xE000:
            return self.io_write(a, v)
        if p < 0x20000:
            self.rlog('CPU', p - 0x8000, v)
            if p == WATCH: print('write $%05X = %02X at PC $%04X' % (p, v, self.pc))
            if GUARD[0] <= p < GUARD[1] and not self.guard_ok <= self.pc < self.guard_end:
                self.guard_hit('CPU', p, v)
            self.ram[p] = v

    def dat_addr(self, n):
        x = self.vic[0x3C] & 0x7F; y = self.vic[0x3D] | ((self.vic[0x3C] & 0x80) << 1)
        ptr = self.vic[0x33 + n]
        base = ((ptr >> 2) & 3) << 14       # 640: A15..A14 from bits 3..2
        return (0x10000 if n & 1 else 0) + base + (y >> 3) * 640 + x * 8 + (y & 7)

    def dma(self, la):
        while True:
            L = [self.ram[(la + i) & 0x1FFFF] for i in range(12)]
            cmd, cnt = L[0], L[1] | (L[2] << 8)
            src = L[3] | (L[4] << 8) | ((L[5] & 0x7F) << 16)
            dst = L[6] | (L[7] << 8) | ((L[8] & 0x7F) << 16)
            hi, mod, misc = L[9], L[10], L[11]
            op = cmd & 3
            dmode = (hi >> 2) & 3
            smode = hi & 3
            if dmode or (smode and op != 3):
                cols = L[1] or 256; rows = L[2] or 256
            else:
                cols = cnt or 0x10000; rows = 1
            def eff(p, m):
                if m != 3: return p
                xy = p & 0xFFFF
                y, x = xy >> 7, xy & 0x7F
                stride = 640 if misc & 8 else 320
                return (p & 0x7F0000) + ((misc >> 4) & 7) * 0x2000 + (y >> 3) * stride + x * 8 + (y & 7)
            def step(p, m, last, down):
                if m == 2: return p
                if m == 3:
                    v = mod if last else 1
                    return (p & 0x7F0000) | ((p - v if down else p + v) & 0xFFFF)
                v = (mod | (misc << 8)) if (m == 1 and last) else 1
                return p - v if down else p + v
            sdown, ddown = cmd & 0x10, cmd & 0x20
            shift = misc & 7 if (smode == 3 or dmode == 3) and op != 3 else 0   # barrel shifter (spec 4.7.)
            self.dma_who = 'FILL' if op == 3 else 'COPY'
            for r in range(rows):
                carry = 0                   # the first byte of each row shifts in zeros
                for c in range(cols):
                    last = c == cols - 1
                    da = eff(dst, dmode)
                    if dmode == 3 and (dst & 0xFFFF) >> 7 >= 200:   # an XY write below the screen
                        self.guard_hit('DMA XY line %d' % ((dst & 0xFFFF) >> 7), da, 0)
                    if op == 3: v = src & 0xFF
                    elif op == 0:
                        v = self.dget(eff(src, smode))
                        if shift:           # a counting-up source shifts right, a counting-down one left
                            if sdown: v, carry = ((v << shift) & 0xFF) | carry, v >> (8 - shift)
                            else: v, carry = (v >> shift) | carry, (v << (8 - shift)) & 0xFF
                    else: raise Exception('dma op %d not modelled' % op)
                    self.dput(da, v)
                    dst = step(dst, dmode, last, ddown)
                    if op == 0: src = step(src, smode, last, sdown)
            self.dma_bytes += rows * cols
            self.dma_jobs += 1
            # bus cycles (F018B, FAST, display off): 12 list reads, FILL 1 and COPY 2 a byte
            self.cyc += 12 + rows * cols * (1 if op == 3 else 2)
            if not cmd & 0x40: return
            la += 12

    # DMA view of the 23-bit space: $400000-$7FFFFF = the RAM expansion (1 MB, aliased) when
    # EMU_REC is not 0; without it, and elsewhere, internal RAM by A16 (bank 0 or 1).
    def dget(self, a):
        if self.rec is not None and a >= 0x400000: return self.rec[a & 0xFFFFF]
        return self.ram[a & 0x1FFFF]

    def dput(self, a, v):
        self.rlog(self.dma_who, a - 0x8000, v)
        if self.rec is not None and a >= 0x400000: self.rec[a & 0xFFFFF] = v
        elif a < 0x20000 or a >= 0x100000:
            if GUARD[0] <= (a & 0x1FFFF) < GUARD[1]: self.guard_hit('DMA', a, v)
            self.ram[a & 0x1FFFF] = v

    # EMU_GUARD (default C700-C800, the menu tables; 0 = off): a write there from outside
    # menu.asm (labels menu_code .. menu_code_end) is reported once per PC and address range.
    def guard_hit(self, who, a, v):
        k = (who, self.pc)
        n = self.guard_seen.get(k, 0)
        self.guard_seen[k] = n + 1
        if n < 3:
            print('GUARD: %s write $%06X = %02X, PC $%04X (%s)%s' % (
                who, a, v, self.pc, self.near(self.pc), ' (further hits from here not shown)' if n == 2 else ''),
                flush=True)

    def near(self, pc):
        best = None
        for name, adr in self.sym.items():
            if adr <= pc and (best is None or adr > best[1]): best = (name, adr)
        return '%s+%d' % (best[0], pc - best[1]) if best else '?'

    def io_read(self, a):
        if a == 0xD0A0: return (self.d0a0 & 0x8F) if self.rec is not None else 0xFF
        if 0xD040 <= a < 0xD048:
            return self.ram[self.dat_addr(a - 0xD040)]
        if a < 0xD080:
            r = a & 0x7F
            if r == 0x12: return self.line & 0xFF
            if r == 0x11: return (self.vic[0x11] & 0x7F) | ((self.line >> 1) & 0x80)
            if r == 0x19: return self.d019 | (0x80 if self.d019 & self.vic[0x1A] else 0)
            return self.vic[r]
        if a in (0xD419, 0xD41A): return self.pot[a - 0xD419]
        if a == 0xD600:
            v = self.rx_full if self.rx_full is not None else 0xFF
            self.rx_full = None
            return v
        if a == 0xD601: return 0x40 | (1 if self.rx_full is not None else 0)
        if a == 0xD606: return 0x3F | (0x40 if self.rx_full is not None and self.urien & 0x40 else 0)
        if a == 0xD607:
            return (self.pe | ~self.pddr) & 0xFD | (self.pe & 2 if self.pddr & 2 else 2) | 1
        if a == 0xDC00:
            v = self.dc00 | (~self.dc02 & 0xFF)
            if self.joy2_lines(): v &= ~self.joy2_lines()
            return v & 0xFF
        if a == 0xDC01: return self.rows()
        if a == 0xDD01: return 0xFF
        return 0xFF

    def joy1_lines(self):
        return (0x10 if self.btn & 1 else 0) | (0x01 if self.btn & 2 else 0)

    def joy2_lines(self):
        return 0

    def rows(self):
        cols = self.dc00 | (~self.dc02 & 0xFF)
        low = 0
        for k in self.keys:
            c, r = MATRIX[k]
            if c < 8 and not cols & (1 << c): low |= 1 << r
            if c == 8 and self.pddr & 2 and not self.pe & 2: low |= 1 << r
        low |= self.joy1_lines()
        return ~low & 0xFF

    def io_write(self, a, v):
        if a == 0xD0A0: self.d0a0 = v; return
        if 0xD040 <= a < 0xD048:
            da = self.dat_addr(a - 0xD040)
            y = self.vic[0x3D] | ((self.vic[0x3C] & 0x80) << 1)
            if y >= 200 or GUARD[0] <= da < GUARD[1]: self.guard_hit('DAT line %d' % y, da, v)
            self.rlog('DAT', da - 0x8000, v)
            self.ram[da] = v; return
        if a == 0xD700:
            self.dma(v | (self.d701 << 8) | ((self.d702 & 0x7F) << 16)); return
        if a == 0xD701: self.d701 = v; return
        if a == 0xD702: self.d702 = v; return
        if a < 0xD080:
            r = a & 0x7F
            if r == 0x19: self.d019 &= ~v
            else: self.vic[r] = v
            return
        if 0xD100 <= a < 0xD400:
            self.pal[a & 0xFF][(a >> 8) - 0xD1] = v & 0x0F
            return
        if a == 0xD600: self.modem.tx(v); return
        if a == 0xD605: self.urien = v; return
        if a == 0xD607: self.pe = v; return
        if a == 0xD608: self.pddr = v; return
        if a == 0xDC00: self.dc00 = v; return
        if a == 0xDC02: self.dc02 = v; return

    # CPU
    def irq_pending(self):
        if self.d019 & self.vic[0x1A] & 0x0F: return True
        return self.rx_full is not None and self.urien & 0x40

    def step(self):
        if not self.p & 0x04 and not self.inhibit and self.irq_pending():
            self.push(self.pc >> 8); self.push(self.pc & 0xFF); self.push(self.p & ~0x10)
            self.p |= 0x04
            self.pc = self.read(0xFFFE) | self.read(0xFFFF) << 8
            self.cyc += 7
        op = self.read(self.pc)
        if op == 0x5C:
            self.lo_off = (self.x & 0x0F) << 8 | self.a
            self.hi_off = (self.z & 0x0F) << 8 | self.y
            self.map_en = (self.x >> 4) | (self.z & 0xF0)
            self.inhibit = True
            self.pc = (self.pc + 1) & 0xFFFF
            self.cyc += 4
            return
        if op == 0xEA:
            self.inhibit = False
        if op == 0x00:
            raise RuntimeError('BRK at $%04X' % self.pc)
        if self.pc == self.chk_at:               # main loop: the clip and rectangle stacks empty
            bad = (self.ram[self.chk_sp[0]], self.ram[self.chk_sp[1]], self.ram[0x1B])
            if (bad[0] or bad[1] or bad[2] > 200) and bad != self.chk_last:
                print('CHECK: main loop with clip_sp %d, r_sp %d, clip_y1 %d' % bad, flush=True)
            self.chk_last = bad
        if self.pc in self.trace:                # EMU_TRACE=label,...: a line at each pass
            print('trace %s frame %d A=%02X X=%02X Y=%02X gi=%d tx=%d ty=%d tlen=%d' % (self.trace[self.pc],
                  self.ram[0x5A] | self.ram[0x5B] << 8, self.a, self.x, self.y, self.ram[0x40],
                  self.ram[0x20] | self.ram[0x21] << 8, self.ram[0x22], self.ram[0x23]))
        if self.prof_at is not None:            # cycles spent inside one routine (EMU_PROF=label)
            if self.prof_sp is None and self.pc == self.prof_at:
                self.prof_sp, self.prof_c0 = self.sp, self.cyc
            elif self.prof_sp is not None and (self.sp & 0xFF) > (self.prof_sp & 0xFF):
                self.prof_cyc += self.cyc - self.prof_c0
                self.prof_calls += 1
                self.prof_sp = None
        ref = Ref(self.mem, self.pc, (self.a, self.x, self.y, self.z, self.b, self.sp, self.p))
        pc, cyc = ref.run()
        for wa, wv in ref.writes:
            self.write(wa, wv)
        self.a, self.x, self.y, self.z, self.b, self.sp, self.p = ref.a, ref.x, ref.y, ref.z, ref.b, ref.sp, ref.p
        self.pc = pc
        self.cyc += cyc

    def push(self, v):
        self.write(self.sp, v)
        self.sp = (self.sp & 0xFF00) | ((self.sp - 1) & 0xFF)

    def run_frame(self):
        end = self.cyc + CYC_LINE * LINES
        while self.cyc < end:
            line = (self.cyc // CYC_LINE) % LINES
            if line != self.line:
                self.line = line
                cmp_ = self.vic[0x12] | (self.vic[0x11] & 0x80) << 1
                if line == cmp_: self.d019 |= 1
            if self.rx_full is None and self.cyc >= self.rx_next and not self.rx_hold:
                self.modem.poll()
                if self.rxq:
                    self.rx_full = self.rxq.pop(0)
                    self.rx_next = self.cyc + CYC_BYTE
            self.step()
        self.mouse_frame()

    def mouse_frame(self):
        if self.mouse_target is None: return
        tx, ty = self.mouse_target
        for i, (cur, tgt, sign) in enumerate(((self.mx, tx, 1), (self.my, ty, -1))):
            d = tgt - cur
            step = d // 2 if i == 0 else d       # x: two pixels a step
            step = max(-30, min(30, step))
            if step:
                self.pot[i] = (self.pot[i] + 2 * step * sign) & 0x7F
                if i == 0: self.mx += 2 * step
                else: self.my += step
        if (self.mx, self.my) == (tx - tx % 2, ty): self.mouse_target = None

    # screen
    def shot(self, path):
        from PIL import Image
        img = Image.new('RGB', (640, 200))
        px = img.load()
        pal = [tuple(c * 17 for c in self.pal[i]) for i in range(4)]
        for y in range(200):
            base = (y >> 3) * 640 + (y & 7)
            for bcol in range(80):
                o = base + bcol * 8
                b0 = self.ram[0x08000 + o]
                b1 = self.ram[0x18000 + o]
                for bit in range(8):
                    m = 0x80 >> bit
                    px[bcol * 8 + bit, y] = pal[(1 if b0 & m else 0) | (2 if b1 & m else 0)]
        # the pointer: sprite position back to screen pixels
        sx = (self.vic[0] | (0x100 if self.vic[0x10] & 1 else 0)) - 24
        sy = self.vic[1] - 50
        for r in range(13):
            for c in range(8):
                for s, col in ((0x0E40, (0, 0, 0)), (0x0E00, (255, 255, 255))):
                    if self.ram[s + r * 3] & (0x80 >> c):
                        for dx in (0, 1):
                            X, Y = sx * 2 + c * 2 + dx, sy + r
                            if 0 <= X < 640 and 0 <= Y < 200: px[X, Y] = col
        img = img.resize((1280, 800), Image.NEAREST)
        img.save(path)


class Modem:
    """Hayes commands, echo on; ATD host:port dials TCP on 127.0.0.1 only."""

    def __init__(self, emu):
        self.e, self.line, self.sock, self.online, self.plus, self.quiet = emu, b'', None, False, 0, 0
        # the phone book; EMU_BOOK=0: a modem without one (AT&Z answers ERROR)
        self.book = {0: ('Local', '127.0.0.1:6400')} if os.environ.get('EMU_BOOK', '1') != '0' else None

    def say(self, s):
        self.e.rxq += b'\r\n' + s.encode() + b'\r\n'
        print('MODEM >', s)

    def tx(self, v):
        if self.online:
            if v == 0x2B:
                self.plus += 1
                if self.plus == 3:
                    self.online = False
                    self.say('OK')
                return
            if self.plus:
                self.sock.sendall(b'+' * self.plus)
                self.plus = 0
            self.sock.sendall(bytes([v]))
            self.out = getattr(self, 'out', bytearray()) + bytes([v])
            while len(self.out) >= 2 and len(self.out) >= 2 + (self.out[0] | self.out[1] << 8):
                n = self.out[0] | self.out[1] << 8
                print('TX $%02X %s' % (self.out[2], self.out[3:2 + n].hex(' ')))
                del self.out[:2 + n]
            return
        self.e.rxq.append(v)               # echo
        if v == 13:
            self.line_raw = self.line.decode('latin-1').strip()
            cmd = self.line_raw.upper()
            if cmd: print('MODEM <', self.line_raw)
            self.line = b''
            book = self.book if self.book is not None else {}
            if cmd.startswith('AT&Z') and self.book is None:
                self.say('ERROR'); return
            if cmd.startswith('AT&Z'):         # the phone book: AT&Zn=NAME,HOST[:PORT], AT&Zn=, AT&Z?
                arg = self.line_raw[4:]
                if arg == '?':
                    for n in sorted(book): self.say('%d,%s,%s' % (n, *book[n]))
                    self.say('OK'); return
                if len(arg) >= 2 and arg[0].isdigit() and arg[1] == '=':
                    n, rest = int(arg[0]), arg[2:]
                    if rest == '':
                        book.pop(n, None); self.say('OK'); return
                    name, _, host = rest.partition(',')
                    if 1 <= len(name) <= 20 and host and ',' not in host:
                        book[n] = (name, host if ':' in host else host + ':23'); self.say('OK'); return
                self.say('ERROR'); return
            if cmd.startswith('ATDS'):
                n = cmd[4:].strip()
                if not (n.isdigit() and int(n) in book): self.say('ERROR'); return
                cmd = 'ATD' + book[int(n)][1]
            if cmd.startswith('ATD'):
                host = cmd[3:].lstrip('TP')
                h, _, p = host.partition(':')
                if h not in ('127.0.0.1', 'LOCALHOST'):
                    self.say('NO CARRIER'); return
                try:
                    self.sock = socket.create_connection(('127.0.0.1', int(p or 23)), timeout=2)
                    self.sock.setblocking(False)
                    self.online = True
                    self.say('CONNECT 19200')
                except OSError:
                    self.say('BUSY')
            elif cmd.startswith('ATH'):
                if self.sock: self.sock.close(); self.sock = None
                self.say('OK')
            elif cmd.startswith('AT'):
                self.say('OK')
        else:
            self.line += bytes([v])

    def poll(self):
        if self.online and self.sock and len(self.e.rxq) < 64:
            try:
                d = self.sock.recv(256)
            except BlockingIOError:
                return
            except OSError:
                d = b''
            if not d:
                self.online = False
                self.sock = None
                self.say('NO CARRIER')
            else:
                self.e.rxq += d


def read_sym(path):
    sym = {}
    for ln in open(path):
        if '=' in ln:
            k, v = ln.split('=', 1)
            v = v.split(';')[0].strip()
            try: sym[k.strip()] = int(v.replace('$', '0x'), 0)
            except ValueError: pass
    return sym


def press(e, names, frames=3):
    e.keys = set(names)
    for _ in range(frames): e.run_frame()
    e.keys = set()
    for _ in range(2): e.run_frame()


def main():
    args = sys.argv[1:]
    rom = os.environ.get('C65_ROM', '')
    out = os.path.join(ROOT, 'build', 'shots')
    while args and args[0].startswith('--'):
        if args[0] == '--rom': rom = args[1]; args = args[2:]
        elif args[0] == '--out': out = args[1]; args = args[2:]
    os.makedirs(out, exist_ok=True)
    e = Emu(os.path.join(ROOT, 'build', 'meganet.prg'), rom)
    e.sym = read_sym(os.path.join(ROOT, 'build', 'meganet.sym'))
    e.guard_ok, e.guard_end = e.sym.get('menu_code', 0), e.sym.get('menu_code_end', 0)
    if 'main_loop' in e.sym: e.chk_at, e.chk_sp = e.sym['main_loop'], (e.sym['clip_sp'], e.sym['r_sp'])
    e.read_word = lambda lab: e.ram[e.sym[lab]] | e.ram[e.sym[lab] + 1] << 8
    e.mark = (0, 0, 0, 0)
    if os.environ.get('EMU_PROF'): e.prof_at = e.sym[os.environ['EMU_PROF']]
    if os.environ.get('EMU_ROWLOG'): e.rowlog = tuple(map(int, os.environ['EMU_ROWLOG'].split(',')))
    e.trace = {e.sym[l]: l for l in os.environ.get('EMU_TRACE', '').split(',') if l}
    t0 = time.time()
    for st in args:
        k, _, v = st.partition(':')
        try:
            if k == 'frames':
                for _ in range(int(v)): e.run_frame()
            elif k == 'shot':
                e.shot(os.path.join(out, v + '.png')); print('shot', v)
            elif k == 'type':
                v = v.replace('\\r', '\r').replace('\\t', '\t').replace('\\e', '\x1b').replace('\\b', '\b')
                for ch in v:
                    m = {'\r': ['RET'], '\t': ['TAB'], '\x1b': ['ESC'], '\b': ['DEL']}.get(ch)
                    if m is None:
                        if ch.isupper(): m = ['LSHIFT', ch.lower()]
                        elif ch in SHIFTED: m = ['LSHIFT', SHIFTED[ch]]
                        else: m = [ch]
                    press(e, m)
            elif k in ('key', 'hold'):
                n = 3
                if k == 'hold': v, _, n = v.partition(','); n = int(n)
                m = []
                for part in (v.split('+') if len(v) > 1 else [v]):
                    m += {'UP': ['RSHIFT', 'DOWN'], 'LEFT': ['RSHIFT', 'RIGHT']}.get(part, [part])
                press(e, m, n)
            elif k in ('idle', 'stats'):
                f0 = e.read_word('frames')
                if k == 'idle':
                    quiet = 0
                    for _ in range(int(v or 500)):
                        e.run_frame()
                        busy = e.rxq or e.rx_full is not None or e.read_word('rxt') != e.read_word('irq_rxh') \
                            or any(e.ram[0xC6C0 + i] for i in range(63)) \
                            or ('pend_on' in e.sym and e.ram[e.sym['pend_on']])
                        quiet = 0 if busy else quiet + 1
                        if quiet >= 25: break          # half a second with nothing to do
                print('%s: %d frames, %d cycles, %d DMA jobs, %d DMA bytes' % (
                    k, (e.read_word('frames') - e.mark[0]) & 0xFFFF, e.cyc - e.mark[1], e.dma_jobs - e.mark[2],
                    e.dma_bytes - e.mark[3]))
                if e.prof_at is not None:
                    print('  in %s: %d calls, %d cycles (%.1f frames)' % (os.environ['EMU_PROF'], e.prof_calls,
                          e.prof_cyc, e.prof_cyc / (CYC_LINE * LINES)))
                    e.prof_cyc = e.prof_calls = 0
                e.mark = (e.read_word('frames'), e.cyc, e.dma_jobs, e.dma_bytes)
            elif k == 'sh':
                import subprocess
                subprocess.Popen(v, shell=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            elif k == 'colours':
                x0, y0, x1, y1 = map(int, v.split(','))
                h = [0, 0, 0, 0]
                for y in range(y0, y1):
                    for x in range(x0, x1):
                        o = (y >> 3) * 640 + (y & 7) + (x >> 3) * 8
                        m = 0x80 >> (x & 7)
                        h[(1 if e.ram[0x8000 + o] & m else 0) | (2 if e.ram[0x18000 + o] & m else 0)] += 1
                print('colours %s: black %d white %d grey %d navy %d' % (v, *h))
            elif k == 'dtest':
                # dtest:x,y,fg,bg,flags,fplanes,clipx0,clipy0,clipx1,clipy1,text: draw_text called alone over a
                # known random picture; prints a digest of both planes (compare two builds, or two clips)
                import hashlib, random
                f = v.split(',', 10)
                x, y, fg, bg, fl, fpl, cx0, cy0, cx1, cy1 = map(int, f[:10])
                text = f[10].encode('latin-1')
                rnd = random.Random(1)
                for base in (0x8000, 0x18000):
                    for i in range(16000): e.ram[base + i] = rnd.randrange(256)
                for i, c in enumerate(text): e.ram[0x0C01 + i] = c
                z = e.ram
                z[0x20], z[0x21], z[0x22], z[0x23] = x & 255, x >> 8, y, len(text)
                z[0x24], z[0x25], z[0x26] = fg, bg, fl
                z[0x16], z[0x17], z[0x18], z[0x19], z[0x1a], z[0x1b] = cx0 & 255, cx0 >> 8, cx1 & 255, cx1 >> 8, cy0, cy1
                z[0x06], z[0x07] = 0x01, 0x0C
                z[e.sym['fplanes']] = fpl
                regs = (e.a, e.x, e.y, e.z, e.b, e.sp, e.p, e.pc)
                ret = 0x0300
                e.push((ret - 1) >> 8); e.push((ret - 1) & 255)
                e.p |= 4; e.pc = e.sym['draw_text']
                n = 0; c0 = e.cyc
                while e.pc != ret:
                    e.step(); n += 1
                    if n > 3000000: raise RuntimeError('dtest does not return')
                e.a, e.x, e.y, e.z, e.b, e.sp, e.p, e.pc = regs
                dg = hashlib.md5(bytes(e.ram[0x8000:0x8000 + 16000]) + bytes(e.ram[0x18000:0x18000 + 16000])).hexdigest()[:12]
                e.dtn = getattr(e, 'dtn', -1) + 1
                if os.environ.get('DT_DUMP'):
                    open(os.environ['DT_DUMP'] + '%03d.bin' % e.dtn, 'wb').write(bytes(e.ram[0x0800:0x0C00]) + bytes(e.ram[0x8000:0x8000 + 16000]) + bytes(e.ram[0x18000:0x18000 + 16000]))
                print('dtest %s %s tx_end=%d cyc=%d' % (v, dg, z[0x20] | z[0x21] << 8, e.cyc - c0), flush=True)
            elif k == 'txtest':
                # txtest:N,M: tx_begin, then tx_ps of a string of N characters twice (like LOGIN's two strings); prints
                # the length tx_end would send and the byte after tx_buf (must stay as it was)
                n, m = map(int, v.split(','))
                for off, cnt in ((0x0C00, n), (0x0D00, m)):
                    e.ram[off] = cnt
                    for i in range(cnt): e.ram[off + 1 + i] = 0x41 + i % 26
                tb = e.sym['tx_buf']; after = e.ram[tb + 256]
                def call(label, a=None):
                    regs = (e.a, e.x, e.y, e.z, e.b, e.sp, e.p, e.pc)
                    if a is not None: e.a = a
                    ret = 0x0300
                    e.push((ret - 1) >> 8); e.push((ret - 1) & 255)
                    e.p |= 4; e.pc = e.sym[label]
                    while e.pc != ret: e.step()
                    e.a, e.x, e.y, e.z, e.b, e.sp, e.p, e.pc = regs
                call('tx_begin', 0x89)
                for off in (0x0C00, 0x0D00):
                    e.ram[6], e.ram[7] = off & 255, off >> 8
                    call('tx_ps')
                tn = e.ram[e.sym['tx_n']]
                print('txtest %s: tx_n=%d frame length would be %d, string 1 length byte %d, byte after the buffer %s' % (
                    v, tn, tn - 2, e.ram[tb + 3 + 1] if False else e.ram[tb + 3], 'intact' if e.ram[tb + 256] == after else 'OVERWRITTEN'))
            elif k == 'rowlog':
                # per pixel row: the writes in order as runs 'KIND xN' (FILL / COPY = DMA jobs, CPU, DAT); a row
                # is 'empty' at a moment when the logged bytes of the row show only the plain fill colour
                byrow = {}
                for cyc, who, y, col, val in e.rows_rec: byrow.setdefault(y, []).append((who, col, val))
                for y in sorted(byrow):
                    runs = []
                    for who, col, val in byrow[y]:
                        if runs and runs[-1][0] == who: runs[-1][1] += 1
                        else: runs.append([who, 1])
                    print('  row %3d: %s' % (y, ' '.join('%s x%d' % tuple(r) for r in runs)))
                print('  moments with only the plain background in the logged bytes: %d %s' % (len(e.empty_at), sorted(set(e.empty_at))[:6]))
                e.rows_rec = []; e.shadow = {}; e.empty_at = []
            elif k == 'rxhold':
                e.rx_hold = v == '1'
            elif k == 'touch':
                open(v, 'w').close()
            elif k == 'waitrx':
                for _ in range(int(v or 500)):
                    if e.rxq or e.rx_full is not None: break
                    e.run_frame()
            elif k == 'pokesym':
                lab, _, x = v.partition(',')
                e.ram[e.sym[lab]] = int(x, 0)
            elif k == 'mark':
                e.mark = (e.read_word('frames'), e.cyc, e.dma_jobs, e.dma_bytes)
                e.prof_cyc = e.prof_calls = 0
            elif k == 'mouse':
                x, y = map(int, v.split(','))
                e.mouse_target = (x, y)
                for _ in range(40):
                    e.run_frame()
                    if e.mouse_target is None: break
            elif k in ('click', 'rclick'):
                e.btn = 1 if k == 'click' else 2
                for _ in range(3): e.run_frame()
                e.btn = 0
                for _ in range(3): e.run_frame()
            elif k == 'poke':
                a, *vals = v.split(',')
                a = int(a, 16)
                for i, x in enumerate(vals): e.ram[a + i] = int(x, 0)
            elif k == 'peek':
                lab, _, n = v.partition(',')
                a = e.sym[lab] if lab in e.sym else int(lab, 16)
                print(lab, ' '.join('%02x' % e.read(a + i) for i in range(int(n or 1))))
        except Exception:
            print('at PC $%04X A=%02X X=%02X Y=%02X Z=%02X SP=%04X P=%02X' % (e.pc, e.a, e.x, e.y, e.z, e.sp, e.p))
            raise
    print('%.1f s, %d cycles' % (time.time() - t0, e.cyc))


main()
