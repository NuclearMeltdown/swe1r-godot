"""Writes game/data/sounds/ambient.json: the ambient sound zones of swrSound_UpdateEngineAudio
0x427b20, per planet * 3 + track (swrSfxPreloadSets 0x4b8fa8; track 3: planet 1 -> 0x4b8928,
planet 4 -> 0x4b8cc8). A zone is [start, end, bank slot, flags], start/end as lap progress
(end < start wraps over the line); flags bit 0 = random one-shots instead of a loop.
Run: venv/Scripts/python -I extract_ambient.py < /dev/null"""
import json, os, pathlib, struct, sys
import pefile

ROOT = pathlib.Path(__file__).resolve().parent.parent
DATA = pathlib.Path(os.environ.get("EOR_DATA") or ROOT / "game" / "data")
EXE = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else (os.environ.get("EOR_EXE") or r"C:\GOG Games\STAR WARS Racer\SWEP1RCR.EXE"))
pe = pefile.PE(str(EXE))
img = pe.get_memory_mapped_image()
base = pe.OPTIONAL_HEADER.ImageBase


def rd(fmt, va):
    return struct.unpack_from(fmt, img, va - base)


def zones(ptr):
    out = []
    while ptr:
        s, e = rd("<ff", ptr)
        if s < 0:
            break
        out.append([round(s, 6), round(e, 6), rd("<h", ptr + 8)[0], rd("<B", ptr + 10)[0]])
        ptr += 12
    return out


sets = [zones(rd("<I", 0x4b8fa8 + 4 * k)[0]) for k in range(24)]
data = {"sets": sets, "track3": {"1": zones(0x4b8928), "4": zones(0x4b8cc8)}}
out = DATA / "sounds" / "ambient.json"
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(data))
print(out, sum(len(s) for s in sets), "zones")
