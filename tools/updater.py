#!/usr/bin/env python3
"""Self-contained cross-platform launcher updater for SWE1R-Godot (Windows & Linux/Steam Deck)."""
from __future__ import annotations

import argparse
import ctypes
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
import time
import urllib.request
import zipfile

GITHUB_REPO = "NuclearMeltdown/swe1r-godot"
DEFAULT_API_URL = f"https://api.github.com/repos/{GITHUB_REPO}/releases/latest"
PROTECTED_PREFIXES = (
    "game/data/",
    "tools/venv/",
    ".runtime/",
    "installer-logs/",
    "game/.godot/",
    "patcher/.godot/",
    ".update-staging/",
    ".git/",
)
PROTECTED_FILES = {"port-install.json"}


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


def read_current_version(root: Path) -> str:
    vf = root / "VERSION"
    if vf.is_file():
        val = vf.read_text(encoding="utf-8").strip().lstrip("vV")
        if val:
            return val
    return "0.2.4"


def parse_version(raw: str) -> tuple[tuple[int, ...], int, str]:
    cleaned = raw.strip().lstrip("vV")
    core, _, pre = cleaned.partition("-")
    nums: list[int] = []
    for part in core.split("."):
        m = re.match(r"^(\d+)", part.strip())
        nums.append(int(m.group(1)) if m else 0)
    while len(nums) < 3:
        nums.append(0)
    return (tuple(nums), 1 if not pre else 0, pre)


def select_platform_asset(assets: list[dict], platform_name: str | None = None) -> dict | None:
    plat = platform_name or ("windows" if os.name == "nt" else "linux")
    suffix = "-win64.zip" if plat == "windows" else "-linux-x86_64.tar.gz"
    for asset in assets:
        if str(asset.get("name", "")).lower().endswith(suffix):
            return asset
    return None


def check_for_update(root: Path, api_url: str | None = None, timeout: float = 8.0,
                     platform_name: str | None = None) -> dict:
    root = root.expanduser().resolve()
    current = read_current_version(root)
    url = api_url or DEFAULT_API_URL
    try:
        req = urllib.request.Request(
            url,
            headers={
                "User-Agent": "swe1r-godot-updater",
                "Accept": "application/vnd.github+json",
            },
        )
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            release = json.load(resp)
        tag = str(release.get("tag_name") or release.get("name") or "").strip()
        latest = tag.lstrip("vV")
        if not latest:
            raise ValueError("Release tag missing in API response.")
        asset = select_platform_asset(release.get("assets", []), platform_name=platform_name)
        digest = str((asset or {}).get("digest") or "")
        if digest.lower().startswith("sha256:"):
            digest = digest.split(":", 1)[1].strip().lower()
        else:
            digest = ""
        update_available = bool(asset) and (parse_version(latest) > parse_version(current))
        return {
            "ok": True,
            "current": current,
            "latest": latest,
            "update_available": update_available,
            "release_name": str(release.get("name") or tag),
            "release_url": str(release.get("html_url") or f"https://github.com/{GITHUB_REPO}/releases/latest"),
            "asset_name": str((asset or {}).get("name") or ""),
            "asset_url": str((asset or {}).get("browser_download_url") or ""),
            "asset_size": int((asset or {}).get("size") or 0),
            "asset_sha256": digest,
            "notes": str(release.get("body") or ""),
        }
    except Exception as exc:
        return {
            "ok": False,
            "current": current,
            "latest": current,
            "update_available": False,
            "error": str(exc),
        }


def _file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(131072)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def _safe_extract_zip(archive: Path, dest: Path) -> None:
    dest_resolved = dest.resolve()
    with zipfile.ZipFile(archive, "r") as zf:
        for member in zf.infolist():
            if (member.external_attr >> 16) & 0o170000 == 0o120000:
                raise ValueError(f"Symlink entries are forbidden in update archive: {member.filename}")
            target = (dest_resolved / member.filename).resolve()
            if not target.is_relative_to(dest_resolved):
                raise ValueError(f"Unsafe zip member path: {member.filename}")
        zf.extractall(dest_resolved)


