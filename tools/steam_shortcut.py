#!/usr/bin/env python3
"""Lossless binary Steam shortcuts.vdf manager for Linux / Steam Deck Gaming Mode.

Uses Python standard library only. Never modifies shortcuts.vdf while Steam is running
and refuses to overwrite malformed existing files.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from typing import Any, Callable
import urllib.error
import urllib.request
import zlib

TAG_MAP = 0x00
TAG_STRING = 0x01
TAG_UINT32 = 0x02
TAG_FLOAT32 = 0x03
TAG_PTR = 0x04
TAG_WSTRING = 0x05
TAG_COLOR = 0x06
TAG_UINT64 = 0x07
TAG_END = 0x08

DEFAULT_APP_NAME = "SWE1R-Godot"
STEAM_APPID_SWE1R = "808910"
STEAM_CDN_CAPSULE_URLS = (
    "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/808910/e2c796630262410e7fc0c62d4184231c499f4b11/library_600x900_2x.jpg",
    "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/808910/e2c796630262410e7fc0c62d4184231c499f4b11/library_600x900.jpg",
)
STEAM_CDN_HEADER_URL = "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/808910/header.jpg"
VDF_ERROR_MSG = "Existing Steam shortcuts.vdf could not be parsed safely; aborting without modifying it."


def _read_cstr(data: bytes, pos: int) -> tuple[str, int]:
    end = data.find(b"\x00", pos)
    if end < 0:
        raise ValueError(VDF_ERROR_MSG)
    return data[pos:end].decode("utf-8", errors="surrogateescape"), end + 1


def _read_wcstr(data: bytes, pos: int) -> tuple[bytes, int]:
    cur = pos
    while cur + 1 < len(data):
        if data[cur:cur + 2] == b"\x00\x00":
            return data[pos:cur + 2], cur + 2
        cur += 2
    raise ValueError(VDF_ERROR_MSG)


def _parse_map(data: bytes, pos: int) -> tuple[list[tuple[int, str, Any]], int]:
    entries: list[tuple[int, str, Any]] = []
    while True:
        if pos >= len(data):
            raise ValueError(VDF_ERROR_MSG)
        tag = data[pos]
        pos += 1
        if tag == TAG_END:
            return entries, pos
        key, pos = _read_cstr(data, pos)
        if tag == TAG_MAP:
            val, pos = _parse_map(data, pos)
        elif tag == TAG_STRING:
            val, pos = _read_cstr(data, pos)
        elif tag == TAG_UINT32:
            if pos + 4 > len(data):
                raise ValueError(VDF_ERROR_MSG)
            val = struct.unpack_from("<I", data, pos)[0]
            pos += 4
        elif tag in (TAG_FLOAT32, TAG_PTR, TAG_COLOR):
            if pos + 4 > len(data):
                raise ValueError(VDF_ERROR_MSG)
            val = data[pos:pos + 4]
            pos += 4
        elif tag == TAG_WSTRING:
            val, pos = _read_wcstr(data, pos)
        elif tag == TAG_UINT64:
            if pos + 8 > len(data):
                raise ValueError(VDF_ERROR_MSG)
            val = data[pos:pos + 8]
            pos += 8
        else:
            raise ValueError(VDF_ERROR_MSG)
        entries.append((tag, key, val))


def loads_vdf(data: bytes) -> list[tuple[int, str, Any]]:
    """Parse binary Steam VDF bytes into an ordered lossless entry list."""
    if not data:
        return [(TAG_MAP, "shortcuts", [])]
    try:
        entries, pos = _parse_map(data, 0)
    except ValueError:
        raise
    except Exception as exc:
        raise ValueError(VDF_ERROR_MSG) from exc
    if pos != len(data):
        raise ValueError(VDF_ERROR_MSG)
    if not any(tag == TAG_MAP and key.lower() == "shortcuts" for tag, key, _ in entries):
        raise ValueError(VDF_ERROR_MSG)
    return entries


def _dump_map(entries: list[tuple[int, str, Any]]) -> bytearray:
    out = bytearray()
    for tag, key, val in entries:
        out.append(tag)
        out.extend(key.encode("utf-8", errors="surrogateescape"))
        out.append(0)
        if tag == TAG_MAP:
            out.extend(_dump_map(val))
        elif tag == TAG_STRING:
            out.extend(str(val).encode("utf-8", errors="surrogateescape"))
            out.append(0)
        elif tag == TAG_UINT32:
            out.extend(struct.pack("<I", int(val) & 0xFFFFFFFF))
        elif tag in (TAG_FLOAT32, TAG_PTR, TAG_COLOR):
            raw = bytes(val)
            if len(raw) != 4:
                raise ValueError(f"Expected 4 bytes for tag {tag:#x}, got {len(raw)}")
            out.extend(raw)
        elif tag == TAG_WSTRING:
            out.extend(bytes(val))
        elif tag == TAG_UINT64:
            raw = bytes(val)
            if len(raw) != 8:
                raise ValueError(f"Expected 8 bytes for tag {tag:#x}, got {len(raw)}")
            out.extend(raw)
        else:
            raise ValueError(f"Unsupported VDF tag: {tag:#x}")
    out.append(TAG_END)
    return out


def dumps_vdf(entries: list[tuple[int, str, Any]]) -> bytes:
    """Serialize an ordered VDF entry list back to binary Steam VDF bytes."""
    return bytes(_dump_map(entries))


def compute_appid(exe_quoted: str, app_name: str) -> int:
    """Compute Steam's standard 32-bit Non-Steam shortcut AppID (bit 31 set)."""
    return (zlib.crc32((exe_quoted + app_name).encode("utf-8")) & 0xFFFFFFFF) | 0x80000000


