"""Extracts swrRacer_PodData (0x4c2700, 23 x 0x34) of SWEP1RCR.EXE into game/data/pod_data.json.

Usage: venv/Scripts/python -I extract_poddata.py <exe>
Per racer: id, pod model, alt model (engines/cockpit parts), first and last name (the
/SCREENTEXT_n/ id stripped like swrText_Translate), float20 (puppet scale), portrait sprite,
HUD icon sprite (+0x2c, race slots 0x2b+i), puppet model. Local only.
Racers 23 and 24: the two secret pods. We apply the exact PodData .data field overrides
matching 0x44b530 and 0x44b5e0 directly so no .text disassembly or emulation is required.
"""
import json, os, re, struct, sys
import pefile

DATA = os.environ.get("EOR_DATA") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game", "data")
POD_DATA = 0x4c2700

# Exact PodData field writes in .data performed by secret pod unlocks (base 8 and base 22).
SECRET_OVERRIDES = (
    (
        8,
        {
            0x4c28a4: 0x12B,     # pod
            0x4c28a8: 0x12A,     # alt
            0x4c28ac: 0x12E,     # flag/entry
            0x4c28b4: 0x4C3B14,  # first name pointer in .data
            0x4c28b8: 0x4C3B0C,  # last name pointer in .data
            0x4c28d0: 0x130,     # puppet
        },
    ),
    (
        22,
        {
            0x4c2b7c: 0x12D,     # pod
            0x4c2b80: 0x12C,     # alt
            0x4c2b84: 0x12F,     # flag/entry
            0x4c2b8c: 0x4C3B24,  # first name pointer in .data
            0x4c2b90: 0x4C3B1C,  # last name pointer in .data
            0x4c2ba8: 0x131,     # puppet
        },
    ),
)

pe = pefile.PE(sys.argv[1])
base = pe.OPTIONAL_HEADER.ImageBase
img = bytearray(pe.get_memory_mapped_image())


def cstr(ptr):
    o = ptr - base
    s = img[o:img.index(b"\0", o)].decode("latin-1")
    return re.sub(r"^/[A-Z_]+\d+/", "", s)


def entry(i):
    a = POD_DATA + i * 0x34 - base
    pid, pod, alt = struct.unpack_from("<3i", img, a)
    name, last = struct.unpack_from("<2I", img, a + 0x14)
    f1c, f20 = struct.unpack_from("<2f", img, a + 0x1c)
    # +0x2c: the race HUD's icon (loader 0x464b3a, slots 0x2b+i)
    sprite, icon, puppet = struct.unpack_from("<3i", img, a + 0x28)
    # float1c: display-pod scale (AnimateDisplayPod 0x43386b, used only inside 0.3..5)
    return {"id": pid, "pod": pod, "alt": alt, "name": cstr(name), "last": cstr(last),
            "pod_scale": round(f1c, 6), "scale": round(f20, 6), "sprite": sprite,
            "icon": icon, "puppet": puppet}


out = [entry(i) for i in range(23)]
for k, (b, patch_words) in enumerate(SECRET_OVERRIDES):
    for addr, val in patch_words.items():
        struct.pack_into("<I", img, addr - base, val)
    e = entry(b)
    e["id"], e["base"] = 23 + k, b
    out.append(e)
dst = os.path.join(DATA, "pod_data.json")
with open(dst, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=0)
print(len(out), "racers", [(r["id"], r["pod"], r["alt"], r["puppet"], r["pod_scale"], r["scale"]) for r in out])
