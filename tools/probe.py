#!/usr/bin/env python3
"""Talk to a local MegaNet server like a client and print every frame decoded.
Usage: [BUILD=n] probe.py [--new] NAME PASSWORD [step ...]   (BUILD: the build sent in HELLO, 1)
steps: waitfile:PATH  burst:WIN:BOX:SEND:N  select:WIN:GID:INDEX  menu:ID  click:WIN:GID  value:WIN:GID:TEXT  select:WIN:GID:INDEX  wait:SECONDS  closed:WIN"""
import socket, struct, sys, time

S = {0x01:'HELLO',0x02:'LOGIN_RESULT',0x10:'WIN_OPEN',0x11:'WIN_CLOSE',0x12:'GADGET',0x13:'SET_TEXT',
     0x14:'SET_VALUE',0x15:'LIST_ROWS',0x16:'APPEND',0x17:'FOCUS',0x18:'MENU',0x19:'ALERT',0x1A:'WIN_DONE',
     0x1B:'NOTIFY',0x1C:'PONG',0x1D:'SET_FLAGS',0x1E:'TOAST',0x1F:'DESK_ICON',0x23:'BROADCAST',0x24:'SOUND',
     0x38:'TICKER',0x39:'DESK_LINE',0x3A:'DESK_BADGE',0x3B:'SKIN',0x3C:'FONT',0x3D:'DESK_CLOCK',
     0x3E:'POINTER',0x40:'UPDATE'}

class R:
    def __init__(s, b): s.b, s.i = b, 0
    def u8(s): s.i += 1; return s.b[s.i-1]
    def u16(s): s.i += 2; return s.b[s.i-2] | s.b[s.i-1] << 8
    def str(s): n = s.u8(); s.i += n; return s.b[s.i-n:s.i].decode('latin-1')

def decode(t, p):
    r = R(p)
    try:
        if t == 0x10: return 'win=%d x=%d y=%d w=%d h=%d fl=%d %r' % (r.u8(), r.u16(), r.u8(), r.u16(), r.u8(), r.u8(), r.str())
        if t == 0x12: return 'win=%d gid=%d kind=%d x=%d y=%d w=%d h=%d fl=%d %r' % (r.u8(), r.u8(), r.u8(), r.u16(), r.u8(), r.u16(), r.u8(), r.u8(), r.str())
        if t in (0x13,): return 'win=%d gid=%d %r' % (r.u8(), r.u8(), r.str())
        if t == 0x16: return 'win=%d gid=%d %r' % (r.u8(), r.u8(), r.str())
        if t in (0x14,): return 'win=%d gid=%d val=%d' % (r.u8(), r.u8(), r.u16())
        if t == 0x15:
            w, g, tot, first, n = r.u8(), r.u8(), r.u16(), r.u16(), r.u8()
            return 'win=%d gid=%d total=%d first=%d %r' % (w, g, tot, first, [r.str() for _ in range(n)])
        if t == 0x18:
            n = r.u8(); return repr([(r.u8(), r.u8(), r.str()) for _ in range(n)])
        if t == 0x02: return 'ok=%d %r' % (r.u8(), r.str())
        if t == 0x19: return 'icon=%d %r %r' % (r.u8(), r.str(), r.str())
        if t in (0x1A, 0x11): return 'win=%d' % r.u8()
        if t == 0x1D: return 'win=%d gid=%d flags=%d' % (r.u8(), r.u8(), r.u8())
        if t == 0x17: return 'win=%d gid=%d' % (r.u8(), r.u8())
    except IndexError:
        pass
    return p.hex() if len(p) < 40 else p[:40].hex() + '...(%d)' % len(p)

def frame(t, body=b''):
    return struct.pack('<HB', len(body) + 1, t) + body

def s8(x): b = x.encode('latin-1'); return bytes([len(b)]) + b

def main():
    a = sys.argv[1:]
    new = a and a[0] == '--new'
    if new: a = a[1:]
    name, pw, steps = a[0], a[1], a[2:]
    s = socket.create_connection(('127.0.0.1', 6400)); s.settimeout(0.3)
    buf = bytearray(); total = [0]
    def pump(secs):
        end = time.time() + secs
        while time.time() < end:
            try: d = s.recv(4096)
            except socket.timeout: continue
            if not d: print('-- closed'); return
            buf.extend(d); total[0] += len(d)
            while len(buf) >= 2:
                n = buf[0] | buf[1] << 8
                if len(buf) < 2 + n: break
                t, p = buf[2], bytes(buf[3:2+n]); del buf[:2+n]
                print('%-12s %s' % (S.get(t, '$%02X' % t), decode(t, p)))
                if 0xFF in bytes(buf[:0]) + bytes([n & 0xFF, n >> 8, t]) + p: print('   (holds $FF)')
    s.sendall(frame(0x80, bytes([1]) + struct.pack('<H', int(__import__('os').environ.get('BUILD', '1'))) + bytes([0]) + s8('C65 probe')))
    pump(1)
    s.sendall(frame(0x89, bytes([1 if new else 0]) + s8(name) + s8(pw)))
    pump(2)
    for st in steps:
        k, *v = st.split(':', 3)
        print('>>', st)
        if k == 'menu': s.sendall(frame(0x85, bytes([int(v[0])])))
        elif k == 'click': s.sendall(frame(0x81, bytes([int(v[0]), int(v[1])])))
        elif k == 'closed': s.sendall(frame(0x86, bytes([int(v[0])])))
        elif k == 'select': s.sendall(frame(0x83, bytes([int(v[0]), int(v[1])]) + struct.pack('<H', int(v[2]))))
        elif k == 'value': s.sendall(frame(0x82, bytes([int(v[0]), int(v[1])]) + s8(v[2])))
        elif k == 'select': s.sendall(frame(0x83, bytes([int(v[0]), int(v[1])]) + struct.pack('<H', int(v[2]))))
        elif k == 'wait': pump(float(v[0])); continue
        elif k == 'waitfile':              # waitfile:PATH  go on once PATH exists (it is removed)
            import os
            while not os.path.exists(v[0]): pump(0.2)
            os.remove(v[0]); continue
        elif k == 'burst':              # burst:WIN:BOX:SEND:N  N chat lines at once (value + click each)
            w, tb, sb, n = int(v[0]), int(v[1]), int(v[2].split(':')[0]), int(v[2].split(':')[1])
            t0 = time.time()
            for i in range(n):
                s.sendall(frame(0x82, bytes([w, tb]) + s8('Burst line %02d of %d: the quick brown fox jumps over the lazy dog.' % (i + 1, n))))
                s.sendall(frame(0x81, bytes([w, sb])))
            print('-- burst of %d sent in %.2f s' % (n, time.time() - t0))
        pump(float(__import__("os").environ.get("PUMP","1.5")))
    print('-- %d bytes received' % total[0])

main()