def _desktop_escape(path: Path) -> str:
    return (
        str(path)
        .replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("`", "\\`")
        .replace("$", "\\$")
        .replace("%", "%%")
    )


def write_desktop_entry(target: Path, script_path: Path | None = None,
                        app_name: str = DEFAULT_APP_NAME, icon_path: Path | None = None) -> Path:
    """Write or refresh <target>/SWE1R-Godot.desktop with optional extracted icon."""
    play = script_path or _find_play_script(target)
    icon = icon_path if icon_path is not None else (target / "game" / "data" / "application.png")
    lines = [
        "[Desktop Entry]",
        "Type=Application",
        f"Name={app_name}",
        "Comment=Native Godot 4 port",
        f'Exec="{_desktop_escape(play)}"',
    ]
    if icon.is_file():
        lines.append(f"Icon={_desktop_escape(icon)}")
    lines.extend(["Terminal=false", "Categories=Game;"])
    desktop = target / "SWE1R-Godot.desktop"
    desktop.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    desktop.chmod(0o755)
    return desktop


def _find_launch_entry(target: Path, make_executable: bool = False) -> tuple[Path, str]:
    for name, launch_opts in (("SWE1R-Godot", "--play"), ("Play.sh", ""), ("Spielen.sh", "")):
        candidate = target / name
        if candidate.is_file():
            resolved = candidate.resolve()
            if make_executable and os.name != "nt":
                raw = resolved.read_bytes()
                if b"\r\n" in raw:
                    resolved.write_bytes(raw.replace(b"\r\n", b"\n"))
                resolved.chmod(0o755)
            return resolved, launch_opts
    raise FileNotFoundError(f"SWE1R-Godot, Play.sh, or Spielen.sh not found inside {target}")


def _find_play_script(target: Path, make_executable: bool = False) -> Path:
    return _find_launch_entry(target, make_executable=make_executable)[0]


def _entry_dict(entry: list[tuple[int, str, Any]]) -> dict[str, tuple[int, Any]]:
    return {key.lower(): (tag, val) for tag, key, val in entry}


