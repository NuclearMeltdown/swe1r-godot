#!/usr/bin/env python3
"""Export clean-room game.pck and patcher.pck and audit PCK headers for zero original data."""
from __future__ import annotations

import argparse
from pathlib import Path
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
PACKS_DIR = TOOLS / "build" / "packs"
GODOT_EDITOR = ROOT / "engine" / "Godot_v4.7.2-stable_win64_console.exe"


def read_pck_entries(pck_path: Path) -> list[str]:
    """Parse Godot PCK (v1/v2/v3) header and return all packed `res://...` paths."""
    with pck_path.open("rb") as f:
        magic = f.read(4)
        if magic != b"GDPC":
            raise ValueError(f"Not a Godot PCK file: {pck_path} (magic={magic!r})")
        pack_ver = struct.unpack("<I", f.read(4))[0]
        _ver = struct.unpack("<III", f.read(12))
        if pack_ver >= 2:
            flags = struct.unpack("<I", f.read(4))[0]
            _file_base = struct.unpack("<Q", f.read(8))[0]
        if pack_ver >= 3:
            _dir_offset = struct.unpack("<Q", f.read(8))[0]
        f.read(16 * 4)  # reserved[16]
        if pack_ver >= 3:
            f.seek(_dir_offset)
        count = struct.unpack("<I", f.read(4))[0]
        entries: list[str] = []
        for _ in range(count):
            plen = struct.unpack("<I", f.read(4))[0]
            path = f.read(plen).rstrip(b"\x00").decode("utf-8", errors="replace")
            _offset, _size = struct.unpack("<QQ", f.read(16))
            f.read(16)  # md5
            if pack_ver >= 2:
                f.read(4)  # entry flags
            entries.append(path)
    return entries


def audit_pck(pck_path: Path, required: list[str], forbidden_prefixes: tuple[str, ...]) -> list[str]:
    entries = [e.removeprefix("res://") for e in read_pck_entries(pck_path)]
    entry_set = set(entries)
    for req in required:
        key = req.removeprefix("res://")
        if key not in entry_set:
            raise AssertionError(f"Missing expected entry {req!r} inside {pck_path.name}")
    norm_forbidden = tuple(px.removeprefix("res://") for px in forbidden_prefixes)
    leaks = [p for p in entries if any(p.startswith(px) for px in norm_forbidden)]
    if leaks:
        raise AssertionError(f"Forbidden original/private files leaked into {pck_path.name}: {leaks[:10]}")
    return entries


def export_pack(project_dir: Path, out_pck: Path, editor: Path = GODOT_EDITOR, preset: str = "Windows Desktop") -> Path:
    if not editor.is_file():
        raise FileNotFoundError(f"Godot console editor binary missing: {editor}")
    out_pck.parent.mkdir(parents=True, exist_ok=True)
    imp = subprocess.run(
        [str(editor), "--headless", "--path", str(project_dir), "--import"],
        cwd=str(ROOT), capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    if imp.returncode != 0:
        raise RuntimeError(f"Import failed for {project_dir.name} (rc={imp.returncode}):\n{imp.stdout}\n{imp.stderr}")
    tmp = out_pck.with_name(f"{out_pck.stem}.tmp.pck")
    if tmp.exists():
        tmp.unlink()
    cmd = [str(editor), "--headless", "--path", str(project_dir), "--export-pack", preset, str(tmp)]
    proc = subprocess.run(cmd, cwd=str(ROOT), capture_output=True, text=True, encoding="utf-8", errors="replace")
    if proc.returncode != 0 or not tmp.is_file():
        raise RuntimeError(f"Export failed for {project_dir.name} (rc={proc.returncode}):\n{proc.stdout}\n{proc.stderr}")
    tmp.replace(out_pck)
    return out_pck


def build_all(out_dir: Path = PACKS_DIR, editor: Path = GODOT_EDITOR) -> dict[str, dict]:
    if str(TOOLS) not in sys.path:
        sys.path.insert(0, str(TOOLS))
    import fetch_export_templates  # noqa: E402

    fetch_export_templates.fetch_templates()

    game_pck = export_pack(ROOT / "game", out_dir / "game.pck", editor=editor)
    game_entries = audit_pck(
        game_pck,
        required=["scenes/start.tscn.remap", "scripts/data_paths.gd.remap", "locales/de.json", "shaders/motion_blur.glsl.import"],
        forbidden_prefixes=("data/", "tests/"),
    )

    patcher_pck = export_pack(ROOT / "patcher", out_dir / "patcher.pck", editor=editor)
    patcher_entries = audit_pck(
        patcher_pck,
        required=["main.tscn.remap", "main.gd.remap", "icon.png"],
        forbidden_prefixes=("data/",),
    )
    return {
        "game": {"path": str(game_pck), "bytes": game_pck.stat().st_size, "entries": len(game_entries)},
        "patcher": {"path": str(patcher_pck), "bytes": patcher_pck.stat().st_size, "entries": len(patcher_entries)},
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=PACKS_DIR)
    parser.add_argument("--editor", type=Path, default=GODOT_EDITOR)
    args = parser.parse_args()
    res = build_all(args.out_dir.resolve(), args.editor.resolve())
    for k, info in res.items():
        print(f"pack {k}: {info['path']} ({info['entries']} entries, {info['bytes'] / 1048576:.2f} MiB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
