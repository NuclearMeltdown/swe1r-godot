#!/usr/bin/env python3
"""Build clean, asset-free release archives for swe1r-godot (Windows x64 ZIP and Linux x86_64 tar.gz).

Windows ZIP includes portable Godot 4.7.2 + Win64 WebRTC native DLLs + single launcher SWE1R-Godot.exe (zero .bat files).
Linux/Steam Deck tar.gz includes Linux x86_64 WebRTC .so libraries + single entry point SWE1R-Godot (zero .sh clutter).
Both contain ZERO original LucasArts assets/code, ZERO pre-bundled HD packs (optional via GUI checkbox),
and ZERO personal local paths.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
from pathlib import Path
import re
import tarfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TOP = "swe1r-godot"
VERSION_FILE = ROOT / "VERSION"
DEFAULT_VERSION = ("v" + VERSION_FILE.read_text(encoding="utf-8").strip()) if VERSION_FILE.is_file() else "v0.2.3"

COMMON_ROOT_FILES = [
    ".gitignore",
    "LICENSE",
    "README.md",
    "VERSION",
]

WIN_ROOT_FILES = [
    "tools/build/SWE1R-Godot.exe",
]

ARCHIVE_REMAP = {
    "tools/build/SWE1R-Godot.exe": "SWE1R-Godot.exe",
    "engine/editor_data/export_templates/4.7.2.stable/windows_release_x86_64.exe": "engine/SWE1R-Godot-Runtime.exe",
    "tools/build/packs/game.pck": "engine/game.pck",
    "tools/build/packs/patcher.pck": "engine/patcher.pck",
}

WIN_EXTRA_COPIES = {
    "game/addons/webrtc_native/lib/libwebrtc_native.windows.template_release.x86_64.dll":
        "engine/libwebrtc_native.windows.template_release.x86_64.dll",
}

LINUX_EXTRA_COPIES = {
    "game/addons/webrtc_native/lib/libwebrtc_native.linux.template_release.x86_64.so":
        "engine/libwebrtc_native.linux.template_release.x86_64.so",
}

LINUX_ROOT_FILES = [
    "SWE1R-Godot",
    "docs/steam-deck.md",
]

WIN_ENGINE_FILES = [
    "engine/._sc_",
    "engine/editor_data/export_templates/4.7.2.stable/windows_release_x86_64.exe",
    "tools/build/packs/game.pck",
    "tools/build/packs/patcher.pck",
]

LINUX_ENGINE_FILES = [
    "engine/._sc_",
    "tools/build/packs/game.pck",
    "tools/build/packs/patcher.pck",
]

PATCHER_FILES = [
    "patcher/project.godot",
    "patcher/export_presets.cfg",
    "patcher/main.tscn",
    "patcher/main.gd",
    "patcher/main.gd.uid",
    "patcher/icon.png",
    "patcher/icon.ico",
]

SERVER_FILES = [
    "server/worker/package.json",
    "server/worker/package-lock.json",
    "server/worker/README.md",
    "server/worker/wrangler.toml",
    "server/worker/src/index.js",
    "server/worker/test/smoke.mjs",
]

TOOLS_ALLOW = [
    "requirements.txt",
    "de_taunts.json",
    "pc_sprite_slots.json",
    "pc_ui_layout.json",
    "bootstrap.py",
    "build_launchers.py",
    "build_packs.py",
    "compose_steam_artwork.gd",
    "fetch_export_templates.py",
    "launcher/swe1r_launcher_win.c",
    "launcher/swe1r_launcher_win.rc",
    "assets/godot_badge.png",
    "assets/patcher_icon.png",
    "assets/patcher_icon.ico",
    "exe_compat.py",
    "convert_videos.ps1",
    "convert_znm.py",
    "setup_data.py",
    "install_port.py",
    "import_hd.py",
    "import_saves.py",
    "import_language_pack.py",
    "package_deck.py",
    "package_dev.py",
    "package_release.py",
    "export_public_repo.py",
    "updater.py",
    "extract_ambient.py",
    "extract_hangar.py",
    "extract_icon.py",
    "extract_lightstreaks.py",
    "extract_poddata.py",
    "extract_racers.py",
    "extract_taunts.py",
    "extract_upgrades.py",
    "import_de_taunts.py",
    "import_fonts.py",
    "import_model.py",
    "import_sounds.py",
    "import_sprites.py",
    "import_texts.py",
    "import_track.py",
    "display_pod.py",
    "model_data.py",
    "sprite_slots.py",
    "steam_shortcut.py",
    "text_ids.py",
    "ui_native.py",
    "tests/test_import_texts.py",
    "tests/test_installer.py",
]

FORBIDDEN_PARTS = {
    ".godot",
    "editor_data",
    "venv",
    "node_modules",
    ".wrangler",
    "SW_RACER_RE",
    "downloads",
    "fixtures",
    "__pycache__",
    "data",
}

FORBIDDEN_EXTS = {".sav", ".dat", ".wav", ".mp3", ".ogv", ".import", ".bin", ".7z", ".zip", ".bat", ".sh"}

TEXT_EXTS = {
    ".py", ".gd", ".tscn", ".md", ".sh", ".json", ".js", ".c", ".rc",
    ".toml", ".txt", ".glsl", ".cfg", ".gdshader", ".gdshaderinc", ".gdextension", ".uid", ".ps1",
}
TEXT_NAMES = {"project.godot", ".gitignore", "LICENSE", "VERSION", "SWE1R-Godot"}
PRIVACY_NEEDLES_HEX = ("616c6578616e646572", "616c657868", "6869727468", "676d61696c")
PRIVACY_RE = re.compile("|".join(bytes.fromhex(h).decode() for h in PRIVACY_NEEDLES_HEX), re.IGNORECASE)


def require_file(rel: str) -> Path:
    p = ROOT / rel
    if not p.is_file():
        raise FileNotFoundError(f"Required package file missing: {rel}")
    return p


def is_allowed_webrtc(rel: str, target_os: str) -> bool:
    if not rel.startswith("game/addons/webrtc_native/"):
        return False
    if "/lib/" not in rel:
        return True
    name = Path(rel).name
    if target_os == "windows":
        return name.startswith("libwebrtc_native.windows.") and name.endswith(".dll")
    if target_os == "linux":
        return name.startswith("libwebrtc_native.linux.") and name.endswith(".x86_64.so")
    return False


def collect_files(target_os: str) -> list[Path]:
    out: list[Path] = []
    root_list = list(COMMON_ROOT_FILES) + (WIN_ROOT_FILES + WIN_ENGINE_FILES if target_os == "windows" else LINUX_ROOT_FILES + LINUX_ENGINE_FILES)
    for rel in root_list + PATCHER_FILES + SERVER_FILES:
        out.append(require_file(rel))

    out.append(require_file("game/project.godot"))
    out.append(require_file("game/export_presets.cfg"))
    out.append(require_file("game/icon.png"))
    for sub in ["game/scenes", "game/scripts", "game/shaders", "game/locales", "game/addons/webrtc_native"]:
        base = ROOT / sub
        for path in sorted(base.rglob("*")):
            if not path.is_file():
                continue
            rel = path.relative_to(ROOT).as_posix()
            if path.suffix == ".import" or "__pycache__" in path.parts:
                continue
            if sub == "game/addons/webrtc_native" and not is_allowed_webrtc(rel, target_os):
                continue
            out.append(path)

    for rel in TOOLS_ALLOW:
        out.append(require_file(f"tools/{rel}"))

    return out


def validate_entry(path: Path, target_os: str) -> None:
    rel = path.relative_to(ROOT).as_posix()
    arc_rel = ARCHIVE_REMAP.get(rel, rel)
    parts = set(Path(arc_rel).parts)
    bad = parts & FORBIDDEN_PARTS
    if bad:
        raise ValueError(f"Forbidden directory component {bad} in {arc_rel}")
    ext = path.suffix.lower()
    if ext in FORBIDDEN_EXTS:
        raise ValueError(f"Forbidden file extension {ext} in {arc_rel}")
    if ext == ".exe" and not (target_os == "windows" and arc_rel in ("SWE1R-Godot.exe", "engine/SWE1R-Godot-Runtime.exe")):
        raise ValueError(f"Unexpected executable in {target_os} package: {arc_rel}")
    if ext in TEXT_EXTS or path.name in TEXT_NAMES:
        text = path.read_text(encoding="utf-8", errors="strict")
        m = PRIVACY_RE.search(text)
        if m:
            raise ValueError(f"Personal reference {m.group(0)!r} found in {rel}")


def build_zip(output: Path) -> dict:
    paths = collect_files("windows")
    for p in paths:
        validate_entry(p, "windows")
    output.parent.mkdir(parents=True, exist_ok=True)
    tmp = output.with_suffix(output.suffix + ".part")
    count = 0
    with zipfile.ZipFile(tmp, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for p in paths:
            rel = p.relative_to(ROOT).as_posix()
            arc_rel = ARCHIVE_REMAP.get(rel, rel)
            zf.write(p, f"{TOP}/{arc_rel}")
            count += 1
            extra_rel = WIN_EXTRA_COPIES.get(rel)
            if extra_rel:
                zf.write(p, f"{TOP}/{extra_rel}")
                count += 1
    tmp.replace(output)
    return {"output": str(output), "files": count, "bytes": output.stat().st_size}


def build_linux_tarball(output: Path) -> dict:
    paths = collect_files("linux")
    for p in paths:
        validate_entry(p, "linux")
    output.parent.mkdir(parents=True, exist_ok=True)
    tmp = output.with_suffix(output.suffix + ".part")
    manifest: dict[str, str] = {}
    count = 0
    with tarfile.open(tmp, "w:gz", format=tarfile.PAX_FORMAT) as tar:
        for p in paths:
            rel = p.relative_to(ROOT).as_posix()
            arc_rel = ARCHIVE_REMAP.get(rel, rel)
            data = p.read_bytes()
            is_exec = (p.name == "SWE1R-Godot") or (p.suffix == ".sh")
            if is_exec:
                data = data.replace(b"\r\n", b"\n")
            for target_rel in (arc_rel, LINUX_EXTRA_COPIES.get(rel)):
                if not target_rel:
                    continue
                entry = tarfile.TarInfo(f"{TOP}/{target_rel}")
                entry.size = len(data)
                entry.mode = 0o755 if is_exec else 0o644
                tar.addfile(entry, io.BytesIO(data))
                manifest[target_rel] = hashlib.sha256(data).hexdigest()
                count += 1
        mf_bytes = json.dumps({"format": 2, "original_game_assets": False, "sha256": manifest}, indent=2).encode("utf-8")
        mf_entry = tarfile.TarInfo(f"{TOP}/installer-manifest.json")
        mf_entry.size = len(mf_bytes)
        mf_entry.mode = 0o644
        tar.addfile(mf_entry, io.BytesIO(mf_bytes))
    tmp.replace(output)
    return {"output": str(output), "files": count, "bytes": output.stat().st_size}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=["win64", "linux", "all"], default="all")
    parser.add_argument("--version", default=DEFAULT_VERSION)
    parser.add_argument("--out-dir", type=Path, default=ROOT / "dist")
    args = parser.parse_args()

    out_dir = args.out_dir.resolve()
    if args.platform in ("win64", "all"):
        res_win = build_zip(out_dir / f"swe1r-godot-{args.version}-win64.zip")
        print(f"win64 : {res_win['output']} ({res_win['files']} files, {res_win['bytes'] / 1048576:.2f} MiB)")
    if args.platform in ("linux", "all"):
        res_lin = build_linux_tarball(out_dir / f"swe1r-godot-{args.version}-linux-x86_64.tar.gz")
        print(f"linux : {res_lin['output']} ({res_lin['files']} files, {res_lin['bytes'] / 1048576:.2f} MiB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