def _entry_matches(entry: list[tuple[int, str, Any]], play_scripts: set[Path], app_name: str) -> bool:
    fields = _entry_dict(entry)
    name_val = fields.get("appname", (TAG_STRING, ""))[1]
    if isinstance(name_val, str) and name_val.casefold() == app_name.casefold():
        return True
    exe_val = fields.get("exe", (TAG_STRING, ""))[1]
    if isinstance(exe_val, str):
        raw = exe_val.strip().strip('"').strip("'")
        if raw:
            try:
                if Path(raw).resolve() in play_scripts:
                    return True
            except OSError:
                pass
    return False


def _shortcut_icon_path(resolved_target: Path) -> Path:
    steam_icon = resolved_target / "game" / "data" / "steam_icon.png"
    if steam_icon.is_file():
        return steam_icon
    return resolved_target / "game" / "data" / "application.png"


def _find_godot_binary(target: Path, godot_exe: Path | None = None) -> Path | None:
    if godot_exe is not None and godot_exe.is_file():
        return godot_exe
    candidates = [
        target / "engine" / "patcher",
        target / "engine" / "patcher.exe",
        target / "engine" / "SWE1R-Godot-Runtime",
        target / "engine" / "SWE1R-Godot-Runtime.exe",
        target / "engine" / "Godot_v4.7.2-stable_linux.x86_64",
        target / ".runtime" / "Godot_v4.7.2-stable_linux.x86_64",
        target / "engine" / "Godot_v4.7.2-stable_win64_console.exe",
        target / "engine" / "Godot_v4.7.2-stable_win64.exe",
    ]
    for c in candidates:
        if c.is_file():
            return c
    return None


def _find_local_steam_artwork(acc: Path, home: Path | None = None) -> dict[str, Path]:
    home = home or Path.home()
    roots = [
        acc.parents[1] / "appcache" / "librarycache",
        home / ".local" / "share" / "Steam" / "appcache" / "librarycache",
        home / ".steam" / "steam" / "appcache" / "librarycache",
        home / ".steam" / "root" / "appcache" / "librarycache",
        home / ".var" / "app" / "com.valvesoftware.Steam" / ".local" / "share" / "Steam" / "appcache" / "librarycache",
    ]
    found: dict[str, Path] = {}
    for cache in roots:
        if not cache.is_dir():
            continue
        app_dir = cache / STEAM_APPID_SWE1R
        if "capsule" not in found:
            for pat in ("**/library_600x900_2x.jpg", "**/library_600x900_2x.png", "**/library_600x900.jpg", "**/library_600x900.png"):
                matches = sorted(app_dir.glob(pat)) if app_dir.is_dir() else []
                if matches and matches[0].is_file():
                    found["capsule"] = matches[0]
                    break
            if "capsule" not in found:
                flat = cache / f"{STEAM_APPID_SWE1R}_library_600x900.jpg"
                if flat.is_file():
                    found["capsule"] = flat
        if "header" not in found:
            for pat in ("**/header.jpg", "**/header.png"):
                matches = sorted(app_dir.glob(pat)) if app_dir.is_dir() else []
                if matches and matches[0].is_file():
                    found["header"] = matches[0]
                    break
            if "header" not in found:
                flat = cache / f"{STEAM_APPID_SWE1R}_header.jpg"
                if flat.is_file():
                    found["header"] = flat
        if "hero" not in found:
            for pat in ("**/library_hero.jpg", "**/library_hero.png"):
                matches = sorted(app_dir.glob(pat)) if app_dir.is_dir() else []
                if matches and matches[0].is_file():
                    found["hero"] = matches[0]
                    break
            if "hero" not in found:
                flat = cache / f"{STEAM_APPID_SWE1R}_library_hero.jpg"
                if flat.is_file():
                    found["hero"] = flat
    return found


def _download_artwork(urls: tuple[str, ...], dst: Path) -> bool:
    for url in urls:
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "swe1r-godot"})
            with urllib.request.urlopen(req, timeout=10) as resp:
                data = resp.read()
            if len(data) > 1000:
                dst.parent.mkdir(parents=True, exist_ok=True)
                dst.write_bytes(data)
                return True
        except (OSError, urllib.error.URLError, TimeoutError, ValueError):
            continue
    return False


