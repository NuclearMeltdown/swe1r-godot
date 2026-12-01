#!/usr/bin/env python3
"""Bootstrap non-source runtime dependencies for swe1r-godot (Godot engine and WebRTC extension).

Downloads only open-source runtime binaries from their official GitHub releases; never fetches
original game assets or third-party game mods.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import platform
import shutil
import sys
import tempfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
WEBRTC_URL = "https://github.com/godotengine/webrtc-native/releases/download/1.2.2-stable/godot-extension-webrtc_native.zip"
GODOT_VERSION = "4.7.2-stable"
GODOT_WIN_URL = f"https://github.com/godotengine/godot-builds/releases/download/{GODOT_VERSION}/Godot_v{GODOT_VERSION}_win64.exe.zip"


def download_file(url: str, dest: Path) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    req = urllib.request.Request(url, headers={"User-Agent": "swe1r-godot-bootstrap"})
    with urllib.request.urlopen(req, timeout=180) as resp, tmp.open("wb") as out:
        shutil.copyfileobj(resp, out)
    tmp.replace(dest)
    return dest


def ensure_webrtc(root: Path = ROOT, force: bool = False) -> bool:
    addon_dir = root / "game" / "addons" / "webrtc_native"
    lib_dir = addon_dir / "lib"
    sys_name = platform.system().lower()
    if sys_name == "windows":
        sentinel = lib_dir / "libwebrtc_native.windows.template_release.x86_64.dll"
    elif sys_name == "linux":
        sentinel = lib_dir / "libwebrtc_native.linux.template_release.x86_64.so"
    else:
        sentinel = lib_dir
    if not force and sentinel.exists():
        return False

    print(f"Downloading WebRTC native extension ({WEBRTC_URL}) ...", flush=True)
    cache_zip = root / "tools" / "downloads" / "godot-extension-webrtc_native.zip"
    if not cache_zip.is_file() or cache_zip.stat().st_size == 0:
        download_file(WEBRTC_URL, cache_zip)

    with tempfile.TemporaryDirectory(prefix="swe1r-webrtc-") as tmp:
        tmp_path = Path(tmp)
        with zipfile.ZipFile(cache_zip) as zf:
            zf.extractall(tmp_path)
        extracted_addon = tmp_path / "addons" / "webrtc_native"
        if not extracted_addon.is_dir():
            extracted_addon = next((p for p in tmp_path.rglob("webrtc_native") if p.is_dir()), None)
        if not extracted_addon:
            raise FileNotFoundError("webrtc_native folder not found inside downloaded archive.")
        lib_dir.mkdir(parents=True, exist_ok=True)
        src_lib = extracted_addon / "lib"
        if src_lib.is_dir():
            shutil.copytree(src_lib, lib_dir, dirs_exist_ok=True)
        for item in extracted_addon.iterdir():
            if item.is_file() and (item.name.startswith("LICENSE") or item.suffix.startswith(".gdextension")):
                shutil.copy2(item, addon_dir / item.name)
    print("WebRTC native extension ready.", flush=True)
    return True


def ensure_godot_windows(root: Path = ROOT, force: bool = False) -> bool:
    if platform.system().lower() != "windows":
        return False
    engine_dir = root / "engine"
    exe = engine_dir / f"Godot_v{GODOT_VERSION}_win64.exe"
    if not force and exe.is_file():
        return False
    engine_dir.mkdir(parents=True, exist_ok=True)
    (engine_dir / "._sc_").touch()
    print(f"Downloading portable Godot {GODOT_VERSION} ...", flush=True)
    with tempfile.TemporaryDirectory(prefix="swe1r-godot-") as tmp:
        archive = Path(tmp) / "godot.zip"
        download_file(GODOT_WIN_URL, archive)
        with zipfile.ZipFile(archive) as zf:
            zf.extractall(engine_dir)
    print("Godot engine ready.", flush=True)
    return True


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--webrtc", action="store_true", help="Ensure game/addons/webrtc_native/lib binaries exist")
    ap.add_argument("--godot", action="store_true", help="Ensure portable Godot Win64 binary exists in engine/")
    ap.add_argument("--all", action="store_true", help="Ensure both Godot and WebRTC binaries exist")
    args = ap.parse_args()
    if args.all or (not args.webrtc and not args.godot):
        ensure_godot_windows()
        ensure_webrtc()
    else:
        if args.godot:
            ensure_godot_windows()
        if args.webrtc:
            ensure_webrtc()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
