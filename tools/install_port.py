#!/usr/bin/env python3
"""Local asset installer for swe1r-godot (Steam, GOG, and PC copies).

Original installations are only read; converted data stays local and is never redistributed.
Optional community HD packs (Digger's SWE1R-model-overhaul pods and SW_RACER_RE HD fonts) remain
unchecked/disabled by default unless explicitly requested by the user.
Progress is JSONL so the GUI launcher/patcher can update smoothly without blocking.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
import zipfile

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import exe_compat  # noqa: E402
import import_saves  # noqa: E402
import steam_shortcut  # noqa: E402

CANONICAL_SHA1 = exe_compat.GOG_SHA1
MOVIES = ["Goldie", "TextCrawl", "IntroScene", "PlanetA", "PlanetB", "PlanetC", "PlanetD",
          "PlanetE", "PlanetF", "PlanetG", "PlanetJ", "PlanetTAT"]
BLOCKS = exe_compat.BLOCKS
MARKER = "port-install.json"


def child(parent: Path, name: str) -> Path:
    return exe_compat.child_icase(parent, name)


def source_info(folder: Path) -> dict:
    info = exe_compat.resolve_source(folder)
    if Path(info["path"]).is_dir():
        info["saves"] = import_saves.discover_saves(Path(info["path"]))
    else:
        info["saves"] = {"found": False, "dir": "", "profiles": [], "has_tgfd": False, "tgfd_file": ""}
    return info


def scan_sources(home: Path | None = None) -> list[dict]:
    home = home or Path.home()
    roots = [home / ".local/share/Steam", home / ".steam/steam",
             home / ".var/app/com.valvesoftware.Steam/.local/share/Steam"]
    if os.name == "nt":
        roots += [
            Path(os.environ.get("PROGRAMFILES(X86)", "C:/Program Files (x86)")) / "Steam",
            Path(os.environ.get("PROGRAMFILES", "C:/Program Files")) / "Steam",
            Path("C:/Programme/Steam"),
        ]
    libraries = list(roots)
    for root in roots:
        manifest = root / "steamapps/libraryfolders.vdf"
        if manifest.is_file():
            text = manifest.read_text(encoding="utf-8", errors="replace")
            libraries += [Path(p.replace("\\\\", "\\")) for p in re.findall(r'"path"\s*"([^"]+)"', text)]
    candidates = [lib / "steamapps/common/Star Wars Episode I Racer" for lib in libraries]
    gog_bases = [home / "Games", home / "GOG Games", Path("C:/GOG Games"), Path("C:/Games"), Path("D:/Games")]
    for base in gog_bases:
        if base.is_dir():
            candidates += [p for p in base.iterdir() if p.is_dir() and "racer" in p.name.casefold()]
    results = {}
    for candidate in candidates:
        resolved = source_info(candidate)
        if resolved["assets_ready"] or child(candidate, "SWEP1RCR.EXE").is_file() or child(candidate / "mrgamefixer_data/bin", "SWEP1RCR.EXE").is_file():
            results[resolved["path"].casefold()] = resolved
    return list(results.values())


class Progress:
    def __init__(self, log: Path | None):
        self.log = log
        if log:
            log.parent.mkdir(parents=True, exist_ok=True)
            log.write_text("", encoding="utf-8")

    def emit(self, phase: str, message: str, percent: int, **values):
        event = {"phase": phase, "message": message, "percent": percent, **values}
        line = json.dumps(event, ensure_ascii=False)
        print(line, flush=True)
        if self.log:
            with self.log.open("a", encoding="utf-8") as f:
                f.write(line + "\n")


def normalize_source(source: Path, target: Path, exe: Path):
    """Copy the required assets into a temporary canonical tree. Never rename the originals."""
    target.mkdir(parents=True, exist_ok=True)
    shutil.copy2(exe, target / "SWEP1RCR.EXE")
    data = child(source, "data")
    for name in ["lev01", "images", "wavs", "anims"]:
        original = child(data, name)
        if not original.is_dir():
            raise ValueError(f"Original data folder missing: {original}")
        out = target / "data" / name
        out.mkdir(parents=True, exist_ok=True)
        for p in original.rglob("*"):
            if not p.is_file():
                continue
            relative = [x.lower() for x in p.relative_to(original).parts]
            if name == "wavs" and len(relative) > 1:
                relative[0] = {"11k": "11K", "22k": "22K", "music": "Music"}.get(relative[0], relative[0])
            destination = out.joinpath(*relative)
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, destination)
    shutil.copy2(child(data, "Sounds.map"), target / "data/Sounds.map")
    german_tab = child(child(child(source, "mrgamefixer_data"), "bin"), "data")
    tab_file = child(german_tab, "racer.tab")
    if tab_file.is_file():
        dst_tab = target / "mrgamefixer_data/bin/data"
        dst_tab.mkdir(parents=True, exist_ok=True)
        shutil.copy2(tab_file, dst_tab / "racer.tab")


def validate_target(source: Path, destination: Path):
    source, destination = source.resolve(), destination.resolve()
    if destination == source or destination in source.parents or source in destination.parents:
        raise ValueError("Target folder must be separate from the original game installation.")
    if destination == ROOT.resolve():
        return
    if destination.exists() and not (destination / MARKER).is_file():
        raise ValueError("Target folder already exists and is not an existing port install.")


def run(command: list[str], log: Path, env: dict | None = None):
    with log.open("a", encoding="utf-8") as f:
        result = subprocess.run(command, env=env, stdin=subprocess.DEVNULL, stdout=f, stderr=f,
                                creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
    if result.returncode:
        raise RuntimeError(f"{Path(command[0]).name} exited with code {result.returncode}. Details: {log}")


def _select_ffmpeg_asset(assets: list[dict], is_win: bool) -> dict:
    plat = "win64" if is_win else "linux64"
    ext = "zip" if is_win else r"tar\.xz"
    pat = re.compile(rf"^ffmpeg-n(\d+(?:\.\d+)*)-[^/]*-{plat}-gpl-[\d.]+\.{ext}$")
    matches = []
    for asset in assets:
        m = pat.match(asset.get("name", ""))
        if m:
            ver = tuple(int(p) for p in m.group(1).split("."))
            matches.append((ver, asset["name"], asset))
    if matches:
        matches.sort(key=lambda item: (item[0], item[1]), reverse=True)
        return matches[0][2]
    master_pat = re.compile(rf"^ffmpeg-(?:master-latest|N-\d+-g[0-9a-f]+)-{plat}-gpl\.{ext}$")
    for asset in assets:
        if master_pat.match(asset.get("name", "")):
            return asset
    raise ValueError(f"No compatible FFmpeg release asset found for {plat}.")


def _safe_extract_zip(archive: Path, dest: Path) -> None:
    dest_resolved = dest.resolve()
    with zipfile.ZipFile(archive, "r") as zf:
        for member in zf.infolist():
            target = (dest_resolved / member.filename).resolve()
            if not target.is_relative_to(dest_resolved):
                raise ValueError(f"Unsafe zip member path: {member.filename}")
        zf.extractall(dest_resolved)


def get_ffmpeg(provided: Path | None, progress: Progress, optional: bool = True) -> Path | None:
    if provided:
        if not provided.is_file():
            raise FileNotFoundError(provided)
        return provided.resolve()
    system = shutil.which("ffmpeg")
    if system and shutil.which("ffprobe", path=str(Path(system).parent)):
        return Path(system)
    runtime = ROOT / ".runtime"
    is_win = (os.name == "nt")
    pattern = "ffmpeg*/bin/ffmpeg.exe" if is_win else "ffmpeg*/bin/ffmpeg"
    found = [p for p in runtime.glob(pattern) if p.is_file()]
    if found:
        return found[0]
    if not is_win and sys.platform != "linux":
        if optional:
            return None
        raise ValueError("FFmpeg is missing. Pass --ffmpeg with the full path to ffmpeg.")
    try:
        progress.emit("runtime", "Downloading portable FFmpeg for video cutscenes ...", 5)
        request = urllib.request.Request("https://api.github.com/repos/BtbN/FFmpeg-Builds/releases/latest",
                                         headers={"User-Agent": "swe1r-godot-installer"})
        with urllib.request.urlopen(request, timeout=30) as response:
            release = json.load(response)
        asset = _select_ffmpeg_asset(release.get("assets", []), is_win)
        digest = asset.get("digest", "")
        if not digest.startswith("sha256:"):
            raise ValueError("FFmpeg release digest is unavailable.")
        runtime.mkdir(parents=True, exist_ok=True)
        suffix = ".zip" if is_win else ".tar.xz"
        archive = runtime / f"ffmpeg-download{suffix}"
        part = runtime / f"ffmpeg-download{suffix}.part"
        total = int(asset.get("size") or 0)
        done = 0
        last_mib = -1
        h = hashlib.sha256()
        with urllib.request.urlopen(asset["browser_download_url"], timeout=180) as response, part.open("wb") as f:
            while True:
                chunk = response.read(131072)
                if not chunk:
                    break
                f.write(chunk)
                h.update(chunk)
                done += len(chunk)
                mib = done // 1048576
                if total > 0 and mib != last_mib:
                    last_mib = mib
                    pct = 5 + min(4, int(4 * done / total))
                    progress.emit("runtime", f"Downloading portable FFmpeg ({mib} / {max(1, total // 1048576)} MiB) ...", pct)
        if h.hexdigest() != digest.split(":", 1)[1].lower():
            part.unlink(missing_ok=True)
            raise ValueError("Downloaded FFmpeg checksum mismatch.")
        part.replace(archive)
        progress.emit("runtime", "Extracting portable FFmpeg ...", 9)
        if is_win:
            _safe_extract_zip(archive, runtime)
        else:
            with tarfile.open(archive) as tar:
                tar.extractall(runtime, filter="data")
        archive.unlink(missing_ok=True)
        found = [p for p in runtime.glob(pattern) if p.is_file()]
        if not found:
            raise ValueError("FFmpeg executable missing from archive.")
        if not is_win:
            found[0].chmod(0o755)
            probe = found[0].with_name("ffprobe")
            if probe.is_file():
                probe.chmod(0o755)
        return found[0]
    except Exception as exc:
        if optional:
            progress.emit("movies_warn", f"Could not download FFmpeg ({exc}) — skipping cutscenes ...", 9)
            return None
        raise


def write_launchers(destination: Path, engine_name: str, deck: bool, final_destination: Path | None = None):
    profile = " -- --steam-deck" if deck else ""
    if os.name == "nt":
        win_exe = ROOT / "SWE1R-Godot.exe"
        if not win_exe.is_file():
            win_exe = ROOT / "tools" / "build" / "SWE1R-Godot.exe"
        if win_exe.is_file():
            shutil.copy2(win_exe, destination / "SWE1R-Godot.exe")
            return
        console_name = engine_name.replace(".exe", "_console.exe")
        text = (
            '@echo off\r\n'
            'if not exist "%~dp0game\\.godot\\global_script_class_cache.cfg" (\r\n'
            f'\tif exist "%~dp0engine\\{console_name}" (\r\n'
            f'\t\t"%~dp0engine\\{console_name}" --headless --path "%~dp0game" --import\r\n'
            '\t) else (\r\n'
            f'\t\t"%~dp0engine\\{engine_name}" --headless --path "%~dp0game" --import\r\n'
            '\t)\r\n'
            ')\r\n'
            f'start "" "%~dp0engine\\{engine_name}" --path "%~dp0game"{profile} %*\r\n'
        )
        (destination / "Play.bat").write_text(text, encoding="utf-8", newline="")
        (destination / "Spielen.bat").write_text(text, encoding="utf-8", newline="")
    else:
        lin_entry = ROOT / "SWE1R-Godot"
        if lin_entry.is_file():
            dst = destination / "SWE1R-Godot"
            dst.write_bytes(lin_entry.read_bytes().replace(b"\r\n", b"\n"))
            dst.chmod(0o755)
            return
        launcher = destination / "Spielen.sh"
        sh_body = ('#!/usr/bin/env bash\nset -euo pipefail\nROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"\n'
                   + 'if [[ ! -f "$ROOT/game/.godot/global_script_class_cache.cfg" ]]; then\n'
                   + '    "$ROOT/engine/' + engine_name + '" --headless --path "$ROOT/game" --import\nfi\n'
                   + 'exec "$ROOT/engine/' + engine_name + '" --path "$ROOT/game"' + profile + ' "$@"\n')
        launcher.write_text(sh_body, encoding="utf-8", newline="\n")
        launcher.chmod(0o755)
        play_sh = destination / "Play.sh"
        play_sh.write_text(sh_body, encoding="utf-8", newline="\n")
        play_sh.chmod(0o755)
        final_root = final_destination or destination
        path = steam_shortcut._desktop_escape(final_root / "Play.sh")
        lines = [
            "[Desktop Entry]",
            "Type=Application",
            "Name=SWE1R-Godot",
            "Comment=Native Godot 4 port",
            f'Exec="{path}"',
        ]
        if (destination / "game" / "data" / "application.png").is_file():
            lines.append(f"Icon={steam_shortcut._desktop_escape(final_root / 'game' / 'data' / 'application.png')}")
        lines.extend(["Terminal=false", "Categories=Game;"])
        (destination / "SWE1R-Godot.desktop").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
        (destination / "SWE1R-Godot.desktop").chmod(0o755)


def run_hd_step(source_dir: Path, data_dir: Path, hd_pods: str, hd_fonts: bool, progress: Progress,
                log: Path, pct_base: int = 72, pct_span: int = 12) -> None:
    cmd = [
        sys.executable, "-I", str(TOOLS / "import_hd.py"),
        "--data", str(data_dir),
        "--pods", hd_pods,
        "--ui", "fonts" if hd_fonts else "none",
        "--clear",
        "--progress-jsonl",
    ]
    if hd_pods != "none":
        cmd.extend(["--game", str(source_dir)])
    proc = subprocess.Popen(
        cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace",
        stdin=subprocess.DEVNULL, creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0,
    )
    assert proc.stdout is not None
    lines: list[str] = []
    for raw in proc.stdout:
        raw = raw.strip()
        if not raw:
            continue
        lines.append(raw)
        if raw.startswith("{"):
            try:
                ev = json.loads(raw)
                sub_pct = int(ev.get("percent", 0))
                scaled = pct_base + int((sub_pct / 100.0) * pct_span)
                progress.emit("hd", str(ev.get("message", "Installing optional HD packs ...")), scaled)
                continue
            except Exception:
                pass
    rc = proc.wait()
    with log.open("a", encoding="utf-8") as f:
        for l in lines:
            f.write(l + "\n")
    if rc != 0:
        raise RuntimeError(f"import_hd.py exited with code {rc}. Details: {log}")


def install_status(target: Path) -> dict:
    target = target.expanduser().resolve()
    game_dir = target / "game"
    data_dir = game_dir / "data"
    setup_path = data_dir / "setup.json"
    cache_path = game_dir / ".godot" / "global_script_class_cache.cfg"
    manifest_path = data_dir / "hd" / "manifest.json"
    marker_path = target / MARKER
    videos_dir = data_dir / "videos"

    setup_data = {}
    if setup_path.is_file():
        try:
            setup_data = json.loads(setup_path.read_text(encoding="utf-8"))
        except Exception:
            pass
    marker = {}
    if marker_path.is_file():
        try:
            marker = json.loads(marker_path.read_text(encoding="utf-8"))
        except Exception:
            pass

    hd_pods = "none"
    hd_fonts = False
    if manifest_path.is_file():
        try:
            mf = json.loads(manifest_path.read_text(encoding="utf-8"))
            if mf.get("pods", {}).get("models"):
                hd_pods = str(mf["pods"].get("variant", "full"))
            if mf.get("ui", {}).get("fonts"):
                hd_fonts = True
        except Exception:
            pass

    movies = len(list(videos_dir.glob("*.ogv"))) if videos_dir.is_dir() else 0
    language_packs: dict[str, dict] = {}
    locales_dir = data_dir / "locales"
    if locales_dir.is_dir():
        for lang_dir in sorted(p for p in locales_dir.iterdir() if p.is_dir()):
            mf_file = lang_dir / "manifest.json"
            if mf_file.is_file():
                try:
                    mf = json.loads(mf_file.read_text(encoding="utf-8"))
                    language_packs[lang_dir.name] = {
                        "texts": bool(mf.get("texts", False)),
                        "sounds": int(mf.get("sounds", 0)),
                        "videos": int(mf.get("videos", 0)),
                    }
                    continue
                except Exception:
                    pass
            texts_ok = (lang_dir / "texts.json").is_file()
            sounds_cnt = len(list((lang_dir / "sounds").glob("*.wav"))) if (lang_dir / "sounds").is_dir() else 0
            videos_cnt = len(list((lang_dir / "videos").glob("*.ogv"))) if (lang_dir / "videos").is_dir() else 0
            if texts_ok or sounds_cnt or videos_cnt:
                language_packs[lang_dir.name] = {"texts": texts_ok, "sounds": sounds_cnt, "videos": videos_cnt}
    installed = setup_path.is_file() and (data_dir / "tracks/24/track.json").is_file()
    edition = str(setup_data.get("edition") or marker.get("edition") or ("pc" if installed else ""))
    sc_status = (
        steam_shortcut.shortcut_status(target)
        if sys.platform == "linux"
        else {"steam_found": False, "accounts": [], "installed": False, "steam_running": False, "icon": ""}
    )
    pck_ready = (target / "engine" / "game.pck").is_file()
    return {
        "target": str(target),
        "installed": installed,
        "godot_ready": installed and (pck_ready or cache_path.is_file()),
        "edition": edition,
        "source": marker.get("source", ""),
        "hd_pods": hd_pods,
        "hd_fonts": hd_fonts,
        "movies": movies,
        "language_packs": language_packs,
        "steam_shortcut": sc_status,
    }


def _godot_import_and_verify(engine: Path, game_dir: Path, data_dir: Path, log: Path) -> None:
    pck_mode = (engine.parent / "game.pck").is_file() or (game_dir.parent / "engine" / "game.pck").is_file()
    if not pck_mode:
        console = engine.with_name(engine.name.replace(".exe", "_console.exe")) if os.name == "nt" else engine
        runner = console if console.is_file() else engine
        run([str(runner), "--headless", "--path", str(game_dir), "--import"], log)
        errors = [line for line in log.read_text(encoding="utf-8", errors="replace").splitlines()
                  if "SCRIPT ERROR:" in line or "Parse Error:" in line or line.startswith("ERROR:")]
        if errors:
            raise ValueError(f"Godot reported import errors. Details: {log}")
        if not (game_dir / ".godot" / "global_script_class_cache.cfg").is_file():
            raise ValueError(f"Godot script class cache was not created. Details: {log}")
    for required in ["setup.json", "hangar.json", "pod_data.json", "racers.json", "upgrades.json",
                     "ui_pc.json", "sprite_slots.json", "display_scene.json", "sounds/bank.json",
                     "sounds/ambient.json", "tracks/24/track.json"]:
        if not (data_dir / required).is_file():
            raise ValueError(f"Converted game data incomplete: {required}")


def run_movies_step(anims_dir: Path, ffmpeg: Path, clips: list[str], out_dir: Path, progress: Progress,
                    log: Path, env: dict, pct_base: int = 58, pct_span: int = 12) -> int:
    cmd = [
        sys.executable, "-I", str(TOOLS / "convert_znm.py"), str(anims_dir),
        "--ffmpeg", str(ffmpeg), "--clips", *clips, "--output", str(out_dir),
        "--skip-missing", "--progress-jsonl",
    ]
    proc = subprocess.Popen(
        cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL,
        creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0,
    )
    assert proc.stdout is not None
    lines: list[str] = []
    for raw in proc.stdout:
        raw = raw.strip()
        if not raw:
            continue
        lines.append(raw)
        if raw.startswith("{"):
            try:
                ev = json.loads(raw)
                sub_pct = int(ev.get("percent", 0))
                scaled = pct_base + int((sub_pct / 100.0) * pct_span)
                progress.emit(
                    "movies",
                    str(ev.get("message", "Converting original cutscenes ...")),
                    scaled,
                    clip_index=int(ev.get("clip_index", 0)),
                    clip_total=int(ev.get("clip_total", 0)),
                    clip_name=str(ev.get("clip_name", "")),
                    clip_percent=int(ev.get("clip_percent", 0)),
                )
                continue
            except Exception:
                pass
    rc = proc.wait()
    with log.open("a", encoding="utf-8") as f:
        for l in lines:
            f.write(l + "\n")
    if rc != 0:
        raise RuntimeError(f"convert_znm.py exited with code {rc}. Details: {log}")
    return len(list(out_dir.glob("*.ogv"))) if out_dir.is_dir() else 0


def install(args, progress: Progress):
    source = args.source.expanduser().resolve()
    in_place = bool(getattr(args, "in_place", False))
    destination = ROOT.resolve() if in_place else args.target.expanduser().resolve()
    validate_target(source, destination)
    info = source_info(source)
    if not info["assets_ready"]:
        raise ValueError("Original installation incomplete: " + ", ".join(info["missing"]))

    if getattr(args, "tables_exe", None):
        exe = args.tables_exe.expanduser().resolve()
        compat = exe_compat.check_exe(exe)
    else:
        exe = Path(info["exe"])
        compat = exe_compat.check_exe(exe) if exe.is_file() else {"ok": False, "edition": "missing", "reason": "missing"}
    if not compat["ok"]:
        raise ValueError("Unsupported SWEP1RCR.EXE version. Please select a valid Steam or GOG installation.")

    engine = args.godot.resolve()
    if os.name == "nt" and engine.name.endswith("_console.exe"):
        engine = engine.with_name(engine.name.replace("_console.exe", ".exe"))
    if not engine.is_file():
        raise FileNotFoundError(engine)

    hd_pods = getattr(args, "hd_pods", "none") or "none"
    hd_fonts = bool(getattr(args, "hd_fonts", False))
    ffmpeg = get_ffmpeg(getattr(args, "ffmpeg", None), progress, optional=True)

    logs = ROOT / "installer-logs"
    logs.mkdir(exist_ok=True)
    log = logs / (datetime.now().strftime("%Y%m%d-%H%M%S") + ".log")

    resolved_source = Path(info["path"])
    progress.emit("copy", f"Reading {info['edition'].upper()} assets (read-only) ...", 10)

    if destination == ROOT.resolve():
        # In-place install: stage game/data cleanly, verify, swap atomically, then build Godot cache.
        game_dir = ROOT / "game"
        data_final = game_dir / "data"
        with tempfile.TemporaryDirectory(prefix=".swe1r-stage-", dir=game_dir) as temp:
            temp_path = Path(temp)
            canonical = temp_path / "original"
            normalize_source(resolved_source, canonical, exe)
            data_stage = temp_path / "data"
            data_stage.mkdir()
            env = dict(os.environ, EOR_DATA=str(data_stage))
            progress.emit("convert", "Converting tracks, pods, menus, and audio ...", 28)
            run([sys.executable, "-I", str(TOOLS / "setup_data.py"), str(canonical)], log, env)
            movies_count = 0
            if ffmpeg:
                progress.emit("movies", "Converting original cutscenes ...", 58)
                movies_count = run_movies_step(canonical / "data/anims", ffmpeg, MOVIES, data_stage / "videos",
                                               progress, log, env, pct_base=58, pct_span=12)
            else:
                progress.emit("movies_skipped", "Optional FFmpeg not found — skipping video cutscenes ...", 66)
            if hd_pods != "none" or hd_fonts:
                run_hd_step(resolved_source, data_stage, hd_pods, hd_fonts, progress, log, 70, 15)
            if (data_final / "locales").is_dir():
                shutil.copytree(data_final / "locales", data_stage / "locales", dirs_exist_ok=True)
            backup_data = None
            if data_final.exists():
                backup_data = game_dir / (".data-backup-" + datetime.now().strftime("%Y%m%d-%H%M%S"))
                data_final.rename(backup_data)
            try:
                data_stage.rename(data_final)
            except OSError:
                if backup_data and backup_data.exists():
                    backup_data.rename(data_final)
                raise
            if backup_data and backup_data.exists():
                shutil.rmtree(backup_data, ignore_errors=True)
        progress.emit("import", "Building Godot shader & script cache ...", 88)
        _godot_import_and_verify(engine, game_dir, data_final, log)
        saves_res = {"imported_profiles": [], "imported_tgfd": False}
        if getattr(args, "import_saves", False):
            progress.emit("saves", "Importing existing original save files ...", 95)
            saves_res = import_saves.import_saves(resolved_source)
        state = {
            "format": 2,
            "created": datetime.now(timezone.utc).isoformat(),
            "in_place": True,
            "source": str(resolved_source),
            "edition": info["edition"],
            "source_sha1": info["sha1"],
            "hd_pods": hd_pods,
            "hd_fonts": hd_fonts,
            "movies": movies_count,
            "native_platform": sys.platform,
            "steam_deck": bool(args.steam_deck),
        }
        (ROOT / MARKER).write_text(json.dumps(state, indent=2), encoding="utf-8")
        if os.name != "nt":
            lin_entry = ROOT / "SWE1R-Godot"
            if lin_entry.is_file():
                lin_entry.chmod(0o755)
            else:
                play_sh = ROOT / "Play.sh"
                if play_sh.is_file():
                    play_sh.chmod(0o755)
                steam_shortcut.write_desktop_entry(ROOT, script_path=play_sh if play_sh.is_file() else None)
        steam_res, steam_warn = _maybe_add_steam_shortcut(ROOT, args, progress)
        done_msg = "Patch complete! Click PLAY GAME to race."
        if steam_warn:
            done_msg = f"Patch complete (Steam shortcut skipped: {steam_warn})"
        progress.emit("done", done_msg, 100, target=str(ROOT), log=str(log), saves=saves_res, steam_shortcut=steam_res)
        return

    # Separate target directory installation
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".racer-install-", dir=destination.parent) as temp:
        temp_path = Path(temp)
        canonical = temp_path / "original"
        normalize_source(resolved_source, canonical, exe)
        port = temp_path / "port"
        port.mkdir()
        shutil.copytree(ROOT / "game", port / "game", ignore=shutil.ignore_patterns("data", ".godot", "tests", "*.import"))
        data = port / "game/data"
        data.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ, EOR_DATA=str(data))
        progress.emit("convert", "Converting tracks, pods, menus, and audio ...", 28)
        run([sys.executable, "-I", str(TOOLS / "setup_data.py"), str(canonical)], log, env)
        movies_count = 0
        if ffmpeg:
            progress.emit("movies", "Converting original cutscenes ...", 58)
            movies_count = run_movies_step(canonical / "data/anims", ffmpeg, MOVIES, data / "videos",
                                           progress, log, env, pct_base=58, pct_span=12)
        else:
            progress.emit("movies_skipped", "Optional FFmpeg not found — skipping video cutscenes ...", 66)
        if hd_pods != "none" or hd_fonts:
            run_hd_step(resolved_source, data, hd_pods, hd_fonts, progress, log, 70, 14)
        elif (ROOT / "game/data/hd/manifest.json").is_file() and getattr(args, "copy_existing_hd", False):
            shutil.copytree(ROOT / "game/data/hd", data / "hd", dirs_exist_ok=True)
        progress.emit("import", "Preparing Godot runtime ...", 88)
        eng_dest = port / "engine"
        eng_dest.mkdir()
        root_engine = ROOT / "engine"
        if (root_engine / "game.pck").is_file():
            for fname in [
                "._sc_",
                "game.pck",
                "patcher.pck",
                "SWE1R-Godot-Runtime.exe",
                "SWE1R-Godot-Runtime",
                "libwebrtc_native.windows.template_release.x86_64.dll",
                "libwebrtc_native.linux.template_release.x86_64.so",
            ]:
                src_f = root_engine / fname
                if src_f.is_file():
                    shutil.copy2(src_f, eng_dest / fname)
                    if os.name != "nt" and fname == "SWE1R-Godot-Runtime":
                        (eng_dest / fname).chmod(0o755)
            _godot_import_and_verify(eng_dest / ("SWE1R-Godot-Runtime.exe" if os.name == "nt" else "SWE1R-Godot-Runtime"), port / "game", data, log)
        else:
            shutil.copy2(engine, eng_dest / engine.name)
            if os.name == "nt":
                console = engine.with_name(engine.name.replace(".exe", "_console.exe"))
                if console.is_file():
                    shutil.copy2(console, eng_dest / console.name)
                (eng_dest / "._sc_").touch()
            else:
                (eng_dest / engine.name).chmod(0o755)
            _godot_import_and_verify(eng_dest / engine.name, port / "game", data, log)
        state = {
            "format": 2,
            "created": datetime.now(timezone.utc).isoformat(),
            "in_place": False,
            "source": str(resolved_source),
            "edition": info["edition"],
            "source_sha1": info["sha1"],
            "hd_pods": hd_pods,
            "hd_fonts": hd_fonts,
            "movies": movies_count,
            "native_platform": sys.platform,
            "steam_deck": bool(args.steam_deck),
            "profile": {"width": 1280, "height": 800, "fps_target": 90} if args.steam_deck else {},
        }
        (port / MARKER).write_text(json.dumps(state, indent=2), encoding="utf-8")
        write_launchers(port, engine.name, bool(args.steam_deck), destination)
        backup = None
        if destination.exists():
            backup = destination.with_name(destination.name + ".backup-" + datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
            destination.rename(backup)
        try:
            port.rename(destination)
        except OSError:
            if backup:
                backup.rename(destination)
            raise
    saves_res = {"imported_profiles": [], "imported_tgfd": False}
    if getattr(args, "import_saves", False):
        progress.emit("saves", "Importing existing original save files ...", 95)
        saves_res = import_saves.import_saves(resolved_source)
    steam_res, steam_warn = _maybe_add_steam_shortcut(destination, args, progress)
    done_msg = "Installation complete! Click PLAY GAME to race."
    if steam_warn:
        done_msg = f"Installation complete (Steam shortcut skipped: {steam_warn})"
    progress.emit("done", done_msg, 100, target=str(destination), log=str(log), saves=saves_res, steam_shortcut=steam_res)


def _maybe_add_steam_shortcut(target: Path, args, progress: Progress) -> tuple[dict | None, str | None]:
    if not getattr(args, "add_steam_shortcut", False):
        return None, None
    progress.emit("steam", "Adding SWE1R-Godot to Steam (Gaming Mode) ...", 97)
    try:
        res = steam_shortcut.add_shortcut(
            target,
            app_name=getattr(args, "shortcut_name", steam_shortcut.DEFAULT_APP_NAME),
            close_steam=bool(getattr(args, "close_steam", True)),
            progress_cb=lambda msg: progress.emit("steam", msg, 98),
            godot_exe=getattr(args, "godot", None),
        )
        return res, None
    except (OSError, ValueError, RuntimeError, FileNotFoundError) as exc:
        return {"error": str(exc)}, str(exc)


def hd_update(args, progress: Progress):
    target = (args.target or ROOT).expanduser().resolve()
    data_dir = target / "game" / "data"
    if not (data_dir / "pod_data.json").is_file():
        raise ValueError("Stock assets must be patched before updating optional HD packs.")
    hd_pods = getattr(args, "hd_pods", "none") or "none"
    hd_fonts = bool(getattr(args, "hd_fonts", False))
    source = args.source.expanduser().resolve() if args.source else None
    if hd_pods != "none" and not source:
        marker = target / MARKER
        if marker.is_file():
            src_str = json.loads(marker.read_text(encoding="utf-8")).get("source", "")
            if src_str:
                source = Path(src_str)
    if hd_pods != "none" and (not source or not source.is_dir()):
        raise ValueError("Original game folder is required when installing HD Pod Models.")

    logs = ROOT / "installer-logs"
    logs.mkdir(exist_ok=True)
    log = logs / (datetime.now().strftime("%Y%m%d-%H%M%S") + "-hd.log")
    progress.emit("hd", "Updating optional HD asset packs ...", 10)
    run_hd_step(source or ROOT, data_dir, hd_pods, hd_fonts, progress, log, 15, 80)

    marker_path = target / MARKER
    state = json.loads(marker_path.read_text(encoding="utf-8")) if marker_path.is_file() else {}
    state["hd_pods"] = hd_pods
    state["hd_fonts"] = hd_fonts
    state["updated_at"] = datetime.now(timezone.utc).isoformat()
    marker_path.write_text(json.dumps(state, indent=2), encoding="utf-8")
    progress.emit("done", "Optional HD packs updated cleanly.", 100, target=str(target), log=str(log))


def import_saves_action(args, progress: Progress):
    source = args.source.expanduser().resolve()
    progress.emit("saves", "Scanning original save files ...", 20)
    res = import_saves.import_saves(source, user_dir=args.target)
    if not res["found"]:
        progress.emit("error", "No original .sav or tgfd.dat save files found in selected folder.", 0)
        raise ValueError("No original save files found in " + str(source))
    n_imp = len(res["imported_profiles"])
    n_skip = len(res["skipped_profiles"])
    msg = f"Save import ready: {n_imp} profile(s) imported"
    if n_skip:
        msg += f", {n_skip} existing kept"
    if res["imported_tgfd"]:
        msg += " + track records (tgfd.dat)"
    elif res["skipped_tgfd"]:
        msg += " (existing port records kept)"
    progress.emit("done", msg, 100, saves=res)


def steam_shortcut_action(args, progress: Progress):
    target = (args.target or ROOT).expanduser().resolve()
    name = getattr(args, "shortcut_name", steam_shortcut.DEFAULT_APP_NAME)
    close_steam = bool(getattr(args, "close_steam", False))
    progress.emit("steam", "Updating Steam Gaming Mode shortcut ...", 25)
    if getattr(args, "remove", False):
        res = steam_shortcut.remove_shortcut(
            target, app_name=name, close_steam=close_steam,
            progress_cb=lambda msg: progress.emit("steam", msg, 60),
        )
        progress.emit("done", f"Removed {res['removed']} SWE1R-Godot shortcut(s) from Steam.", 100, steam_shortcut=res)
        return
    res = steam_shortcut.add_shortcut(
        target, app_name=name, close_steam=close_steam,
        progress_cb=lambda msg: progress.emit("steam", msg, 60),
        godot_exe=getattr(args, "godot", None),
    )
    verb = "Added" if res.get("added", 0) > 0 else "Updated"
    msg = f"{verb} {name} in Steam! Switch to Gaming Mode (or restart Steam) to launch directly."
    progress.emit("done", msg, 100, steam_shortcut=res)


def import_lang_action(args, progress: Progress):
    import import_language_pack
    target = (args.target or ROOT).expanduser().resolve()
    data_dir = target / "game" / "data"
    emitter = import_language_pack._Emit(False, lambda ph, msg, pct, **kw: progress.emit(ph, msg, pct, **kw))
    if args.action == "remove-lang":
        import_language_pack.remove_pack(args.lang, data_dir, emitter)
    else:
        import_language_pack.import_pack(args.lang, args.source, data_dir, ffmpeg=args.ffmpeg, progress=emitter)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["scan", "check", "install", "hd-update", "import-saves", "import-lang", "remove-lang", "steam-shortcut", "status"])
    parser.add_argument("--source", type=Path)
    parser.add_argument("--target", type=Path)
    parser.add_argument("--lang", choices=["en", "de", "fr", "es", "it"], default="de")
    parser.add_argument("--in-place", action="store_true")
    parser.add_argument("--tables-exe", type=Path)
    parser.add_argument("--godot", type=Path)
    parser.add_argument("--ffmpeg", type=Path)
    parser.add_argument("--hd-pods", choices=["none", "full", "lite"], default="none")
    parser.add_argument("--hd-fonts", action="store_true")
    parser.add_argument("--import-saves", action="store_true")
    parser.add_argument("--steam-deck", action="store_true")
    parser.add_argument("--add-steam-shortcut", action="store_true")
    parser.add_argument("--close-steam", action="store_true")
    parser.add_argument("--remove", action="store_true")
    parser.add_argument("--shortcut-name", default=steam_shortcut.DEFAULT_APP_NAME)
    parser.add_argument("--progress", type=Path)
    args = parser.parse_args()

    if args.action == "scan":
        print(json.dumps(scan_sources(), ensure_ascii=False))
        return 0
    if args.action == "status":
        print(json.dumps(install_status(args.target or ROOT), ensure_ascii=False))
        return 0
    if args.action == "check":
        if not args.source:
            parser.error("--source is required")
        print(json.dumps(source_info(args.source), ensure_ascii=False))
        return 0

    progress = Progress(args.progress)
    try:
        if args.action == "hd-update":
            hd_update(args, progress)
            return 0
        if args.action == "import-saves":
            if not args.source:
                parser.error("--source is required")
            import_saves_action(args, progress)
            return 0
        if args.action in ("import-lang", "remove-lang"):
            if args.action == "import-lang" and not args.source:
                parser.error("--source is required")
            import_lang_action(args, progress)
            return 0
        if args.action == "steam-shortcut":
            steam_shortcut_action(args, progress)
            return 0
        if not args.source:
            parser.error("--source is required")
        if not args.in_place and not args.target:
            parser.error("--target or --in-place is required")
        if not args.godot:
            parser.error("--godot is required")
        install(args, progress)
    except (OSError, ValueError, RuntimeError, StopIteration) as error:
        progress.emit("error", str(error), 0)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