def _ensure_patcher_pck_binary(godot_bin: Path | None) -> Path | None:
    if godot_bin is None or not godot_bin.is_file():
        return godot_bin
    patcher_pck = godot_bin.with_name("patcher.pck")
    if not patcher_pck.is_file():
        return godot_bin
    if godot_bin.stem in ("SWE1R-Godot-Runtime", "game"):
        alias = godot_bin.with_name("patcher" + godot_bin.suffix)
        if not alias.is_file():
            try:
                os.link(godot_bin, alias)
            except FileExistsError:
                pass
            except OSError:
                tmp = godot_bin.with_name(f".{alias.name}.tmp-{os.getpid()}")
                try:
                    shutil.copy2(godot_bin, tmp)
                    os.replace(tmp, alias)
                finally:
                    if tmp.exists():
                        try:
                            tmp.unlink()
                        except OSError:
                            pass
            if os.name != "nt" and alias.is_file():
                try:
                    alias.chmod(0o755)
                except OSError:
                    pass
        if alias.is_file():
            return alias
    return godot_bin


def _compose_or_copy(
    src: Path,
    dst: Path,
    corner: str,
    frac: float,
    margin: int,
    godot_bin: Path | None,
    compose_gd: Path,
    badge_png: Path,
    allow_raw_copy: bool = True,
) -> bool:
    dst.parent.mkdir(parents=True, exist_ok=True)
    runner_bin = _ensure_patcher_pck_binary(godot_bin)
    if runner_bin is not None and badge_png.is_file():
        is_pck = runner_bin.with_suffix(".pck").is_file()
        cmd: list[str] | None = None
        if is_pck:
            cmd = [
                str(runner_bin),
                "--headless",
                "--",
                "--compose-artwork",
                f"--src={src}",
                f"--badge={badge_png}",
                f"--out={dst}",
                f"--corner={corner}",
                f"--frac={frac}",
                f"--margin={margin}",
            ]
        elif compose_gd.is_file():
            cmd = [
                str(runner_bin),
                "--headless",
                "--script", str(compose_gd),
                "--",
                f"--src={src}",
                f"--badge={badge_png}",
                f"--out={dst}",
                f"--corner={corner}",
                f"--frac={frac}",
                f"--margin={margin}",
            ]
        if cmd is not None:
            try:
                proc = subprocess.run(
                    cmd,
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=30,
                    creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0,
                )
                if proc.returncode == 0 and dst.is_file() and dst.stat().st_size > 0:
                    return True
            except (OSError, subprocess.SubprocessError):
                pass
    if allow_raw_copy:
        shutil.copy2(src, dst)
        return True
    return False


