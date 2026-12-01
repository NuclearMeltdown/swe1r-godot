"""Extracts the five bitmap fonts of SWEP1RCR.EXE (swrText_fonts, built by swrText_InitFonts).

Usage: venv/Scripts/python -I import_fonts.py <exe>
Writes game/data/fonts/fontN.png (pages stacked vertically, 64 x 128 each) and fonts.json.
Pages are 4 bit, 64 x 128; the game makes each nibble white with that alpha (0x446373: v << 12 | 0xfff). A glyph is 8 shorts as swrText_DrawString
reads them: page (low byte), advance, y offset, x offset (both subtracted from the pen), u, v,
width, height; u = -1 means nothing to draw. Font +0x4c is the line height (~n).
Codes above 0x96 go through ext_map -> ext_pairs: an accent glyph from the font's ext table,
then the base character (either 0xff = none).
Also writes the ~0..~9 text colours (0x4bf9e8).
"""
import json, os, struct, sys
import pefile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from import_sprites import png
DATA = os.environ.get("EOR_DATA") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game", "data")

pe = pefile.PE(sys.argv[1])
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()
dst = os.path.join(DATA, "fonts")
os.makedirs(dst, exist_ok=True)


def glyphs_at(ptr, n):
    return [list(struct.unpack_from("<8h", img, ptr - base + i * 16)) for i in range(n)]


# swrText_fontsByIndex: UI font slot -> font (the ~fN text code picks the slot).
SLOTS = [3, 2, 1, 2, 4, 3, 0]
EXT_MAP = 0x4bf9c2      # char -> ext pair index (chars above 0x96)
EXT_PAIRS = 0x4bfa10    # pair: ext glyph index, base char
ext_map = {c: img[EXT_MAP - base + c] for c in range(0x97, 0x100) if img[EXT_MAP - base + c] != 0xff}
ext_pairs = {i: [img[EXT_PAIRS - base + i * 2], img[EXT_PAIRS - base + i * 2 + 1]] for i in set(ext_map.values())}
fonts = []
for f in range(5):
    a = 0x4bf7e0 + f * 0x68 - base
    count = struct.unpack_from("<i", img, a + 4)[0]
    pages = struct.unpack_from("<%dI" % count, img, a + 8)
    line = struct.unpack_from("<h", img, a + 0x4c)[0]
    first, last = img[a + 0x5a], img[a + 0x5b]
    gptr, xptr = struct.unpack_from("<II", img, a + 0x5c)
    rgba = bytearray()
    for p in pages:
        o = p - base
        for y in range(128):
            for x in range(64):
                v = img[o + (y * 64 + x) // 2]
                v = v >> 4 if x % 2 == 0 else v & 15
                rgba += bytes((255, 255, 255, v * 17))
    png(os.path.join(dst, "font%d.png" % f), 64, 128 * count, bytes(rgba))
    glyphs = {c: g for c, g in zip(range(first, last + 1), glyphs_at(gptr, last - first + 1))}
    font = {"pages": count, "line": line, "first": first, "last": last, "glyphs": glyphs}
    if xptr:
        n = max(p[0] for p in ext_pairs.values() if p[0] != 0xff) + 1
        font["ext"] = glyphs_at(xptr, n)
    fonts.append(font)
colours = [list(img[0x4bf9e8 - base + i * 3:0x4bf9e8 - base + i * 3 + 3]) for i in range(10)]
with open(os.path.join(dst, "fonts.json"), "w") as out:
    json.dump({"slots": SLOTS, "colours": colours, "ext_map": ext_map, "ext_pairs": ext_pairs,
               "fonts": fonts}, out)
print("fonts", len(fonts), "ext", len(ext_map))
