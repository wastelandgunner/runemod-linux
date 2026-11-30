#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 the RuneMod-on-Linux contributors
"""Extract the largest icon from a Windows .exe (or .ico) and write it as a PNG.

Usage: extract-icon.py [--list] SOURCE OUT.png

Pure Python (no icoutils needed). Handles PNG-compressed icon entries and 32-bit BGRA DIB
entries directly; other DIB formats are converted with ImageMagick if it is installed.
Reads the source file only; never modifies it.
"""
import struct, sys, zlib, subprocess, shutil, tempfile, os

RT_ICON, RT_GROUP_ICON = 3, 14

def pe_resources(data):
    if data[:2] != b'MZ': raise ValueError('not a PE file')
    pe = struct.unpack_from('<I', data, 0x3c)[0]
    if data[pe:pe+4] != b'PE\0\0': raise ValueError('not a PE file')
    nsec, = struct.unpack_from('<H', data, pe+6)
    optsz, = struct.unpack_from('<H', data, pe+20)
    opt = pe + 24
    magic, = struct.unpack_from('<H', data, opt)
    ddir = opt + (96 if magic == 0x10b else 112)
    rsrc_rva, rsrc_size = struct.unpack_from('<II', data, ddir + 2*8)
    if not rsrc_rva: return {}
    secs = []
    for i in range(nsec):
        s = opt + optsz + i*40
        vsize, va, rawsize, rawptr = struct.unpack_from('<IIII', data, s+8)
        secs.append((va, max(vsize, rawsize), rawptr))
    def off(rva):
        for va, size, raw in secs:
            if va <= rva < va + size: return rva - va + raw
        raise ValueError('bad rva')
    base = off(rsrc_rva)
    def walk(o, depth, path, out):
        named, ids = struct.unpack_from('<HH', data, base+o+12)
        for i in range(named + ids):
            name, target = struct.unpack_from('<II', data, base+o+16+i*8)
            key = path + (name if not name & 0x80000000 else ('n', name & 0x7fffffff),)
            if target & 0x80000000: walk(target & 0x7fffffff, depth+1, key, out)
            else:
                rva, size = struct.unpack_from('<II', data, base+target)
                out[key] = data[off(rva):off(rva)+size]
    out = {}
    walk(0, 0, (), out)
    res = {}
    for (typ, name, lang), blob in out.items():
        res.setdefault(typ, {}).setdefault(name, blob)
    return res

def icons_from_exe(data):
    res = pe_resources(data)
    groups, icons = res.get(RT_GROUP_ICON, {}), res.get(RT_ICON, {})
    best = []
    for gname, g in groups.items():
        _, _, count = struct.unpack_from('<HHH', g, 0)
        for i in range(count):
            w, h, _, _, _, bpp, size, iid = struct.unpack_from('<BBBBHHIH', g, 6 + i*14)
            if iid in icons: best.append(((w or 256) * (h or 256), bpp, icons[iid]))
        break  # first group is the application icon
    return best

def icons_from_ico(data):
    _, typ, count = struct.unpack_from('<HHH', data, 0)
    out = []
    for i in range(count):
        w, h, _, _, _, bpp, size, offset = struct.unpack_from('<BBBBHHII', data, 6 + i*16)
        out.append(((w or 256) * (h or 256), bpp, data[offset:offset+size]))
    return out

def png_chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)

def dib32_to_png(dib):
    hsize, w, h2, _, bpp = struct.unpack_from('<IiiHH', dib, 0)
    if bpp != 32: return None
    h = abs(h2) // 2
    px = dib[hsize:hsize + w*h*4]
    rows = []
    for y in range(h):
        src = h - 1 - y  # bottom-up
        row = px[src*w*4:(src+1)*w*4]
        rgba = bytearray(len(row))
        rgba[0::4], rgba[1::4], rgba[2::4], rgba[3::4] = row[2::4], row[1::4], row[0::4], row[3::4]
        rows.append(b'\0' + bytes(rgba))
    return (b'\x89PNG\r\n\x1a\n' + png_chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0))
            + png_chunk(b'IDAT', zlib.compress(b''.join(rows), 9)) + png_chunk(b'IEND', b''))

def to_png(entry):
    if entry[:8] == b'\x89PNG\r\n\x1a\n': return entry
    png = dib32_to_png(entry)
    if png: return png
    tool = shutil.which('magick') or shutil.which('convert')
    if not tool: return None
    hsize, w, h2, _, bpp = struct.unpack_from('<IiiHH', entry, 0)
    ico = struct.pack('<HHH', 0, 1, 1) + struct.pack('<BBBBHHII', w % 256, (abs(h2)//2) % 256, 0, 0, 1, bpp, len(entry), 22) + entry
    with tempfile.TemporaryDirectory() as d:
        src, dst = os.path.join(d, 'i.ico'), os.path.join(d, 'i.png')
        open(src, 'wb').write(ico)
        subprocess.run([tool, src, dst], check=True, capture_output=True)
        return open(dst, 'rb').read()

def main(argv):
    lst = '--list' in argv
    args = [a for a in argv if a != '--list']
    if len(args) < (1 if lst else 2):
        print(__doc__.strip().splitlines()[2], file=sys.stderr); return 2
    data = open(args[0], 'rb').read()
    entries = icons_from_ico(data) if data[:4] == b'\0\0\1\0' else icons_from_exe(data)
    if lst:
        for area, bpp, blob in entries: print(area, bpp, 'png' if blob[:4] == b'\x89PNG' else 'dib', len(blob))
        return 0 if entries else 1
    for area, bpp, blob in sorted(entries, key=lambda e: (e[0], e[1]), reverse=True):
        png = to_png(blob)
        if png:
            with open(args[1], 'wb') as f: f.write(png)
            w, h = struct.unpack_from('>II', png, 16)
            print(f'{w}x{h}')
            return 0
    print('no usable icon found', file=sys.stderr); return 1

if __name__ == '__main__':
    try: sys.exit(main(sys.argv[1:]))
    except (ValueError, struct.error, OSError) as e:
        print(f'extract-icon: {e}', file=sys.stderr); sys.exit(1)
