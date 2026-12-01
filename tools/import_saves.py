#!/usr/bin/env python3
"""Non-destructive importer for original SWE1R PC save files (*.sav and tgfd.dat).

Reads original saves strictly read-only from an original installation or custom save folder and
copies them into Godot's user:// directory where GameState loads them natively. Existing port
profiles (.json/.sav) and global records (tgfd.json/tgfd.dat) are never overwritten by default.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import struct
import sys

SAVE_MAGIC = 0x10003
SAVE_PROFILE_SIZE = 0x50
SAVE_IMAGE_SIZE = 0xFD4
APP_NAME = "Episode One Racer"


def sanitize_filename(name: str) -> str:
    """Match Godot String.validate_filename() character sanitization on profile names."""
    return re.sub(r'[:/\\?*"|%<>]', "_", name.strip()).lower()


def godot_user_dir() -> Path:
    """Resolve Godot's user:// folder for config/name='Episode One Racer' across OSes."""
    if os.name == "nt":
        appdata = os.environ.get("APPDATA") or str(Path.home() / "AppData/Roaming")
        return Path(appdata) / "Godot" / "app_userdata" / APP_NAME
    if sys.platform == "darwin":
        return Path.home() / "Library/Application Support/Godot/app_userdata" / APP_NAME
    xdg = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local/share")
    return Path(xdg) / "godot" / "app_userdata" / APP_NAME


def _candidate_dirs(folder: Path) -> list[Path]:
    folder = folder.expanduser().resolve()
    candidates = [
        folder / "data" / "player",
        folder / "DATA" / "PLAYER",
        folder / "mrgamefixer_data" / "bin" / "data" / "player",
        folder / "player",
        folder,
    ]
    if os.name == "nt":
        local = os.environ.get("LOCALAPPDATA")
        if local:
            for base_src in (folder, folder / "mrgamefixer_data" / "bin"):
                parts = base_src.parts
                if len(parts) > 1 and ":" in parts[0]:
                    rel = Path(*parts[1:]) / "data" / "player"
                    candidates.append(Path(local) / "VirtualStore" / rel)
    out: list[Path] = []
    seen: set[str] = set()
    for p in candidates:
        k = str(p).casefold()
        if k not in seen and p.is_dir():
            seen.add(k)
            out.append(p)
    return out


def parse_sav(path: Path) -> dict | None:
    try:
        raw = path.read_bytes()
    except OSError:
        return None
    if len(raw) != 4 + SAVE_PROFILE_SIZE:
        return None
    if struct.unpack_from("<I", raw, 0)[0] != SAVE_MAGIC:
        return None
    name_bytes = raw[4:36]
    zero = name_bytes.find(0)
    if zero >= 0:
        name_bytes = name_bytes[:zero]
    name = name_bytes.decode("latin-1", "replace").strip()
    if not name:
        return None
    pilot = raw[4 + 0x24]
    circuits = raw[4 + 0x28]
    truguts = struct.unpack_from("<i", raw, 4 + 0x38)[0]
    return {
        "name": name,
        "file": str(path),
        "pilot": pilot,
        "truguts": truguts,
        "circuits": circuits,
        "mtime": path.stat().st_mtime,
    }


def is_valid_tgfd(path: Path) -> bool:
    if not path.is_file():
        return False
    try:
        raw = path.read_bytes()
    except OSError:
        return False
    return len(raw) == 4 + SAVE_IMAGE_SIZE and struct.unpack_from("<I", raw, 0)[0] == SAVE_MAGIC


def discover_saves(folder: Path) -> dict:
    dirs = _candidate_dirs(folder)
    profiles_by_key: dict[str, dict] = {}
    tgfd_path: Path | None = None
    tgfd_mtime = -1.0
    first_dir = ""

    for d in dirs:
        try:
            items = list(d.iterdir())
        except OSError:
            continue
        for item in items:
            if not item.is_file():
                continue
            low = item.name.casefold()
            if low.endswith(".sav"):
                parsed = parse_sav(item)
                if not parsed:
                    continue
                if not first_dir:
                    first_dir = str(d)
                key = parsed["name"].casefold()
                if key not in profiles_by_key or parsed["mtime"] > profiles_by_key[key]["mtime"]:
                    profiles_by_key[key] = parsed
            elif low == "tgfd.dat" and is_valid_tgfd(item):
                mt = item.stat().st_mtime
                if tgfd_path is None or mt > tgfd_mtime:
                    tgfd_path = item
                    tgfd_mtime = mt
                    if not first_dir:
                        first_dir = str(d)

    profiles = [
        {k: v for k, v in p.items() if k != "mtime"}
        for p in sorted(profiles_by_key.values(), key=lambda x: x["name"].casefold())
    ]
    return {
        "found": bool(profiles) or tgfd_path is not None,
        "dir": first_dir,
        "profiles": profiles,
        "has_tgfd": tgfd_path is not None,
        "tgfd_file": str(tgfd_path) if tgfd_path else "",
    }


def import_saves(folder: Path, user_dir: Path | None = None, overwrite: bool = False) -> dict:
    discovered = discover_saves(folder)
    dst_root = (user_dir or godot_user_dir()).expanduser().resolve()
    profiles_dir = dst_root / "profiles"
    profiles_dir.mkdir(parents=True, exist_ok=True)

    imported_profiles: list[str] = []
    skipped_profiles: list[str] = []
    for prof in discovered["profiles"]:
        stem = sanitize_filename(prof["name"])
        if not stem:
            continue
        dst_sav = profiles_dir / f"{stem}.sav"
        dst_json = profiles_dir / f"{stem}.json"
        if not overwrite and (dst_sav.exists() or dst_json.exists()):
            skipped_profiles.append(prof["name"])
            continue
        shutil.copy2(prof["file"], dst_sav)
        imported_profiles.append(prof["name"])

    imported_tgfd = False
    skipped_tgfd = False
    if discovered["has_tgfd"] and discovered["tgfd_file"]:
        dst_tgfd = dst_root / "tgfd.dat"
        dst_tgfd_json = dst_root / "tgfd.json"
        if not overwrite and (dst_tgfd.exists() or dst_tgfd_json.exists()):
            skipped_tgfd = True
        else:
            shutil.copy2(discovered["tgfd_file"], dst_tgfd)
            imported_tgfd = True

    return {
        "found": discovered["found"],
        "user_dir": str(dst_root),
        "imported_profiles": imported_profiles,
        "skipped_profiles": skipped_profiles,
        "imported_tgfd": imported_tgfd,
        "skipped_tgfd": skipped_tgfd,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("action", choices=["scan", "import"])
    ap.add_argument("folder", type=Path)
    ap.add_argument("--user-dir", type=Path, default=None)
    ap.add_argument("--overwrite", action="store_true")
    args = ap.parse_args()

    if args.action == "scan":
        print(json.dumps(discover_saves(args.folder), ensure_ascii=False))
        return 0
    res = import_saves(args.folder, user_dir=args.user_dir, overwrite=args.overwrite)
    print(json.dumps(res, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