def install_steam_artwork(
    target: Path,
    acc: Path,
    appid: int,
    godot_exe: Path | None = None,
    fetch_online: bool = True,
    home: Path | None = None,
    progress_cb: Callable[[str], None] | None = None,
) -> dict[str, str]:
    """Install SWE1R (AppID 808910) Steam grid artwork & badged icon with Godot corner mark."""
    resolved = target.resolve()
    art = _find_local_steam_artwork(acc, home=home)
    godot_bin = _find_godot_binary(resolved, godot_exe=godot_exe)
    tools_here = Path(__file__).resolve().parent
    compose_gd = resolved / "tools" / "compose_steam_artwork.gd"
    if not compose_gd.is_file():
        compose_gd = tools_here / "compose_steam_artwork.gd"
    badge_png = resolved / "tools" / "assets" / "godot_badge.png"
    if not badge_png.is_file():
        badge_png = tools_here / "assets" / "godot_badge.png"

    grid_dir = acc / "config" / "grid"
    grid_dir.mkdir(parents=True, exist_ok=True)
    appid_str = str(int(appid) & 0xFFFFFFFF)
    written: dict[str, str] = {}

    with tempfile.TemporaryDirectory(prefix="swe1r-art-") as tmpdir:
        tmp = Path(tmpdir)
        if "capsule" not in art and fetch_online:
            cap_dl = tmp / "library_600x900.jpg"
            if _download_artwork(STEAM_CDN_CAPSULE_URLS, cap_dl):
                art["capsule"] = cap_dl
        if "header" not in art and fetch_online:
            hdr_dl = tmp / "header.jpg"
            if _download_artwork((STEAM_CDN_HEADER_URL,), hdr_dl):
                art["header"] = hdr_dl

        if progress_cb and art:
            progress_cb("Applying SWE1R Steam Gaming Mode artwork + Godot badge ...")

        if "capsule" in art:
            cap_out = grid_dir / f"{appid_str}p.png"
            if _compose_or_copy(art["capsule"], cap_out, "bl", 0.16, 22, godot_bin, compose_gd, badge_png):
                written["capsule"] = str(cap_out)
        if "header" in art:
            hdr_out = grid_dir / f"{appid_str}.png"
            if _compose_or_copy(art["header"], hdr_out, "tr", 0.27, 12, godot_bin, compose_gd, badge_png):
                written["header"] = str(hdr_out)
        if "hero" in art:
            ext = art["hero"].suffix.lower() if art["hero"].suffix.lower() in (".png", ".jpg") else ".jpg"
            hero_out = grid_dir / f"{appid_str}_hero{ext}"
            shutil.copy2(art["hero"], hero_out)
            written["hero"] = str(hero_out)

    app_icon = resolved / "game" / "data" / "application.png"
    if app_icon.is_file():
        badged_icon = resolved / "game" / "data" / "steam_icon.png"
        if _compose_or_copy(app_icon, badged_icon, "br", 0.40, 6, godot_bin, compose_gd, badge_png, allow_raw_copy=False):
            written["icon"] = str(badged_icon)

    return written


def build_shortcut_entry(
    target: Path,
    app_name: str = DEFAULT_APP_NAME,
    existing: list[tuple[int, str, Any]] | None = None,
) -> list[tuple[int, str, Any]]:
    """Construct a complete Steam Non-Steam shortcut map entry preserving user tags/playtime."""
    resolved_target = target.resolve()
    launch_exe, launch_opts = _find_launch_entry(resolved_target, make_executable=True)
    exe_quoted = f'"{launch_exe}"'
    start_dir = f'"{resolved_target}"'
    icon_file = _shortcut_icon_path(resolved_target)
    icon_str = str(icon_file) if icon_file.is_file() else ""

    existing_fields = _entry_dict(existing) if existing else {}
    last_play = int(existing_fields.get("lastplaytime", (TAG_UINT32, 0))[1] or 0)
    tags_entry = existing_fields.get("tags", (TAG_MAP, []))
    tags_list = list(tags_entry[1]) if tags_entry[0] == TAG_MAP and isinstance(tags_entry[1], list) else []

    return [
        (TAG_UINT32, "appid", compute_appid(exe_quoted, app_name)),
        (TAG_STRING, "AppName", app_name),
        (TAG_STRING, "Exe", exe_quoted),
        (TAG_STRING, "StartDir", start_dir),
        (TAG_STRING, "icon", icon_str),
        (TAG_STRING, "ShortcutPath", ""),
        (TAG_STRING, "LaunchOptions", launch_opts),
        (TAG_UINT32, "IsHidden", 0),
        (TAG_UINT32, "AllowDesktopConfig", 1),
        (TAG_UINT32, "AllowOverlay", 1),
        (TAG_UINT32, "OpenVR", 0),
        (TAG_UINT32, "Devkit", 0),
        (TAG_STRING, "DevkitGameID", ""),
        (TAG_UINT32, "DevkitOverrideAppID", 0),
        (TAG_STRING, "FlatpakAppID", ""),
        (TAG_UINT32, "LastPlayTime", last_play),
        (TAG_MAP, "tags", tags_list),
    ]


