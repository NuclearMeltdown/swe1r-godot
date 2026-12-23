#!/usr/bin/env python3
"""Fetch only the needed Godot 4.7.2 release export templates via HTTP Range requests (~63 MiB instead of 1.28 GiB)."""
from __future__ import annotations

import argparse
from pathlib import Path
import struct
import sys
import urllib.request
import zlib

ROOT = Path(__file__).resolve().parents[1]
GODOT_VERSION = "4.7.2.stable"
TPZ_URL = "https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz"
TEMPLATE_DIR = ROOT / "engine" / "editor_data" / "export_templates" / GODOT_VERSION

WANTED = {
    "templates/windows_release_x86_64.exe": "windows_release_x86_64.exe",
    "templates/linux_release.x86_64": "linux_release.x86_64",
    "templates/version.txt": "version.txt",
}


def _http_range(url: str, start: int, end: int, timeout: float = 60.0) -> bytes:
    req = urllib.request.Request(
        url,
        headers={"Range": f"bytes={start}-{end}", "User-Agent": "swe1r-godot-template-fetcher"},
    )
    chunks: list[bytes] = []
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        while True:
            blk = resp.read(131072)
            if not blk:
                break
            chunks.append(blk)
    return b"".join(chunks)


def fetch_templates(
    out_dir: Path = TEMPLATE_DIR,
    force: bool = False,
    platform_filter: str = "all",
    single_out: Path | None = None,
) -> dict[str, Path]:
    if platform_filter == "windows":
        wanted = {"templates/windows_release_x86_64.exe": "windows_release_x86_64.exe"}
    elif platform_filter == "linux":
        wanted = {"templates/linux_release.x86_64": "linux_release.x86_64"}
    else:
        wanted = dict(WANTED)

    if single_out is not None:
        if len(wanted) != 1:
            raise ValueError("--out requires --platform windows or --platform linux")
        single_out.parent.mkdir(parents=True, exist_ok=True)
        only_src = next(iter(wanted))
        targets = {only_src: single_out}
    else:
        out_dir.mkdir(parents=True, exist_ok=True)
        targets = {src: out_dir / dst for src, dst in wanted.items()}
    if not force and all(p.is_file() and p.stat().st_size > 0 for p in targets.values()):
        return targets

    head = urllib.request.Request(TPZ_URL, method="HEAD", headers={"User-Agent": "swe1r-godot-template-fetcher"})
    with urllib.request.urlopen(head, timeout=30) as resp:
        final_url = resp.geturl()
        total_size = int(resp.headers["Content-Length"])

    tail_len = min(65536, total_size)
    tail = _http_range(final_url, total_size - tail_len, total_size - 1)
    eocd = tail.rfind(b"PK\x05\x06")
    if eocd < 0:
        raise RuntimeError("ZIP End-of-Central-Directory signature not found.")
    cd_size, cd_off = struct.unpack_from("<II", tail, eocd + 12)
    cd = _http_range(final_url, cd_off, cd_off + cd_size - 1)

    entries: dict[str, tuple[int, int, int, int, int]] = {}
    pos = 0
    while pos < len(cd):
        if cd[pos:pos + 4] != b"PK\x01\x02":
            raise RuntimeError("Invalid ZIP Central Directory record.")
        comp_method = struct.unpack_from("<H", cd, pos + 10)[0]
        crc32_val = struct.unpack_from("<I", cd, pos + 16)[0]
        comp_size, uncomp_size, nlen, elen, clen = struct.unpack_from("<IIHHH", cd, pos + 20)
        lhoff = struct.unpack_from("<I", cd, pos + 42)[0]
        name = cd[pos + 46:pos + 46 + nlen].decode("utf-8")
        if name in wanted:
            entries[name] = (comp_method, crc32_val, comp_size, uncomp_size, lhoff)
        pos += 46 + nlen + elen + clen

    missing = [k for k in wanted if k not in entries]
    if missing:
        raise FileNotFoundError(f"Missing export template archive entries: {missing}")

    for src_name, dst_path in targets.items():
        if not force and dst_path.is_file() and dst_path.stat().st_size == entries[src_name][3]:
            continue
        comp_method, crc32_val, comp_size, uncomp_size, lhoff = entries[src_name]
        print(f"Downloading {src_name} ({comp_size / 1048576:.2f} MiB compressed) ...", flush=True)
        # Fetch Local File Header + payload + generous header slack in one Range request
        blob = _http_range(final_url, lhoff, lhoff + 30 + 256 + comp_size - 1, timeout=180)
        if blob[:4] != b"PK\x03\x04":
            raise RuntimeError(f"Invalid ZIP local file header for {src_name}")
        lh_nlen, lh_elen = struct.unpack_from("<HH", blob, 26)
        data_start = 30 + lh_nlen + lh_elen
        comp_data = blob[data_start:data_start + comp_size]
        if len(comp_data) < comp_size:
            extra = _http_range(final_url, lhoff + len(blob), lhoff + data_start + comp_size - 1, timeout=60)
            comp_data = (blob + extra)[data_start:data_start + comp_size]
        if comp_method == 8:
            raw = zlib.decompress(comp_data, -zlib.MAX_WBITS)
        elif comp_method == 0:
            raw = comp_data
        else:
            raise ValueError(f"Unsupported ZIP compression method {comp_method} for {src_name}")
        if len(raw) != uncomp_size:
            raise ValueError(f"Size mismatch for {src_name}: expected {uncomp_size}, got {len(raw)}")
        if (zlib.crc32(raw) & 0xFFFFFFFF) != crc32_val:
            raise ValueError(f"CRC-32 mismatch for {src_name}")
        part = dst_path.with_suffix(dst_path.suffix + ".part")
        part.write_bytes(raw)
        if src_name.endswith("linux_release.x86_64"):
            try:
                part.chmod(0o755)
            except OSError:
                pass
        part.replace(dst_path)
        print(f"  -> {dst_path.name} ({len(raw) / 1048576:.2f} MiB)", flush=True)

    return targets


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=TEMPLATE_DIR)
    parser.add_argument("--platform", choices=["all", "windows", "linux"], default="all")
    parser.add_argument("--out", type=Path, default=None, help="Write single template binary directly to this path")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()
    fetch_templates(args.out_dir, force=args.force, platform_filter=args.platform, single_out=args.out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
