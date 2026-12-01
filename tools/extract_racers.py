"""Extract the racer stat table from the original SWEP1RCR.EXE (.data VA 0x4C2BB0)
into game/data/racers.json. Private use only; the output is not distributed.

Usage: venv/Scripts/python -I extract_racers.py <exe>  (after extract_poddata.py, for the names)
"""
import hashlib
import json
import os
import pathlib
import struct
import sys

import pefile

DATA = pathlib.Path(os.environ.get("EOR_DATA") or pathlib.Path(__file__).resolve().parent.parent / "game" / "data")

TABLE_VA = 0x4C2BB0           # 24 rows of 15 float32 in unencrypted .data section
FIELDS = ["traction", "turn_response", "max_turn_rate", "acceleration", "max_speed",
          "air_brake", "deceleration", "boost_thrust", "heat_rate", "cool_rate",
          "hover_height", "repair_rate", "bump_mass", "damage_immunity", "intersect_radius"]
ROWS = 24                     # row i = pod_data id i; row 23 has no pilot

exe_path = pathlib.Path(sys.argv[1])
raw = exe_path.read_bytes()
pe = pefile.PE(data=raw)
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()

pods = json.loads((DATA / "pod_data.json").read_text(encoding="utf-8"))  # extract_poddata.py first
names = {p["id"]: (p["name"] + " " + p["last"]).replace("~~", "").strip() for p in pods}
racers = []
for i in range(ROWS):
    vals = struct.unpack_from("<15f", img, TABLE_VA - base + i * 60)
    row = {"id": i, "name": names.get(i, "")}
    row.update({k: round(v, 4) for k, v in zip(FIELDS, vals)})
    racers.append(row)

out = DATA / "racers.json"
out.parent.mkdir(exist_ok=True)
out.write_text(json.dumps({
    "source": "SWEP1RCR.EXE sha1 " + hashlib.sha1(raw).hexdigest() + " @0x%X" % TABLE_VA,
    "racers": racers}, indent=1))
print("wrote %d racers to %s" % (len(racers), out))