def find_steam_userdata_dirs(home: Path | None = None) -> list[Path]:
    """Discover deduplicated numeric Steam account directories under local userdata roots."""
    home = home or Path.home()
    candidates = [
        home / ".local" / "share" / "Steam" / "userdata",
        home / ".steam" / "steam" / "userdata",
        home / ".steam" / "root" / "userdata",
        home / ".var" / "app" / "com.valvesoftware.Steam" / ".local" / "share" / "Steam" / "userdata",
    ]
    seen_roots: set[Path] = set()
    accounts: dict[Path, Path] = {}
    for root in candidates:
        if not root.is_dir():
            continue
        resolved_root = root.resolve()
        if resolved_root in seen_roots:
            continue
        seen_roots.add(resolved_root)
        for child in sorted(resolved_root.iterdir()):
            if child.is_dir() and child.name.isdigit() and child.name != "0":
                accounts.setdefault(child.resolve(), child.resolve())
    return sorted(accounts.values(), key=lambda p: (p.name, str(p)))


def is_steam_running() -> bool:
    """Return True on Linux if a running 'steam' client process is present."""
    if sys.platform != "linux":
        return False
    proc = Path("/proc")
    if not proc.is_dir():
        return False
    for entry in proc.iterdir():
        if not entry.name.isdigit():
            continue
        try:
            comm = (entry / "comm").read_text(encoding="utf-8", errors="ignore").strip()
            if comm == "steam":
                return True
        except OSError:
            continue
    return False


def ensure_steam_closed(timeout: float = 12.0, progress_cb: Callable[[str], None] | None = None) -> bool:
    """Ask Steam to exit cleanly via steam -shutdown before touching shortcuts.vdf."""
    if not is_steam_running():
        return False
    if progress_cb:
        progress_cb("Closing Steam safely so shortcuts.vdf is not overwritten ...")
    cmd: list[str] | None = None
    steam_bin = shutil.which("steam")
    if steam_bin:
        cmd = [steam_bin, "-shutdown"]
    elif shutil.which("flatpak"):
        cmd = ["flatpak", "run", "com.valvesoftware.Steam", "-shutdown"]
    if cmd:
        try:
            subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=5)
        except (OSError, subprocess.SubprocessError):
            pass

    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if not is_steam_running():
            return True
        time.sleep(0.4)
    raise RuntimeError("Steam is still running. Please close Steam from the system tray and click Add to Steam again.")


def _get_shortcuts_map(root_entries: list[tuple[int, str, Any]]) -> tuple[int, str, list[tuple[int, str, Any]]]:
    for idx, (tag, key, val) in enumerate(root_entries):
        if tag == TAG_MAP and key.lower() == "shortcuts" and isinstance(val, list):
            return idx, key, val
    raise ValueError(VDF_ERROR_MSG)


def _target_play_scripts(target: Path) -> set[Path]:
    resolved = target.resolve()
    out: set[Path] = set()
    for name in ("SWE1R-Godot", "Play.sh", "Spielen.sh"):
        p = resolved / name
        out.add(p)
        try:
            out.add(p.resolve())
        except OSError:
            pass
    return out


def _atomic_write_vdf(vdf_path: Path, data: bytes) -> None:
    vdf_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = vdf_path.with_name(vdf_path.name + ".tmp")
    tmp.write_bytes(data)
    if os.name != "nt":
        tmp.chmod(0o644)
    os.replace(tmp, vdf_path)


def shortcut_status(
    target: Path,
    app_name: str = DEFAULT_APP_NAME,
    home: Path | None = None,
) -> dict[str, Any]:
    """Inspect Steam accounts and whether target already has an active shortcut."""
    resolved = target.expanduser().resolve()
    accounts = find_steam_userdata_dirs(home)
    scripts = _target_play_scripts(resolved)
    installed = False
    for acc in accounts:
        vdf_path = acc / "config" / "shortcuts.vdf"
        if not vdf_path.is_file():
            continue
        try:
            root_entries = loads_vdf(vdf_path.read_bytes())
            _, _, sc_entries = _get_shortcuts_map(root_entries)
        except ValueError:
            continue
        if any(tag == TAG_MAP and _entry_matches(val, scripts, app_name) for tag, _, val in sc_entries):
            installed = True
            break
    icon_file = _shortcut_icon_path(resolved)
    return {
        "steam_found": bool(accounts),
        "accounts": [a.name for a in accounts],
        "installed": installed,
        "steam_running": is_steam_running(),
        "icon": str(icon_file) if icon_file.is_file() else "",
    }


