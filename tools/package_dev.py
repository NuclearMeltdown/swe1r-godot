#!/usr/bin/env python3
"""Build a self-contained developer preview ZIP for Episode One Racer (Windows).

Contains project code, launchers (Play.bat / Setup.bat / Patcher.bat), portable
Godot 4.7.2 engine, and optional community HD overrides under game/data/hd/,
never original LucasArts assets/code or personal local paths.
"""
from __future__ import annotations

import argparse
from datetime import date
import json
from pathlib import Path
import re
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TOP = "EpisodeOneRacer-dev"

ROOT_FILES = [
    ".gitignore",
    "Editor.bat",
    "Einrichten.bat",
    "HOWTO.md",
    "Patcher.bat",
    "Play.bat",
    "README.md",
    "Setup.bat",
    "Spielen.bat",
    "SteamDeck-Einrichten.sh",
]

ENGINE_FILES = [
    "engine/._sc_",
    "engine/Godot_v4.7.2-stable_win64.exe",
    "engine/Godot_v4.7.2-stable_win64_console.exe",
]

PATCHER_FILES = [
    "patcher/project.godot",
    "patcher/main.tscn",
    "patcher/main.gd",
    "patcher/main.gd.uid",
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
    "convert_videos.ps1",
    "convert_znm.py",
    "setup_data.py",
    "install_port.py",
    "import_hd.py",
    "package_deck.py",
    "package_dev.py",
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
    "pe_emulator.py",
    "sprite_sheet.py",
    "sprite_slots.py",
    "text_ids.py",
    "ui_emu.py",
    "ui_native.py",
    "ui_node.py",
    "ui_pages.py",
    "ui_tree.py",
    "gen_atlas.py",
    "check_track.py",
    "check_spline_height.py",
    "dump_tracks.py",
    "calibrate_ai.py",
    "tests/test_import_texts.py",
    "tests/test_installer.py",
]

DOCS_ALLOW = [
    "arbeitsliste.md",
    "atlas.md",
    "fehlt.md",
    "hud.md",
    "ki.md",
    "menues.md",
    "modelle.md",
    "physik.md",
    "steam-deck.md",
    "strecken-hazards-inventar.md",
    "strecken-hazards-plan.md",
    "videos.md",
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
}

FORBIDDEN_EXTS = {".sav", ".dat", ".wav", ".mp3", ".ogv", ".import"}

TEXT_EXTS = {
    ".py",
    ".gd",
    ".tscn",
    ".md",
    ".bat",
    ".sh",
    ".json",
    ".js",
    ".toml",
    ".txt",
    ".gdshader",
    ".gdshaderinc",
    ".gdextension",
    ".uid",
    ".ps1",
}
TEXT_NAMES = {"project.godot", ".gitignore"}
PRIVACY_NEEDLES_HEX = ("616c6578616e646572", "616c657868", "6869727468", "676d61696c")
PRIVACY_RE = re.compile("|".join(bytes.fromhex(h).decode() for h in PRIVACY_NEEDLES_HEX), re.IGNORECASE)


def require_file(rel: str) -> Path:
    """Resolve a repository-relative path and fail loudly if it is missing."""
    p = ROOT / rel
    if not p.is_file():
        raise FileNotFoundError(f"Required package file missing: {rel}")
    return p


def collect_files(include_hd: bool = True) -> list[Path]:
    """Collect the allowlisted developer-preview files without original game assets."""
    out: list[Path] = []
    for rel in ROOT_FILES + ENGINE_FILES + PATCHER_FILES + SERVER_FILES:
        out.append(require_file(rel))

    out.append(require_file("game/project.godot"))
    for sub in ["game/scenes", "game/scripts", "game/shaders", "game/addons/webrtc_native", "game/tests"]:
        base = ROOT / sub
        for path in sorted(base.rglob("*")):
            if not path.is_file():
                continue
            rel = path.relative_to(ROOT).as_posix()
            if path.suffix == ".import" or "__pycache__" in path.parts:
                continue
            if rel.startswith("game/tests/fixtures/") or rel.startswith("game/tests/save_native_golden_smoke."):
                continue
            out.append(path)

    if include_hd:
        hd_dir = ROOT / "game/data/hd"
        if not (hd_dir / "manifest.json").is_file():
            raise FileNotFoundError("game/data/hd/manifest.json missing; run tools/import_hd.py first.")
        for path in sorted(hd_dir.rglob("*")):
            if path.is_file():
                out.append(path)

    for rel in TOOLS_ALLOW:
        out.append(require_file(f"tools/{rel}"))
    for rel in DOCS_ALLOW:
        out.append(require_file(f"docs/{rel}"))

    return out


