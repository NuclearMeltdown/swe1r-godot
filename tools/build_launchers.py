#!/usr/bin/env python3
"""Build single-executable release launcher assets (official Godot badge + SWE1R-Godot.exe).

Extracts the official Godot Engine icon (CC-BY 4.0) from engine/Godot_v4.7.2-stable_win64.exe
and compiles tools/launcher/swe1r_launcher_win.c statically (/MT, /SUBSYSTEM:WINDOWS) with MSVC
into tools/build/SWE1R-Godot.exe.
"""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
ASSETS_DIR = ROOT / "tools" / "assets"
LAUNCHER_DIR = ROOT / "tools" / "launcher"
BUILD_DIR = ROOT / "tools" / "build"
ENGINE_EXE = ROOT / "engine" / "Godot_v4.7.2-stable_win64.exe"
BADGE_PNG = ASSETS_DIR / "godot_badge.png"
LAUNCHER_ICO = ASSETS_DIR / "godot_launcher.ico"
OUT_EXE = BUILD_DIR / "SWE1R-Godot.exe"


def extract_godot_icons(engine_exe: Path = ENGINE_EXE) -> tuple[Path, Path]:
    """Extract raw multi-size ICO and 256x256 RGBA PNG from portable Godot Windows EXE."""
    import pefile  # local venv dependency

    if not engine_exe.is_file():
        raise FileNotFoundError(f"Godot engine binary not found: {engine_exe}")

    pe = pefile.PE(str(engine_exe))
    resources: dict[tuple[int, int], bytes] = {}
    for kind in pe.DIRECTORY_ENTRY_RESOURCE.entries:
        if kind.id not in (3, 14):
            continue
        for entry in kind.directory.entries:
            val = entry.directory.entries[0].data.struct
            resources[(kind.id, entry.id)] = pe.get_data(val.OffsetToData, val.Size)

    groups = sorted((key[1], data) for key, data in resources.items() if key[0] == 14)
    if not groups:
        raise ValueError(f"No RT_GROUP_ICON resource found in {engine_exe}")

    group = groups[0][1]
    count = struct.unpack_from("<H", group, 4)[0]
    entries = [struct.unpack_from("<BBBBHHIH", group, 6 + i * 14) for i in range(count)]
    images = [resources[(3, entry[-1])] for entry in entries]

    ico = bytearray(struct.pack("<HHH", 0, 1, count))
    offset = 6 + count * 16
    for entry, data in zip(entries, images):
        ico.extend(struct.pack("<BBBBHHII", *entry[:6], len(data), offset))
        offset += len(data)
    for data in images:
        ico.extend(data)

    png_best = None
    best_dim = -1
    for entry, data in zip(entries, images):
        if data.startswith(b"\x89PNG\r\n\x1a\n"):
            dim = (entry[0] or 256) * (entry[1] or 256)
            if dim > best_dim:
                best_dim = dim
                png_best = data
    if png_best is None:
        sys.path.insert(0, str(ROOT / "tools"))
        import extract_icon  # noqa: E402
        largest = max(range(count), key=lambda i: ((entries[i][0] or 256) * (entries[i][1] or 256), entries[i][5]))
        png_best = extract_icon.dib_png(images[largest])

    ASSETS_DIR.mkdir(parents=True, exist_ok=True)
    LAUNCHER_ICO.write_bytes(bytes(ico))
    BADGE_PNG.write_bytes(png_best)
    return BADGE_PNG, LAUNCHER_ICO


def _find_vcvars64() -> Path:
    pf86 = os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")
    vswhere = Path(pf86) / "Microsoft Visual Studio" / "Installer" / "vswhere.exe"
    if not vswhere.is_file():
        raise FileNotFoundError(f"vswhere.exe not found: {vswhere}")
    res = subprocess.run(
        [
            str(vswhere),
            "-latest",
            "-products", "*",
            "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
            "-property", "installationPath",
        ],
        capture_output=True, text=True, check=True,
    )
    inst = res.stdout.strip().splitlines()[0] if res.stdout.strip() else ""
    if not inst:
        raise RuntimeError("No Visual Studio installation with C++ x64 build tools found.")
    vcvars = Path(inst) / "VC" / "Auxiliary" / "Build" / "vcvars64.bat"
    if not vcvars.is_file():
        raise FileNotFoundError(f"vcvars64.bat not found: {vcvars}")
    return vcvars


def build_win_launcher() -> Path:
    """Compile SWE1R-Godot.exe statically with embedded Godot icon & version resource."""
    import tempfile

    vcvars = _find_vcvars64()
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    c_src = LAUNCHER_DIR / "swe1r_launcher_win.c"
    rc_src = LAUNCHER_DIR / "swe1r_launcher_win.rc"
    res_out = BUILD_DIR / "swe1r_launcher_win.res"
    obj_out = BUILD_DIR / "swe1r_launcher_win.obj"

    script_body = "\r\n".join([
        "@echo off",
        f'call "{vcvars}" >nul || exit /b 1',
        f'rc /nologo /fo "{res_out}" "{rc_src}" || exit /b 1',
        f'cl /nologo /O2 /W4 /MT /DUNICODE /D_UNICODE /Fo"{obj_out}" "{c_src}" "{res_out}" /link /SUBSYSTEM:WINDOWS /OUT:"{OUT_EXE}" user32.lib shell32.lib || exit /b 1',
    ]) + "\r\n"
    with tempfile.TemporaryDirectory() as tmpdir:
        bat = Path(tmpdir) / "build_win_launcher.cmd"
        bat.write_text(script_body, encoding="utf-8")
        proc = subprocess.run(["cmd.exe", "/d", "/c", str(bat)], cwd=str(ROOT), capture_output=True, text=True)
    if proc.stdout:
        print(proc.stdout.strip())
    if proc.stderr:
        print(proc.stderr.strip(), file=sys.stderr)
    if proc.returncode != 0 or not OUT_EXE.is_file():
        raise RuntimeError(f"MSVC build of SWE1R-Godot.exe failed (rc={proc.returncode})")
    return OUT_EXE


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--refresh-icons", action="store_true", help="Re-extract Godot icon PNG and ICO from engine EXE")
    parser.add_argument("--icons-only", action="store_true", help="Only extract icon assets without compiling EXE")
    args = parser.parse_args()

    if args.refresh_icons or not BADGE_PNG.is_file() or not LAUNCHER_ICO.is_file():
        badge, ico = extract_godot_icons()
        print(f"icons : {badge} ({badge.stat().st_size} B), {ico} ({ico.stat().st_size} B)")
    if not args.icons_only:
        exe = build_win_launcher()
        print(f"win64 : {exe} ({exe.stat().st_size} B)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