def add_shortcut(
    target: Path,
    app_name: str = DEFAULT_APP_NAME,
    close_steam: bool = True,
    home: Path | None = None,
    progress_cb: Callable[[str], None] | None = None,
    godot_exe: Path | None = None,
    fetch_artwork: bool = True,
) -> dict[str, Any]:
    """Insert or update the SWE1R-Godot Non-Steam shortcut and grid artwork for all local Steam accounts."""
    resolved = target.expanduser().resolve()
    launch_exe, _ = _find_launch_entry(resolved, make_executable=True)
    scripts = _target_play_scripts(resolved)
    accounts = find_steam_userdata_dirs(home)
    if not accounts:
        raise ValueError("No Steam user profile found under ~/.local/share/Steam/userdata.")

    steam_closed = False
    if is_steam_running():
        if close_steam:
            steam_closed = ensure_steam_closed(progress_cb=progress_cb)
        else:
            raise RuntimeError("Steam is currently running. Close Steam first or pass --close-steam.")

    # Parse and validate all shortcuts.vdf files before writing any artwork or VDF edits.
    parsed_accounts: list[tuple[Path, Path, bytes, list[tuple[int, str, Any]]]] = []
    for acc in accounts:
        vdf_path = acc / "config" / "shortcuts.vdf"
        if vdf_path.is_file():
            raw = vdf_path.read_bytes()
            root_entries = loads_vdf(raw)
        else:
            raw = b""
            root_entries = [(TAG_MAP, "shortcuts", [])]
        _get_shortcuts_map(root_entries)
        parsed_accounts.append((acc, vdf_path, raw, root_entries))

    exe_quoted = f'"{launch_exe}"'
    appid = compute_appid(exe_quoted, app_name)
    added = 0
    updated = 0
    last_entry: list[tuple[int, str, Any]] | None = None
    last_artwork: dict[str, str] = {}

    for acc, vdf_path, raw, root_entries in parsed_accounts:
        config_dir = acc / "config"
        config_dir.mkdir(parents=True, exist_ok=True)
        if raw:
            vdf_path.with_name("shortcuts.vdf.swe1r-backup").write_bytes(raw)

        map_idx, map_key, sc_entries = _get_shortcuts_map(root_entries)
        kept: list[tuple[int, str, Any]] = []
        matched_existing: list[tuple[int, str, Any]] | None = None
        for tag, _, val in sc_entries:
            if tag == TAG_MAP and _entry_matches(val, scripts, app_name):
                if matched_existing is None:
                    matched_existing = val
                continue
            kept.append((tag, str(len(kept)), val))

        last_artwork = install_steam_artwork(
            resolved,
            acc,
            appid,
            godot_exe=godot_exe,
            fetch_online=fetch_artwork,
            home=home,
            progress_cb=progress_cb,
        )
        new_entry = build_shortcut_entry(resolved, app_name=app_name, existing=matched_existing)
        last_entry = new_entry
        if matched_existing is not None:
            updated += 1
        else:
            added += 1
        kept.append((TAG_MAP, str(len(kept)), new_entry))
        root_entries[map_idx] = (TAG_MAP, map_key, kept)
        _atomic_write_vdf(vdf_path, dumps_vdf(root_entries))

    if os.name != "nt" and launch_exe.name != "SWE1R-Godot":
        write_desktop_entry(resolved, script_path=launch_exe, app_name=app_name)

    fields = _entry_dict(last_entry or [])
    return {
        "accounts": [a.name for a in accounts],
        "added": added,
        "updated": updated,
        "steam_closed": steam_closed,
        "appid": int(fields.get("appid", (TAG_UINT32, 0))[1]),
        "exe": str(fields.get("exe", (TAG_STRING, ""))[1]),
        "launch_options": str(fields.get("launchoptions", (TAG_STRING, ""))[1]),
        "icon": str(fields.get("icon", (TAG_STRING, ""))[1]),
        "artwork": last_artwork,
    }