def _safe_extract_tar(archive: Path, dest: Path) -> None:
    dest_resolved = dest.resolve()
    with tarfile.open(archive, "r:*") as tar:
        members = tar.getmembers()
        for member in members:
            if member.issym() or member.islnk():
                raise ValueError(f"Link entries are forbidden in update archive: {member.name}")
            target = (dest_resolved / member.name).resolve()
            if not target.is_relative_to(dest_resolved):
                raise ValueError(f"Unsafe tar member path: {member.name}")
        tar.extractall(dest_resolved, members=members, filter="data")


def _default_relaunch_cmd(root: Path, payload: Path) -> list[str]:
    if os.name == "nt":
        if (payload / "SWE1R-Godot.exe").is_file() or (root / "SWE1R-Godot.exe").is_file():
            return [str(root / "SWE1R-Godot.exe")]
        godot = root / "engine" / "Godot_v4.7.2-stable_win64.exe"
        if godot.is_file():
            return [str(godot), "--path", str(root / "patcher")]
        return []
    if (payload / "SWE1R-Godot").is_file() or (root / "SWE1R-Godot").is_file():
        return [str(root / "SWE1R-Godot")]
    rt = root / "engine" / "SWE1R-Godot-Runtime"
    if (payload / "engine" / "SWE1R-Godot-Runtime").is_file() or rt.is_file():
        return [str(rt)]
    return []


def stage_update(root: Path, url: str, target_version: str, expected_sha256: str = "",
                 progress: Progress | None = None, force_git: bool = False) -> dict:
    progress = progress or Progress(None)
    root = root.expanduser().resolve()
    target_version = target_version.strip().lstrip("vV")
    if (root / ".git").exists() and not force_git:
        raise ValueError("Git repository detected — use git pull instead of self-update.")

    staging = root / ".update-staging"
    if staging.exists():
        shutil.rmtree(staging, ignore_errors=True)
    staging.mkdir(parents=True, exist_ok=True)

    clean_url = url.split("?", 1)[0].lower()
    is_zip = clean_url.endswith(".zip")
    archive = staging / ("release.zip" if is_zip else "release.tar.gz")
    part = staging / (archive.name + ".part")

    progress.emit("update", f"Downloading update v{target_version} ...", 5)
    req = urllib.request.Request(url, headers={"User-Agent": "swe1r-godot-updater"})
    h = hashlib.sha256()
    done = 0
    last_mib = -1
    with urllib.request.urlopen(req, timeout=180) as resp, part.open("wb") as f:
        total = int(resp.headers.get("Content-Length") or 0)
        while True:
            chunk = resp.read(131072)
            if not chunk:
                break
            f.write(chunk)
            h.update(chunk)
            done += len(chunk)
            mib = done // 1048576
            if mib != last_mib:
                last_mib = mib
                if total > 0:
                    pct = 5 + min(65, int(65 * done / total))
                    progress.emit("update", f"Downloading v{target_version} ({mib} / {max(1, total // 1048576)} MiB) ...", pct)
                else:
                    progress.emit("update", f"Downloading v{target_version} ({mib} MiB) ...", min(70, 5 + mib))

    got_sha = h.hexdigest().lower()
    exp_sha = expected_sha256.removeprefix("sha256:").strip().lower()
    if exp_sha and got_sha != exp_sha:
        part.unlink(missing_ok=True)
        raise ValueError(f"Update checksum mismatch (expected {exp_sha[:12]}..., got {got_sha[:12]}...).")
    part.replace(archive)

    progress.emit("update", f"Verifying & extracting v{target_version} ...", 76)
    raw_dir = staging / "raw"
    raw_dir.mkdir(parents=True, exist_ok=True)
    if is_zip:
        _safe_extract_zip(archive, raw_dir)
    else:
        _safe_extract_tar(archive, raw_dir)
    archive.unlink(missing_ok=True)

    payload = staging / "payload"
    entries = list(raw_dir.iterdir())
    if len(entries) == 1 and entries[0].is_dir():
        entries[0].rename(payload)
        raw_dir.rmdir()
    else:
        raw_dir.rename(payload)

    has_pck_layout = (payload / "engine" / "game.pck").is_file() and (payload / "engine" / "patcher.pck").is_file()
    has_src_layout = (payload / "patcher" / "main.gd").is_file() and (payload / "game" / "project.godot").is_file()
    if not (has_pck_layout or has_src_layout):
        raise ValueError("Update archive does not contain a valid SWE1R-Godot release layout.")

    finisher = staging / "apply_staged.py"
    shutil.copy2(Path(__file__).resolve(), finisher)
    plan = {
        "root": str(root),
        "payload": str(payload),
        "from_version": read_current_version(root),
        "to_version": target_version,
        "relaunch_cmd": _default_relaunch_cmd(root, payload),
        "protected_prefixes": list(PROTECTED_PREFIXES),
        "protected_files": sorted(PROTECTED_FILES),
    }
    plan_path = staging / "plan.json"
    plan_path.write_text(json.dumps(plan, indent=2), encoding="utf-8")

    progress.emit(
        "staged",
        f"Update v{target_version} ready — restarting launcher ...",
        100,
        plan=str(plan_path),
        finisher=str(finisher),
        version=target_version,
    )
    return plan


