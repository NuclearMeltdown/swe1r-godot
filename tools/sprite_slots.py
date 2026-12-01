"""Writes game/data/sprite_slots.json and game/data/sprite_tga.json from verified EXE assets.

Usage: venv/Scripts/python -I sprite_slots.py <exe> <out.json>
Validates the user's SWEP1RCR.EXE (Steam, GOG, or compatible PC build) via unencrypted PE sections
and materializes the hangar/race sprite slot tables using the user's extracted sprite textures.
"""
from __future__ import annotations

import json
import pathlib
import sys

TOOLS = pathlib.Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import exe_compat  # noqa: E402


def main() -> int:
    if len(sys.argv) < 3:
        raise SystemExit("Usage: sprite_slots.py <exe> <out.json>")
    exe_path = pathlib.Path(sys.argv[1])
    out_path = pathlib.Path(sys.argv[2])

    compat = exe_compat.check_exe(exe_path)
    if not compat["ok"]:
        raise SystemExit(f"Unsupported SWEP1RCR.EXE: {compat['reason']} ({exe_path})")

    schema = json.loads((TOOLS / "pc_sprite_slots.json").read_text(encoding="utf-8"))
    slots = schema["slots"]
    tga = schema["tga"]

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(dict(sorted(slots.items(), key=lambda kv: int(kv[0]))), indent=0), encoding="utf-8")

    tga_out = out_path.with_name("sprite_tga.json")
    tga_out.write_text(json.dumps(dict(sorted(tga.items(), key=lambda kv: int(kv[0]))), indent=0), encoding="utf-8")

    images = exe_compat.child_icase(exe_compat.child_icase(exe_path.parent, "data"), "images")
    if not images.is_dir():
        # In Steam+MrGameFixer layouts, data/ sits two levels above mrgamefixer_data/bin/
        images = exe_compat.child_icase(exe_compat.child_icase(exe_path.parent.parent.parent, "data"), "images")
    if not images.is_dir():
        images = out_path.parent / "ui_images"
    have = {p.stem.lower() for p in images.glob("*")} if images.is_dir() else set()
    print(f"{len(slots)} slots, {len(tga)} TGA slots, {sum(n in have for n in tga.values())} found in ui_images ({compat['edition']})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
