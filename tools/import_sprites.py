"""Converts out_spriteblock.bin into PNGs: game/data/sprites/NNN.png (index = swrSprite id).

Header (big endian): width u16, height u16, format u8 (N64 G_IM_FMT: 0 RGBA, 2 CI, 4 I),
size u8 (G_IM_SIZ: 0 4 bit, 1 8 bit, 2 16 bit, 3 32 bit), u16, palette offset u32,
page count u16, u16, then pages (width u16, height u16, offset u32). Pages tile the image
left to right, top to bottom, but each page stores its rows bottom up; rows are padded to
8 bytes. Palettes are RGBA5551.
"""
import os
import struct
import sys
import zlib
DATA = os.environ.get("EOR_DATA") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game", "data")


def png(path, w, h, rgba):
    raw = b"".join(b"\0" + rgba[y * w * 4:(y + 1) * w * 4] for y in range(h))

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def rgba5551(v):
    r, g, b = (v >> 11) & 31, (v >> 6) & 31, (v >> 1) & 31
    return bytes((r * 255 // 31, g * 255 // 31, b * 255 // 31, 255 if v & 1 else 0))


def decode(data, a, b):
    w, h, fmt, siz, _, pal, count, _ = struct.unpack_from(">HHBBHIHH", data, a)
    bits = 4 << siz
    pages = [struct.unpack_from(">HHI", data, a + 0x14 + j * 8) for j in range(count)]
    palette = None
    if fmt == 2:
        n = 16 if siz == 0 else 256
        palette = [rgba5551(struct.unpack_from(">H", data, a + pal + i * 2)[0]) for i in range(n)]
    out = bytearray(w * h * 4)
    px = py = 0
    for pw, ph, off in pages:
        stride = (pw * bits + 63) // 64 * 8
        base = a + off
        for y in range(ph):
            row = base + y * stride
            for x in range(pw):
                if bits == 4:
                    v = data[row + x // 2]
                    v = v >> 4 if x % 2 == 0 else v & 15
                elif bits == 8:
                    v = data[row + x]
                elif bits == 16:
                    v = struct.unpack_from(">H", data, row + x * 2)[0]
                else:
                    v = data[row + x * 4:row + x * 4 + 4]
                if fmt == 2:
                    c = palette[v]
                elif fmt == 4:
                    i = v * 17 if bits == 4 else v
                    c = bytes((i, i, i, i))
                elif fmt == 0 and bits == 32:
                    c = bytes(v)
                elif fmt == 0 and bits == 16:
                    c = rgba5551(v)
                else:
                    raise ValueError(f"format {fmt}/{siz}")
                tx, ty = px + x, py + ph - 1 - y
                if tx < w and ty < h:
                    o = (ty * w + tx) * 4
                    out[o:o + 4] = c
        px += pw
        if px >= w:
            px = 0
            py += ph
    return w, h, bytes(out)


def main():
    import pathlib
    tools_dir = str(pathlib.Path(__file__).resolve().parent)
    if tools_dir not in sys.path:
        sys.path.insert(0, tools_dir)
    import exe_compat
    root = pathlib.Path(sys.argv[1])
    src = exe_compat.child_icase(exe_compat.child_icase(exe_compat.child_icase(root, "data"), "lev01"), "out_spriteblock.bin")
    dst = os.path.join(DATA, "sprites")
    os.makedirs(dst, exist_ok=True)
    data = open(src, "rb").read()
    n = struct.unpack_from(">I", data, 0)[0]
    for i in range(n):
        a, b = struct.unpack_from(">II", data, 4 + i * 4)
        try:
            w, h, rgba = decode(data, a, b)
        except ValueError as e:
            print(i, e)
            continue
        png(os.path.join(dst, "%03d.png" % i), w, h, rgba)
    print("sprites", n)


if __name__ == "__main__":
    main()
