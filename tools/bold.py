#!/usr/bin/env python3
"""Makes Shared/RBCSBangla-Bold.ttf from Shared/Kalpurush.ttf.

Kalpurush (SIL Open Font License 1.1) has no bold of its own; browsers thicken it for headings, iPhones do not. This moves
every outline a little outwards, the way FreeType does. "Kalpurush" is a reserved name, so the result has another one.
"""
import math, struct, sys
from pathlib import Path

shared = Path(__file__).resolve().parent.parent / 'Shared'
src = (shared / 'Kalpurush.ttf').read_bytes()
T = {}
for i in range(struct.unpack('>H', src[4:6])[0]):
    tag, _, off, size = struct.unpack('>4sIII', src[12 + 16 * i:28 + 16 * i])
    T[tag.decode()] = src[off:off + size]
head, maxp = bytearray(T['head']), bytearray(T['maxp'])
em, long = struct.unpack('>H', head[18:20])[0], struct.unpack('>h', head[50:52])[0]
n = struct.unpack('>H', maxp[4:6])[0]
loca = struct.unpack(f'>{n + 1}I', T['loca']) if long else [2 * v for v in struct.unpack(f'>{n + 1}H', T['loca'])]
push = em / 92  # to each side


def thicker(points, ends):
    area = 0
    a = 0
    for e in ends:
        c = points[a:e + 1]
        area += sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(c, c[1:] + c[:1]))
        a = e + 1
    turn = 1 if area < 0 else -1  # outer outlines normally run clockwise
    out, a = [], 0
    for e in ends:
        c = points[a:e + 1]
        a = e + 1
        m = len(c)
        for i, p in enumerate(c):
            q = next((c[(i - k) % m] for k in range(1, m) if c[(i - k) % m] != p), None)
            r = next((c[(i + k) % m] for k in range(1, m) if c[(i + k) % m] != p), None)
            if q is None or r is None:
                out.append(p)
                continue
            li, lo = math.dist(q, p), math.dist(p, r)
            ix, iy, ox, oy = (p[0] - q[0]) / li, (p[1] - q[1]) / li, (r[0] - p[0]) / lo, (r[1] - p[1]) / lo
            d = ix * ox + iy * oy
            if d <= -0.9375:
                out.append(p)
                continue
            d += 1
            x, y = -(iy + oy) * turn, (ix + ox) * turn
            s = abs(ox * iy - oy * ix)
            k = push / d if push * s <= min(li, lo) * d else min(li, lo) / s
            out.append((round(p[0] + x * k), round(p[1] + y * k)))
    return out


def glyph(g):
    count = struct.unpack('>h', g[:2])[0] if g else 0
    if count <= 0:
        return g, None
    ends = struct.unpack(f'>{count}H', g[10:10 + 2 * count])
    at = 10 + 2 * count
    at += 2 + struct.unpack('>H', g[at:at + 2])[0]
    total, flags = ends[-1] + 1, []
    while len(flags) < total:
        f = g[at]; at += 1
        flags.append(f)
        if f & 8:
            flags += [f] * g[at]; at += 1
    axes = []
    for short, same in ((2, 16), (4, 32)):
        v, line = 0, []
        for f in flags:
            if f & short:
                v += g[at] if f & same else -g[at]; at += 1
            elif not f & same:
                v += struct.unpack('>h', g[at:at + 2])[0]; at += 2
            line.append(v)
        axes.append(line)
    pts = thicker(list(zip(*axes)), ends)
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    body = struct.pack('>5h', count, min(xs), min(ys), max(xs), max(ys)) + struct.pack(f'>{count}H', *ends) + b'\0\0'
    fl, dx, dy, px, py = bytearray(), b'', b'', 0, 0
    for f, (x, y) in zip(flags, pts):
        o = f & 1
        for v, short, same, which in ((x - px, 2, 16, 0), (y - py, 4, 32, 1)):
            if v == 0: o |= same; b = b''
            elif -256 < v < 256: o |= short | (same if v > 0 else 0); b = bytes([abs(v)])
            else: b = struct.pack('>h', v)
            if which: dy += b
            else: dx += b
        fl.append(o)
        px, py = x, y
    out = body + bytes(fl) + dx + dy
    return out + b'\0' * (-len(out) % 4), min(xs)


new, places, glyf = [], [0], b''
hmtx, wide = bytearray(T['hmtx']), struct.unpack('>H', T['hhea'][34:36])[0]
for i in range(n):
    g, left = glyph(T['glyf'][loca[i]:loca[i + 1]])
    if left is not None:
        spot = 4 * i + 2 if i < wide else 4 * wide + 2 * (i - wide)
        hmtx[spot:spot + 2] = struct.pack('>h', left)
    new.append(g)
    places.append(places[-1] + len(g))
glyf = b''.join(new)
head[50:52] = struct.pack('>h', 1)
head[44:46] = struct.pack('>H', struct.unpack('>H', head[44:46])[0] | 1)  # says it is bold
os2 = bytearray(T['OS/2'])
os2[4:6] = struct.pack('>H', 700)
os2[62:64] = struct.pack('>H', struct.unpack('>H', os2[62:64])[0] & ~0x40 | 0x20)

texts = {0: 'Copyright (c) 2022, Tanbin Islam Siyam (https://omicronlab.com). Modified for the RBCS app: heavier outlines.', 1: 'RBCS Bangla', 2: 'Bold', 3: 'RBCSBangla-Bold 1.0',
         4: 'RBCS Bangla Bold', 5: 'Version 1.0', 6: 'RBCSBangla-Bold', 13: 'SIL Open Font License, Version 1.1', 14: 'http://scripts.sil.org/OFL'}
blob = b''; rows = b''
for k, v in texts.items():
    raw = v.encode('utf-16-be')
    rows += struct.pack('>6H', 3, 1, 0x409, k, len(raw), len(blob)); blob += raw
name = struct.pack('>3H', 0, len(texts), 6 + len(rows)) + rows + blob

keep = {t: T[t] for t in ('GDEF', 'GPOS', 'GSUB', 'cmap', 'hhea') if t in T}
keep |= {'glyf': glyf, 'loca': struct.pack(f'>{n + 1}I', *places), 'head': bytes(head), 'maxp': bytes(maxp), 'hmtx': bytes(hmtx), 'OS/2': bytes(os2), 'name': name,
         'post': struct.pack('>I', 0x30000) + T['post'][4:32]}
total = lambda b: sum(struct.unpack(f'>{(len(b) + 3) // 4}I', b + b'\0' * (-len(b) % 4))) & 0xFFFFFFFF
head[8:12] = b'\0' * 4
keep['head'] = bytes(head)
tags = sorted(keep)
p = 1 << int(math.log2(len(tags)))
out, body, at = struct.pack('>I4H', 0x10000, len(tags), p * 16, int(math.log2(p)), len(tags) * 16 - p * 16), b'', 12 + 16 * len(tags)
spots = {}
for t in tags:
    spots[t] = at + len(body)
    out += struct.pack('>4sIII', t.encode(), total(keep[t]), spots[t], len(keep[t]))
    body += keep[t] + b'\0' * (-len(keep[t]) % 4)
font = bytearray(out + body)
font[spots['head'] + 8:spots['head'] + 12] = struct.pack('>I', (0xB1B0AFBA - total(bytes(font))) & 0xFFFFFFFF)
(shared / 'RBCSBangla-Bold.ttf').write_bytes(font)
print('made', len(font), 'bytes,', n, 'signs')