def _wait_for_pid_exit(pid: int, timeout_s: float = 15.0) -> None:
    if pid <= 0:
        return
    if os.name == "nt":
        SYNCHRONIZE = 0x00100000
        kernel32 = ctypes.windll.kernel32
        handle = kernel32.OpenProcess(SYNCHRONIZE, False, int(pid))
        if handle:
            try:
                kernel32.WaitForSingleObject(handle, int(timeout_s * 1000))
            finally:
                kernel32.CloseHandle(handle)
        time.sleep(0.25)
        return
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        try:
            os.kill(pid, 0)
        except OSError:
            break
        time.sleep(0.1)


def _is_protected(rel: str, prefixes: tuple[str, ...], files: set[str]) -> bool:
    return rel in files or any(rel.startswith(p) for p in prefixes)


def _replace_with_retry(src_tmp: Path, dst: Path, retries: int = 12) -> None:
    for attempt in range(retries):
        try:
            os.replace(src_tmp, dst)
            return
        except PermissionError:
            if attempt + 1 >= retries:
                raise
            time.sleep(0.2)


def _relaunch_detached(cmd: list[str], cwd: Path) -> None:
    if not cmd:
        return
    exe = Path(cmd[0])
    if not exe.is_file():
        return
    if os.name == "nt":
        flags = 0x00000008 | 0x00000200  # DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP
        subprocess.Popen(cmd, cwd=str(cwd), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, creationflags=flags)
    else:
        subprocess.Popen(cmd, cwd=str(cwd), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)


