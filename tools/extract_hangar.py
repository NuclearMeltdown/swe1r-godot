"""Extracts the hangar (front end) tables of SWEP1RCR.EXE into game/data/hangar.json.

Usage: venv/Scripts/python -I extract_hangar.py <exe>
- cameras: maybeUICameraPlacements 0x4c4010, 40 x (eye xyz, look-at xyz, unk1, unk2), Z-up
- watto_eye: swrObjHang_wattoCounterEyePos 0x4c4558
- tracks: g_aTrackInfos 0x4bfee8, 25 x (track model, spline, number in planet, planet, favourite)
- circuit_sizes: g_aTracksInCircuits 0x4bfee0; circuit_tracks: g_aTrackIDs 0x4c0018 (circuit * 7 + i)
Local only.
"""
import json, os, struct, sys
import pefile
DATA = os.environ.get("EOR_DATA") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game", "data")

pe = pefile.PE(sys.argv[1])
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()


def at(addr, fmt):
    return struct.unpack_from(fmt, img, addr - base)


cams = []
for i in range(40):
    v = at(0x4c4010 + i * 0x20, "<6f2I")
    cams.append({"eye": [round(x, 4) for x in v[0:3]], "at": [round(x, 4) for x in v[3:6]],
                 "unk": [v[6], v[7]]})
tracks = []
for i in range(25):
    model, spline = at(0x4bfee8 + i * 12, "<2i")
    num, planet, fav = img[0x4bfee8 + i * 12 + 8 - base:0x4bfee8 + i * 12 + 11 - base]
    tracks.append({"model": model, "spline": spline, "number": num, "planet": planet, "favourite": fav})
out = {"cameras": cams, "watto_eye": [round(x, 4) for x in at(0x4c4558, "<3f")], "tracks": tracks,
       "circuit_sizes": list(img[0x4bfee0 - base:0x4bfee4 - base]),
       "circuit_tracks": list(at(0x4c0018, "<28i"))}
dst = os.path.join(DATA, "hangar.json")
with open(dst, "w", encoding="utf-8") as f:
    json.dump(out, f, indent=0)
for i, c in enumerate(cams):
    print(i, c["eye"], c["at"], c["unk"])
print(out["watto_eye"])
for i, t in enumerate(tracks):
    print(i, t)
