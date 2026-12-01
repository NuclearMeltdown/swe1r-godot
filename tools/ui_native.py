"""Builds game/data/ui_pc.json from the PC menu layout schema and the user's own EXE + images.

Usage: venv/Scripts/python -I ui_native.py <exe> <out.json> [roots...]
Validates SWEP1RCR.EXE (Steam, GOG, or compatible PC build) via unencrypted PE sections, resolves
.data strings (credits names) and image/sprite dimensions from the user's extracted files,
and writes game/data/ui_pc.json locally. Zero .text execution or copyright text is shipped.
"""
from __future__ import annotations

import copy
import json
import os
import pathlib
import struct
import sys
import pefile

TOOLS = pathlib.Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import exe_compat  # noqa: E402

DATA = pathlib.Path(os.environ.get("EOR_DATA") or TOOLS.parent / "game" / "data")


def read_cstr(img: bytes, base: int, va_hex: str) -> str:
    va = int(va_hex, 16)
    off = va - base
    end = img.find(b"\x00", off)
    return img[off:end].decode("latin-1") if end >= 0 else ""


def read_image_size(tex: str | int, tgas: dict[str, pathlib.Path], sprites_dir: pathlib.Path) -> list[int] | None:
    if isinstance(tex, str):
        p = tgas.get(tex.lower())
        if p and p.is_file():
            hdr = p.read_bytes()[:18]
            if len(hdr) >= 16:
                w, h = struct.unpack_from("<2H", hdr, 12)
                return [w, h]
        return None
    p = sprites_dir / ("%03d.png" % int(tex))
    if p.is_file():
        hdr = p.read_bytes()[:24]
        if len(hdr) >= 24:
            w, h = struct.unpack(">2I", hdr[16:24])
            return [w, h]
    return None


def materialize(node: dict, img: bytes, base: int, tgas: dict[str, pathlib.Path], sprites_dir: pathlib.Path) -> None:
    cstrs = node.pop("exe_cstr", None)
    if isinstance(cstrs, dict):
        for field, va_hex in cstrs.items():
            node[field] = read_cstr(img, base, va_hex)

    for key in ("sprites", "focusSprites"):
        if key not in node:
            continue
        for sp in node[key]:
            wh = read_image_size(sp.get("tex", 0), tgas, sprites_dir)
            if wh:
                sp["texSize"] = wh

    for child in node.get("children", []):
        materialize(child, img, base, tgas, sprites_dir)


def main() -> int:
    if len(sys.argv) < 3:
        raise SystemExit("Usage: ui_native.py <exe> <out.json> [roots...]")
    exe_path = pathlib.Path(sys.argv[1])
    out_path = pathlib.Path(sys.argv[2])

    compat = exe_compat.check_exe(exe_path)
    if not compat["ok"]:
        raise SystemExit(f"Unsupported SWEP1RCR.EXE: {compat['reason']} ({exe_path})")

    pe = pefile.PE(str(exe_path), fast_load=True)
    base = pe.OPTIONAL_HEADER.ImageBase
    img = pe.get_memory_mapped_image()

    # Locate data/images (handling standard, Steam+MrGameFixer, or converted data/ui_images).
    images_dir = exe_compat.child_icase(exe_compat.child_icase(exe_path.parent, "data"), "images")
    if not images_dir.is_dir():
        images_dir = exe_compat.child_icase(exe_compat.child_icase(exe_path.parent.parent.parent, "data"), "images")
    if not images_dir.is_dir():
        images_dir = out_path.parent / "ui_images"
    tgas = {p.stem.lower(): p for p in images_dir.glob("*")} if images_dir.is_dir() else {}
    sprites_dir = out_path.parent / "sprites"

    tree = copy.deepcopy(json.loads((TOOLS / "pc_ui_layout.json").read_text(encoding="utf-8")))
    materialize(tree, img, base, tgas, sprites_dir)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(tree, indent=0, ensure_ascii=False), encoding="utf-8")
    print(f"wrote {out_path} ({compat['edition']}, {len(tgas)} images)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