def validate_entry(path: Path) -> None:
    """Reject original game assets, build caches, and personal information leaks."""
    rel = path.relative_to(ROOT).as_posix()
    parts = set(Path(rel).parts)
    bad_parts = parts & FORBIDDEN_PARTS
    if bad_parts:
        raise ValueError(f"Forbidden path component {bad_parts} in {rel}")
    if rel.startswith("game/data/") and not rel.startswith("game/data/hd/"):
        raise ValueError(f"Stock game/data/ asset forbidden in dev archive: {rel}")
    ext = path.suffix.lower()
    if ext in FORBIDDEN_EXTS:
        raise ValueError(f"Forbidden extension {ext} in {rel}")
    if ext == ".exe" and rel not in ENGINE_FILES:
        raise ValueError(f"Executable forbidden outside portable Godot engine: {rel}")
    if ext == ".bin" and not rel.startswith("game/data/hd/models/"):
        raise ValueError(f"Binary .bin forbidden outside HD pod models: {rel}")
    if ext in TEXT_EXTS or path.name in TEXT_NAMES:
        text = path.read_text(encoding="utf-8", errors="strict")
        match = PRIVACY_RE.search(text)
        if match:
            raise ValueError(f"Personal reference {match.group(0)!r} found in {rel}")


def build_zip(output: Path, include_hd: bool = True) -> dict:
    """Validate and pack all developer-preview files into output ZIP atomically."""
    paths = collect_files(include_hd=include_hd)
    for p in paths:
        validate_entry(p)

    output.parent.mkdir(parents=True, exist_ok=True)
    tmp = output.with_suffix(output.suffix + ".part")
    hd_stats = {"models": 0, "textures": 0, "fonts": 0}
    with zipfile.ZipFile(tmp, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for p in paths:
            rel = p.relative_to(ROOT).as_posix()
            zf.write(p, f"{TOP}/{rel}")
            if rel.startswith("game/data/hd/models/") and p.suffix == ".json":
                hd_stats["models"] += 1
            elif rel.startswith("game/data/hd/textures/") and p.suffix == ".png":
                hd_stats["textures"] += 1
            elif rel.startswith("game/data/hd/fonts/") and p.suffix == ".png":
                hd_stats["fonts"] += 1
    tmp.replace(output)
    manifest_info = {}
    manifest_path = ROOT / "game/data/hd/manifest.json"
    if include_hd and manifest_path.is_file():
        manifest_info = json.loads(manifest_path.read_text(encoding="utf-8"))
    return {
        "output": str(output),
        "files": len(paths),
        "bytes": output.stat().st_size,
        "hd": hd_stats,
        "hd_manifest_models": len(manifest_info.get("pods", {}).get("models", [])),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    default_out = ROOT / "dist" / f"EpisodeOneRacer-dev-{date.today().isoformat()}.zip"
    parser.add_argument("--output", type=Path, default=default_out, help="Destination ZIP path")
    parser.add_argument("--no-hd", action="store_true", help="Omit pre-bundled game/data/hd/ overrides")
    args = parser.parse_args()

    result = build_zip(args.output.resolve(), include_hd=not args.no_hd)
    size_mib = result["bytes"] / (1024.0 * 1024.0)
    hd = result["hd"]
    print(
        f"{result['output']}: {result['files']} files, {size_mib:.2f} MiB, "
        f"HD={hd['models']} models/{hd['textures']} textures/{hd['fonts']} fonts, "
        f"no original game assets or personal paths"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
