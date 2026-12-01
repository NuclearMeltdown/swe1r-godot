#!/usr/bin/env python3
"""Compatibility checks and source discovery for original PC installations (Steam, GOG, CD).

Never bypasses or unpacks DRM: only unencrypted PE sections (.rdata, .data, .rsrc) are verified
against canonical SHA256 digests and read for static game tables, fonts, texts, and icons.
"""
from __future__ import annotations

import hashlib
from pathlib import Path
import pefile

GOG_SHA1 = "79d3c9014475cd483a74b3979bf92d5f3f7534a9"
STEAM_SHA1 = "d69592e87c7358260d9ac46a01b09cff8f725241"

SECTION_SHA256 = {
    ".rdata": "12ef519342057adb256cedd1f3268b5ce26fe98a50a5bc8be1f8e34071710491",
    ".data": "3d194a6bab608f900f56f79e412f9ca34e215f2c27f984d0a5fd5a09ea41975d",
    ".rsrc": "6f2d46b40a008dfe385f92b2d321a51d61cc9f151583d8b492ee4bf4aec3fd69",
}

BLOCKS = [
    "out_modelblock.bin",
    "out_splineblock.bin",
    "out_spriteblock.bin",
    "out_textureblock.bin",
]


def child_icase(parent: Path, name: str) -> Path:
    """Resolve child path case-insensitively on POSIX while preserving Windows speed."""
    direct = parent / name
    if direct.exists():
        return direct
    for p in parent.iterdir() if parent.is_dir() else []:
        if p.name.casefold() == name.casefold():
            return p
    return direct


def check_exe(exe_path: Path) -> dict:
    """Validate an SWEP1RCR.EXE by verifying its unencrypted data/resource PE sections."""
    exe_path = exe_path.expanduser()
    if not exe_path.is_file():
        return {"ok": False, "edition": "missing", "sha1": "", "path": str(exe_path),
                "reason": "SWEP1RCR.EXE not found"}
    try:
        raw = exe_path.read_bytes()
        sha1 = hashlib.sha1(raw).hexdigest()
        pe = pefile.PE(data=raw, fast_load=True)
    except Exception as exc:
        return {"ok": False, "edition": "invalid", "sha1": "", "path": str(exe_path),
                "reason": f"Invalid PE binary: {exc}"}

    secs = {}
    has_bind = False
    for sec in pe.sections:
        name = sec.Name.rstrip(b"\x00").decode("ascii", "replace")
        if name == ".bind":
            has_bind = True
        if name in SECTION_SHA256:
            secs[name] = hashlib.sha256(sec.get_data()).hexdigest()

    mismatches = [k for k, v in SECTION_SHA256.items() if secs.get(k) != v]
    if mismatches:
        return {
            "ok": False,
            "edition": "unsupported",
            "sha1": sha1,
            "path": str(exe_path.resolve()),
            "reason": f"Section mismatch: {', '.join(mismatches)}",
        }

    if sha1 == GOG_SHA1:
        edition = "gog"
    elif sha1 == STEAM_SHA1 or has_bind:
        edition = "steam"
    else:
        edition = "pc-compatible"

    return {
        "ok": True,
        "edition": edition,
        "sha1": sha1,
        "path": str(exe_path.resolve()),
        "reason": "",
    }


def find_compatible_exe(folder: Path) -> dict:
    """Find a compatible SWEP1RCR.EXE in a game root or wrapped subfolder (e.g. Steam/mod launcher)."""
    folder = folder.expanduser().resolve()
    candidates = [
        child_icase(folder, "SWEP1RCR.EXE"),
        child_icase(child_icase(child_icase(folder, "mrgamefixer_data"), "bin"), "SWEP1RCR.EXE"),
    ]
    # Also handle the case where a user selects the mrgamefixer_data/bin directory directly.
    if folder.name.casefold() == "bin" and folder.parent.name.casefold() == "mrgamefixer_data":
        candidates.append(child_icase(folder.parent.parent, "SWEP1RCR.EXE"))

    seen = set()
    first_bad = None
    for cand in candidates:
        key = str(cand).casefold()
        if key in seen:
            continue
        seen.add(key)
        res = check_exe(cand)
        if res["ok"]:
            return res
        if first_bad is None and cand.is_file():
            first_bad = res

    return first_bad or check_exe(candidates[0])


def resolve_source(folder: Path) -> dict:
    """Resolve data/ assets and compatible SWEP1RCR.EXE for a GOG, Steam, or CD install."""
    root = folder.expanduser().resolve()
    # Allow selecting mrgamefixer_data/bin by walking back up to game root when data/lev01 sits above.
    if not child_icase(root, "data").is_dir() and root.name.casefold() == "bin":
        up = root.parent.parent
        if child_icase(up, "data").is_dir():
            root = up

    data = child_icase(root, "data")
    lev = child_icase(data, "lev01")
    missing = [name for name in BLOCKS if not child_icase(lev, name).is_file()]
    if not child_icase(data, "Sounds.map").is_file():
        missing.append("data/Sounds.map")

    exe_info = find_compatible_exe(root)
    if not exe_info["ok"] and exe_info["edition"] == "missing":
        missing.append("SWEP1RCR.EXE")

    assets_ready = not any(x != "SWEP1RCR.EXE" for x in missing)
    supported = assets_ready and exe_info["ok"]
    return {
        "path": str(root),
        "exe": exe_info["path"] if exe_info["ok"] else str(child_icase(root, "SWEP1RCR.EXE")),
        "sha1": exe_info["sha1"],
        "edition": exe_info["edition"] if assets_ready else "incomplete",
        "missing": missing,
        "supported": supported,
        "assets_ready": assets_ready,
    }
