"""Prints only the SCREENTEXT ids behind a table of string pointers (no text).
usage: text_ids.py <exe> <hex table addr> <count>"""
import re
import sys

import pefile

pe = pefile.PE(sys.argv[1])
base = pe.OPTIONAL_HEADER.ImageBase
addr, n = int(sys.argv[2], 16), int(sys.argv[3])


def read(va: int, size: int) -> bytes:
    return pe.get_data(va - base, size)


for i in range(n):
    p = int.from_bytes(read(addr + 4 * i, 4), "little")
    if p == 0:
        print(i, "null")
        continue
    s = read(p, 64).split(b"\0")[0]
    m = re.match(rb"/SCREENTEXT_(\d+)/", s)
    print(i, m.group(1).decode() if m else "no-id len %d" % len(s))
