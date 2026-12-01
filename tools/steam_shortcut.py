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
import time
from typing import Any, Callable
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


def _find_play_script(target: Path, make_executable: bool = False) -> Path:
    for name in ("Play.sh", "Spielen.sh"):
        candidate = target / name
        if candidate.is_file():
            resolved = candidate.resolve()
            if make_executable and os.name != "nt":
                raw = resolved.read_bytes()
                if b"\r\n" in raw:
                    resolved.write_bytes(raw.replace(b"\r\n", b"\n"))
                resolved.chmod(0o755)
            return resolved
    raise FileNotFoundError(f"Play.sh or Spielen.sh not found inside {target}")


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


def build_shortcut_entry(
    target: Path,
    app_name: str = DEFAULT_APP_NAME,
    existing: list[tuple[int, str, Any]] | None = None,
) -> list[tuple[int, str, Any]]:
    """Construct a complete Steam Non-Steam shortcut map entry preserving user tags/playtime."""
    resolved_target = target.resolve()
    play_sh = _find_play_script(resolved_target, make_executable=True)
    exe_quoted = f'"{play_sh}"'
    start_dir = f'"{resolved_target}"'
    icon_file = resolved_target / "game" / "data" / "application.png"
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
        (TAG_STRING, "LaunchOptions", ""),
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
    for name in ("Play.sh", "Spielen.sh"):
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
    icon_file = resolved / "game" / "data" / "application.png"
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
) -> dict[str, Any]:
    """Insert or update the SWE1R-Godot Non-Steam shortcut for all local Steam accounts."""
    resolved = target.expanduser().resolve()
    play_sh = _find_play_script(resolved, make_executable=True)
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

    added = 0
    updated = 0
    last_entry: list[tuple[int, str, Any]] | None = None
    for acc in accounts:
        config_dir = acc / "config"
        config_dir.mkdir(parents=True, exist_ok=True)
        vdf_path = config_dir / "shortcuts.vdf"
        if vdf_path.is_file():
            raw = vdf_path.read_bytes()
            root_entries = loads_vdf(raw)
            if raw:
                vdf_path.with_name("shortcuts.vdf.swe1r-backup").write_bytes(raw)
        else:
            root_entries = [(TAG_MAP, "shortcuts", [])]

        map_idx, map_key, sc_entries = _get_shortcuts_map(root_entries)
        kept: list[tuple[int, str, Any]] = []
        matched_existing: list[tuple[int, str, Any]] | None = None
        for tag, _, val in sc_entries:
            if tag == TAG_MAP and _entry_matches(val, scripts, app_name):
                if matched_existing is None:
                    matched_existing = val
                continue
            kept.append((tag, str(len(kept)), val))

        new_entry = build_shortcut_entry(resolved, app_name=app_name, existing=matched_existing)
        last_entry = new_entry
        if matched_existing is not None:
            updated += 1
        else:
            added += 1
        kept.append((TAG_MAP, str(len(kept)), new_entry))
        root_entries[map_idx] = (TAG_MAP, map_key, kept)
        _atomic_write_vdf(vdf_path, dumps_vdf(root_entries))

    if os.name != "nt":
        write_desktop_entry(resolved, script_path=play_sh, app_name=app_name)

    fields = _entry_dict(last_entry or [])
    return {
        "accounts": [a.name for a in accounts],
        "added": added,
        "updated": updated,
        "steam_closed": steam_closed,
        "appid": int(fields.get("appid", (TAG_UINT32, 0))[1]),
        "exe": str(fields.get("exe", (TAG_STRING, ""))[1]),
        "icon": str(fields.get("icon", (TAG_STRING, ""))[1]),
    }


def remove_shortcut(
    target: Path,
    app_name: str = DEFAULT_APP_NAME,
    close_steam: bool = True,
    home: Path | None = None,
    progress_cb: Callable[[str], None] | None = None,
) -> dict[str, Any]:
    """Remove matching SWE1R-Godot shortcuts and re-index remaining shortcuts cleanly."""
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
        for tag, _, val in sc_entries:
            if tag == TAG_MAP and _entry_matches(val, scripts, app_name):
                acc_removed += 1
                continue
            kept.append((tag, str(len(kept)), val))
        if acc_removed:
            removed += acc_removed
            root_entries[map_idx] = (TAG_MAP, map_key, kept)
            _atomic_write_vdf(vdf_path, dumps_vdf(root_entries))

    return {"accounts": [a.name for a in accounts], "removed": removed, "steam_closed": steam_closed}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["status", "add", "remove"])
    parser.add_argument("--target", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--name", default=DEFAULT_APP_NAME)
    parser.add_argument("--close-steam", action="store_true")
    args = parser.parse_args()

    try:
        if args.action == "status":
            print(json.dumps(shortcut_status(args.target, app_name=args.name), ensure_ascii=False))
        elif args.action == "add":
            res = add_shortcut(args.target, app_name=args.name, close_steam=bool(args.close_steam))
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