def _remove_grid_artwork(acc: Path, appid: int) -> None:
    grid_dir = acc / "config" / "grid"
    if not grid_dir.is_dir():
        return
    appid_str = str(int(appid) & 0xFFFFFFFF)
    for name in (f"{appid_str}p.png", f"{appid_str}p.jpg", f"{appid_str}.png", f"{appid_str}.jpg",
                 f"{appid_str}_hero.png", f"{appid_str}_hero.jpg"):
        p = grid_dir / name
        if p.is_file():
            p.unlink()


def remove_shortcut(
    target: Path,
    app_name: str = DEFAULT_APP_NAME,
    close_steam: bool = True,
    home: Path | None = None,
    progress_cb: Callable[[str], None] | None = None,
) -> dict[str, Any]:
    """Remove matching SWE1R-Godot shortcuts and associated grid artwork cleanly."""
    resolved = target.expanduser().resolve()
    scripts = _target_play_scripts(resolved)
    accounts = find_steam_userdata_dirs(home)
    if not accounts:
        raise ValueError("No Steam user profile found under ~/.local/share/Steam/userdata.")

    steam_closed = False
    if is_steam_running():
        if close_steam:
            steam_closed = ensure_steam_closed(progress_cb=progress_cb)
        else:
            raise RuntimeError("Steam is currently running. Close Steam first or pass --close-steam.")

    removed = 0
    for acc in accounts:
        vdf_path = acc / "config" / "shortcuts.vdf"
        if not vdf_path.is_file():
            continue
        raw = vdf_path.read_bytes()
        if not raw:
            continue
        root_entries = loads_vdf(raw)
        vdf_path.with_name("shortcuts.vdf.swe1r-backup").write_bytes(raw)
        map_idx, map_key, sc_entries = _get_shortcuts_map(root_entries)
        kept: list[tuple[int, str, Any]] = []
        acc_removed = 0
        removed_ids: list[int] = []
        for tag, _, val in sc_entries:
            if tag == TAG_MAP and _entry_matches(val, scripts, app_name):
                acc_removed += 1
                fields = _entry_dict(val)
                aid = fields.get("appid")
                if aid and aid[0] == TAG_UINT32:
                    removed_ids.append(int(aid[1]))
                continue
            kept.append((tag, str(len(kept)), val))
        if acc_removed:
            removed += acc_removed
            root_entries[map_idx] = (TAG_MAP, map_key, kept)
            _atomic_write_vdf(vdf_path, dumps_vdf(root_entries))
            for aid in removed_ids:
                _remove_grid_artwork(acc, aid)

    return {"accounts": [a.name for a in accounts], "removed": removed, "steam_closed": steam_closed}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["status", "add", "remove"])
    parser.add_argument("--target", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--name", default=DEFAULT_APP_NAME)
    parser.add_argument("--close-steam", action="store_true")
    parser.add_argument("--godot", type=Path)
    args = parser.parse_args()

    try:
        if args.action == "status":
            print(json.dumps(shortcut_status(args.target, app_name=args.name), ensure_ascii=False))
        elif args.action == "add":
            res = add_shortcut(args.target, app_name=args.name, close_steam=bool(args.close_steam), godot_exe=args.godot)
            print(json.dumps(res, ensure_ascii=False))
        elif args.action == "remove":
            res = remove_shortcut(args.target, app_name=args.name, close_steam=bool(args.close_steam))
            print(json.dumps(res, ensure_ascii=False))
    except (OSError, ValueError, RuntimeError, FileNotFoundError) as exc:
        print(str(exc), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