def apply_staged_plan(plan_path: Path, wait_pid: int = 0, relaunch: bool = True) -> dict:
    plan_path = plan_path.expanduser().resolve()
    plan = json.loads(plan_path.read_text(encoding="utf-8"))
    root = Path(plan["root"]).resolve()
    payload = Path(plan["payload"]).resolve()
    prefixes = tuple(plan.get("protected_prefixes", PROTECTED_PREFIXES))
    files = set(plan.get("protected_files", PROTECTED_FILES))
    from_ver = str(plan.get("from_version", ""))
    to_ver = str(plan.get("to_version", ""))
    logs_dir = root / "installer-logs"
    logs_dir.mkdir(parents=True, exist_ok=True)
    result_file = logs_dir / "last-update.json"

    _wait_for_pid_exit(wait_pid)

    updated = 0
    skipped = 0
    try:
        for src in sorted(payload.rglob("*")):
            if not src.is_file():
                continue
            rel = src.relative_to(payload).as_posix()
            if _is_protected(rel, prefixes, files):
                continue
            dst = root / rel
            if dst.is_file() and dst.stat().st_size == src.stat().st_size:
                if _file_sha256(dst) == _file_sha256(src):
                    if os.name != "nt" and (rel == "SWE1R-Godot" or rel.endswith(".sh") or rel.startswith("engine/Godot_") or rel in ("engine/SWE1R-Godot-Runtime", "engine/game", "engine/patcher")):
                        dst.chmod(0o755)
                    skipped += 1
                    continue
            dst.parent.mkdir(parents=True, exist_ok=True)
            tmp = dst.with_name(f".{dst.name}.upd-{os.getpid()}")
            shutil.copy2(src, tmp)
            if os.name != "nt" and (rel == "SWE1R-Godot" or rel.endswith(".sh") or rel.startswith("engine/Godot_") or rel in ("engine/SWE1R-Godot-Runtime", "engine/game", "engine/patcher")):
                tmp.chmod(0o755)
            _replace_with_retry(tmp, dst)
            updated += 1

        if (payload / "engine" / "game.pck").is_file() and (payload / "engine" / "patcher.pck").is_file():
            for stale in (
                "engine/game.exe",
                "engine/patcher.exe",
                "engine/game",
                "engine/patcher",
                "engine/Godot_v4.7.2-stable_win64.exe",
                "engine/Godot_v4.7.2-stable_win64_console.exe",
                "engine/Godot_v4.7.2-stable_linux.x86_64",
            ):
                sp = root / stale
                if sp.is_file():
                    try:
                        sp.unlink()
                    except OSError:
                        pass

        cache_cfg = root / "game" / ".godot" / "global_script_class_cache.cfg"
        if cache_cfg.is_file():
            cache_cfg.unlink()

        res = {
            "ok": True,
            "from": from_ver,
            "to": to_ver,
            "updated": updated,
            "skipped": skipped,
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }
        result_file.write_text(json.dumps(res, indent=2), encoding="utf-8")
        shutil.rmtree(payload, ignore_errors=True)
        return res
    except Exception as exc:
        err = {
            "ok": False,
            "from": from_ver,
            "to": to_ver,
            "error": str(exc),
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }
        result_file.write_text(json.dumps(err, indent=2), encoding="utf-8")
        (logs_dir / "update-error.log").write_text(str(exc) + "\n", encoding="utf-8")
        raise
    finally:
        if relaunch:
            try:
                _relaunch_detached(list(plan.get("relaunch_cmd", [])), root)
            except Exception:
                pass


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["check", "stage", "apply"])
    parser.add_argument("--target", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--api-url")
    parser.add_argument("--url")
    parser.add_argument("--version", default="")
    parser.add_argument("--sha256", default="")
    parser.add_argument("--plan", type=Path)
    parser.add_argument("--wait-pid", type=int, default=0)
    parser.add_argument("--no-relaunch", action="store_true")
    parser.add_argument("--force-git", action="store_true")
    parser.add_argument("--progress", type=Path)
    args = parser.parse_args()

    if args.action == "check":
        res = check_for_update(args.target, api_url=args.api_url)
        print(json.dumps(res, ensure_ascii=False))
        return 0

    if args.action == "apply":
        if not args.plan:
            parser.error("--plan is required for apply")
        res = apply_staged_plan(args.plan, wait_pid=args.wait_pid, relaunch=not args.no_relaunch)
        print(json.dumps(res, ensure_ascii=False))
        return 0

    progress = Progress(args.progress)
    try:
        url = args.url
        ver = args.version
        sha = args.sha256
        if not url:
            chk = check_for_update(args.target, api_url=args.api_url)
            if not chk.get("ok"):
                raise RuntimeError(chk.get("error", "Failed to query GitHub releases."))
            if not chk.get("update_available"):
                progress.emit("done", f"Already up to date (v{chk['current']}).", 100)
                return 0
            url = chk["asset_url"]
            ver = chk["latest"]
            sha = chk.get("asset_sha256", "")
        stage_update(args.target, url, ver or "latest", expected_sha256=sha, progress=progress, force_git=args.force_git)
        return 0
    except Exception as exc:
        progress.emit("error", str(exc), 0)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
