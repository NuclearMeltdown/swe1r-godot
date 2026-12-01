"""Extracts upgradeInfos (0x4c1cb8, 42 x 16 bytes) of SWEP1RCR.EXE into game/data/upgrades.json.

Usage: venv/Scripts/python -I extract_upgrades.py <exe>
Index = category * 6 + level. Per entry: id, level 0..5, unlock (tracks needed), category,
price, part model id, name (the /SCREENTEXT_n/ id stripped). Local only.
"""
import json, os, re, struct, sys
import pefile
DATA = os.environ.get("EOR_DATA") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game", "data")

pe = pefile.PE(sys.argv[1])
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()


def cstr(ptr):
    o = ptr - base
    s = img[o:img.index(b"\0", o)].decode("latin-1")
    return re.sub(r"^/[A-Z_]+\d+/", "", s)


out = []
for i in range(42):
    a = 0x4c1cb8 + i * 16 - base
    uid, level, unlock, cat = img[a:a + 4]
    price, model, name = struct.unpack_from("<iiI", img, a + 4)
    out.append({"id": uid, "level": level, "unlock": unlock, "cat": cat, "price": price,
                "model": model, "name": cstr(name)})
dst = os.path.join(DATA, "upgrades.json")
with open(dst, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=0)
print(len(out), "upgrades", sorted({u["model"] for u in out}))
