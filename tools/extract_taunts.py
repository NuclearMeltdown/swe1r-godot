"""Copies the 23 pre-race taunt lines (pointer table 0x4c0238, one per pilot) into
game/data/texts.json as TAUNT0..TAUNT22. Prints only lengths.
usage: extract_taunts.py <exe> <texts.json>"""
import json
import re
import sys

import pefile

pe = pefile.PE(sys.argv[1])
base = pe.OPTIONAL_HEADER.ImageBase
texts = json.load(open(sys.argv[2], encoding="utf-8"))


def read(va: int, size: int) -> bytes:
    return pe.get_data(va - base, size)


for i in range(23):
    p = int.from_bytes(read(0x4C0238 + 4 * i, 4), "little")
    s = read(p, 256).split(b"\0")[0].decode("latin-1")
    s = re.sub(r"^/[^/]*/", "", s)
    texts["TAUNT%d" % i] = s
    print(i, len(s), end="  ")
json.dump(texts, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False, indent=0)
print()
