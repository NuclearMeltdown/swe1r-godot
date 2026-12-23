#!/usr/bin/env python3
"""Stage and strictly audit a clean, asset-free public repository tree for NuclearMeltdown/swe1r-godot.

Copies only open-source port files, clean-room tables, documented guides, and curated README
screenshots — never original game assets, binaries, downloaded packs, or local user paths.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
import sys

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import package_release as pr

ROOT = TOOLS_DIR.parent
DEFAULT_OUT = ROOT.parent / "swe1r-godot-public"

PUBLIC_GITIGNORE = """# Converted locally from the user's own legal copy (never commit)
game/data/
# Downloaded local runtimes & binaries
engine/
.runtime/
tools/venv/
tools/downloads/
game/addons/webrtc_native/lib/
.update-staging/
# Godot, Python, Node & build caches
game/.godot/
patcher/.godot/
installer-logs/
dist/
__pycache__/
*.pyc
*.import
server/worker/node_modules/
server/worker/.wrangler/
"""

SCREENSHOT_MAP = [
    ("launcher_shots/01_launcher_setup.png", "01_launcher_setup.png"),
    ("launcher_shots/02_launcher_hd_options.png", "02_launcher_hd_options.png"),
    ("readme_shots/03b_title_splash.png", "03_main_menu.png"),
    ("readme_shots/03_main_menu_cantina.png", "04_main_menu_cantina.png"),
    ("mp_menu_shots/01_cantina_bar_home.png", "05_mp_cantina_home.png"),
    ("mp_menu_shots/02_cantina_bar_numpad.png", "06_mp_cantina_numpad.png"),
    ("mp_menu_shots/04_cantina_bar_lobby_visible.png", "07_mp_cantina_lobby.png"),
    ("mp_menu_shots/06_holo_pod_select.png", "08_mp_holo_pod_select.png"),
    ("mp_menu_shots/07_holo_track_vote.png", "09_mp_holo_track_vote.png"),
    ("readme_shots/09_race_tatooine.png", "10_race_tatooine.png"),
    ("readme_shots/10_race_ando_prime.png", "11_race_ando_prime.png"),
    ("readme_shots/11_race_baroonda.png", "12_race_baroonda.png"),
    ("readme_shots/13_compare_workshop_hd.png", "13_compare_workshop_hd.png"),
    ("readme_shots/14_compare_inspect_hd.png", "14_compare_inspect_hd.png"),
]

PUBLIC_FORBIDDEN_PARTS = pr.FORBIDDEN_PARTS | {"lib", "asm", "build", "ref", "rea", "engine"}
PUBLIC_FORBIDDEN_EXTS = pr.FORBIDDEN_EXTS | {".exe", ".dll", ".so", ".dylib", ".pyc"}

ATTRIB_HEX = (
    "636f2d617574686f7265642d6279",  # attribution header
    "616e7468726f706963",            # vendor name
    "636c61756465",                  # assistant name
)
PUBLIC_AUDIT_RE = re.compile(
    "|".join(
        [pr.PRIVACY_RE.pattern]
        + [r"\b" + bytes.fromhex(h).decode() + r"\b" if h == "636c61756465" else bytes.fromhex(h).decode() for h in ATTRIB_HEX]
        + [r"[A-Za-z]:\\(?:Users|Programme)"]
    ),
    re.IGNORECASE,
)


def _clean_dest_preserve_git(out: Path) -> None:
    if not out.exists():
        out.mkdir(parents=True, exist_ok=True)
        return
    for child in list(out.iterdir()):
        if child.name == ".git":
            continue
        if child.is_dir():
            shutil.rmtree(child)
        else:
            child.unlink()


def _copy_file(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.suffix == ".sh" or src.name == "SWE1R-Godot":
        data = src.read_bytes().replace(b"\r\n", b"\n")
        dst.write_bytes(data)
    else:
        shutil.copy2(src, dst)


def collect_public_files() -> list[Path]:
    files: list[Path] = []
    root_files = (
        ["LICENSE", "README.md", "VERSION", "SWE1R-Godot", "docs/steam-deck.md"]
        + list(pr.PATCHER_FILES)
        + list(pr.SERVER_FILES)
    )
    for rel in root_files:
        files.append(pr.require_file(rel))

    files.append(pr.require_file("game/project.godot"))
    files.append(pr.require_file("game/export_presets.cfg"))
    files.append(pr.require_file("game/icon.png"))
    for sub in ["game/scenes", "game/scripts", "game/shaders", "game/locales", "game/tests"]:
        base = ROOT / sub
        for path in sorted(base.rglob("*")):
            if not path.is_file():
                continue
            if path.suffix in {".import", ".pyc"} or "__pycache__" in path.parts:
                continue
            if "fixtures" in path.parts or path.name.startswith("save_native_golden_smoke"):
                continue
            files.append(path)

    webrtc_dir = ROOT / "game" / "addons" / "webrtc_native"
    for path in sorted(webrtc_dir.iterdir()):
        if path.is_file() and path.suffix != ".import":
            files.append(path)

    for rel in pr.TOOLS_ALLOW:
        files.append(pr.require_file(f"tools/{rel}"))

    return sorted(set(files))


def stage_public_repo(out: Path, shots_dir: Path | None = None) -> dict:
    _clean_dest_preserve_git(out)

    (out / ".gitignore").write_text(PUBLIC_GITIGNORE, encoding="utf-8", newline="\n")

    copied = 1  # .gitignore
    for src in collect_public_files():
        rel = src.relative_to(ROOT)
        _copy_file(src, out / rel)
        copied += 1

    if shots_dir is not None:
        shots_base = shots_dir.resolve()
        dst_shots = out / "docs" / "screenshots"
        dst_shots.mkdir(parents=True, exist_ok=True)
        for src_rel, dst_name in SCREENSHOT_MAP:
            src_png = shots_base / src_rel
            if not src_png.is_file():
                raise FileNotFoundError(f"Missing curated screenshot: {src_png}")
            shutil.copy2(src_png, dst_shots / dst_name)
            copied += 1

    return {"out": str(out), "files": copied}


def audit_public_tree(out: Path, require_screenshots: bool = True) -> dict:
    scanned = 0
    for path in sorted(out.rglob("*")):
        rel_parts = path.relative_to(out).parts
        if rel_parts and rel_parts[0] == ".git":
            continue
        if path.is_dir():
            if path.name in PUBLIC_FORBIDDEN_PARTS:
                raise ValueError(f"Forbidden directory present in public tree: {path.relative_to(out)}")
            continue
        rel = path.relative_to(out).as_posix()
        parts_set = set(Path(rel).parts[:-1])
        bad_parts = parts_set & PUBLIC_FORBIDDEN_PARTS
        if bad_parts:
            raise ValueError(f"Forbidden directory component {bad_parts} in {rel}")
        ext = path.suffix.lower()
        if ext in PUBLIC_FORBIDDEN_EXTS:
            raise ValueError(f"Forbidden binary/asset file extension {ext} in {rel}")
        if (ext == ".sh" or path.name == "SWE1R-Godot") and b"\r\n" in path.read_bytes():
            raise ValueError(f"CRLF line endings found in POSIX script {rel}")
        if ext in pr.TEXT_EXTS or path.name in pr.TEXT_NAMES:
            text = path.read_text(encoding="utf-8", errors="strict")
            m = PUBLIC_AUDIT_RE.search(text)
            if m:
                raise ValueError(f"Forbidden privacy/attribution match {m.group(0)!r} in {rel}")
        scanned += 1

    readme_text = (out / "README.md").read_text(encoding="utf-8")
    refs = re.findall(r"docs/screenshots/[A-Za-z0-9_.-]+\.png", readme_text)
    expected_refs = [f"docs/screenshots/{dst}" for _, dst in SCREENSHOT_MAP]
    missing_in_readme = [r for r in expected_refs if r not in refs]
    if missing_in_readme:
        raise ValueError(f"README.md does not reference expected screenshots: {missing_in_readme}")

    if require_screenshots:
        for ref in sorted(set(refs)):
            p = out / ref
            if not p.is_file() or p.stat().st_size < 10_000:
                raise ValueError(f"Missing or undersized screenshot referenced by README.md: {ref}")

    return {"scanned_files": scanned, "readme_screenshots": len(set(refs))}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT, help="Destination public staging directory")
    ap.add_argument("--shots-dir", type=Path, default=None, help="Directory containing curated screenshots")
    ap.add_argument("--skip-screenshots-check", action="store_true", help="Skip checking screenshot PNG files on disk")
    args = ap.parse_args()

    out = args.out.resolve()
    res = stage_public_repo(out, args.shots_dir)
    audit = audit_public_tree(out, require_screenshots=not args.skip_screenshots_check)
    print(
        f"AUDIT PASSED: staged {res['files']} files in {res['out']} "
        f"(scanned {audit['scanned_files']} files, verified {audit['readme_screenshots']} screenshots)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
