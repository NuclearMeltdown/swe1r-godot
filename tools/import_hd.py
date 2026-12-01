#!/usr/bin/env python3
"""Optional HD asset pack importer for Episode One Racer (writes into game/data/hd/).

Keeps the stock game/data/ installation untouched so HD packs remain optional overrides:
  - HD Pod Models: Digger-github/SWE1R-model-overhaul (release Pods_final: Full or Lite)
  - HD UI Fonts:   tim-tim707/SW_RACER_RE (5 HD bitmap font atlases, 512x1024 per page)

All downloaded/converted files stay outside git (game/data/ and tools/downloads/).
Emits optional --progress-jsonl lines so a GUI installer (patcher/) can drive it directly.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.request
import zlib

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import exe_compat  # noqa: E402
import import_model  # noqa: E402

POD_URLS = {
    "full": "https://github.com/Digger-github/SWE1R-model-overhaul/releases/download/Pods_final/lev01final.7z",
    "lite": "https://github.com/Digger-github/SWE1R-model-overhaul/releases/download/Pods_final/lev01lite.7z",
}
POD_RAW_BASE = "https://raw.githubusercontent.com/Digger-github/SWE1R-model-overhaul/main/lev01/"
FONT_RAW_BASE = "https://raw.githubusercontent.com/tim-tim707/SW_RACER_RE/master/assets/textures/fonts/"
FONT_FILES = ["font0_0.png", "font1_0.png", "font1_1.png", "font1_2.png", "font4_0.png"]
FONT_MAP = {
    0: ["font1_0.png", "font1_1.png", "font1_2.png"],
    1: ["font1_2.png"],
    2: ["font1_2.png"],
    3: ["font0_0.png"],
    4: ["font4_0.png"],
}
DISPLAY_POD_IDS = set(import_model.POD_MODELS) | {299, 301}


class Progress:
    def __init__(self, enabled: bool) -> None:
        self.enabled = enabled

    def emit(self, phase: str, message: str, percent: int, **extra) -> None:
        if self.enabled:
            print(json.dumps({"phase": phase, "message": message, "percent": percent, **extra},
                             ensure_ascii=False), flush=True)
        else:
            print(f"[{phase} {percent:3d}%] {message}", flush=True)


def download(url: str, dest: Path) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.is_file() and dest.stat().st_size > 0:
        return dest
    tmp = dest.with_suffix(dest.suffix + ".part")
    req = urllib.request.Request(url, headers={"User-Agent": "EpisodeOneRacer-hd-importer"})
    with urllib.request.urlopen(req, timeout=120) as resp, tmp.open("wb") as out:
        shutil.copyfileobj(resp, out)
    tmp.replace(dest)
    return dest


def touch_gdignore(directory: Path) -> None:
    directory.mkdir(parents=True, exist_ok=True)
    (directory / ".gdignore").touch()


def read_png_rgba(data: bytes) -> tuple[int, int, bytes]:
    """Decode an 8-bit non-interlaced PNG (types 0, 2, 4, 6) into tightly packed RGBA8888."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("Not a valid PNG signature")
    pos = 8
    idat = bytearray()
    w = h = bd = ct = il = 0
    while pos < len(data):
        length = struct.unpack_from(">I", data, pos)[0]
        tag = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if tag == b"IHDR":
            w, h, bd, ct, _cm, _fm, il = struct.unpack_from(">IIBBBBB", chunk, 0)
        elif tag == b"IDAT":
            idat += chunk
        elif tag == b"IEND":
            break
    if bd != 8 or il != 0 or ct not in (0, 2, 4, 6):
        raise ValueError(f"Unsupported PNG format: bit_depth={bd}, color_type={ct}, interlace={il}")
    raw = zlib.decompress(bytes(idat))
    bpp = {0: 1, 2: 3, 4: 2, 6: 4}[ct]
    stride = w * bpp
    decoded = bytearray(h * stride)
    for y in range(h):
        ft = raw[y * (stride + 1)]
        row = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        prev = decoded[(y - 1) * stride:y * stride] if y > 0 else bytes(stride)
        for i in range(stride):
            a = row[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if ft == 1:
                row[i] = (row[i] + a) & 255
            elif ft == 2:
                row[i] = (row[i] + b) & 255
            elif ft == 3:
                row[i] = (row[i] + ((a + b) >> 1)) & 255
            elif ft == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 255
            elif ft != 0:
                raise ValueError(f"Unsupported PNG filter {ft}")
        decoded[y * stride:(y + 1) * stride] = row
    if ct == 6:
        return w, h, bytes(decoded)
    out = bytearray(w * h * 4)
    for i in range(w * h):
        if ct == 0:
            v = decoded[i]
            out[4 * i:4 * i + 4] = bytes((v, v, v, 255))
        elif ct == 2:
            out[4 * i:4 * i + 4] = decoded[3 * i:3 * i + 3] + b"\xff"
        else:
            v, a = decoded[2 * i], decoded[2 * i + 1]
            out[4 * i:4 * i + 4] = bytes((v, v, v, a))
    return w, h, bytes(out)


def luminance_to_white_alpha(rgba: bytes) -> bytes:
    """Convert SW_RACER_RE font pages (white glyph on opaque black) to white + alpha."""
    out = bytearray(len(rgba))
    for i in range(0, len(rgba), 4):
        alpha = (rgba[i] + rgba[i + 1] + rgba[i + 2] + 1) // 3
        out[i] = 255
        out[i + 1] = 255
        out[i + 2] = 255
        out[i + 3] = alpha
    return bytes(out)


def model_slice(mb: bytes, mid: int) -> bytes:
    _, a, b = struct.unpack_from(">III", mb, 4 + 8 * mid)
    return mb[a:b]


def find_block_dir(root: Path) -> tuple[Path, Path]:
    mb = next((p for p in root.rglob("out_modelblock.bin") if p.is_file()), None)
    tb = next((p for p in root.rglob("out_textureblock.bin") if p.is_file()), None)
    if not mb or not tb:
        raise FileNotFoundError(f"out_modelblock.bin / out_textureblock.bin not found in {root}")
    return mb, tb


def obtain_pod_blocks(variant: str, cache: Path, local_dir: Path | None, progress: Progress) -> tuple[Path, Path, str]:
    if local_dir:
        mb, tb = find_block_dir(local_dir)
        return mb, tb, str(local_dir)
    pack_dir = cache / f"swe1r_model_overhaul_{variant}"
    if (pack_dir / "out_modelblock.bin").is_file() and (pack_dir / "out_textureblock.bin").is_file():
        return pack_dir / "out_modelblock.bin", pack_dir / "out_textureblock.bin", POD_URLS[variant]
    archive = cache / f"lev01_{variant}.7z"
    progress.emit("download_pods", f"Downloading SWE1R-model-overhaul ({variant}) ...", 10)
    download(POD_URLS[variant], archive)
    progress.emit("extract_pods", f"Extracting {archive.name} ...", 25)
    with tempfile.TemporaryDirectory(prefix="eor-hd-extract-") as tmp:
        tmp_path = Path(tmp)
        tar_bin = shutil.which("tar")
        extracted = False
        if tar_bin:
            res = subprocess.run([tar_bin, "-xf", str(archive), "-C", str(tmp_path)],
                                 capture_output=True, text=True)
            if res.returncode == 0:
                try:
                    mb_found, tb_found = find_block_dir(tmp_path)
                    pack_dir.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(mb_found, pack_dir / "out_modelblock.bin")
                    shutil.copy2(tb_found, pack_dir / "out_textureblock.bin")
                    extracted = True
                except FileNotFoundError:
                    extracted = False
        if not extracted:
            if variant != "full":
                raise RuntimeError("Could not extract .7z archive; Windows tar.exe or 7z required.")
            progress.emit("download_pods", "Downloading raw lev01 blocks fallback ...", 30)
            pack_dir.mkdir(parents=True, exist_ok=True)
            download(POD_RAW_BASE + "out_modelblock.bin", pack_dir / "out_modelblock.bin")
            download(POD_RAW_BASE + "out_textureblock.bin", pack_dir / "out_textureblock.bin")
    return pack_dir / "out_modelblock.bin", pack_dir / "out_textureblock.bin", POD_URLS[variant]


def strip_sentinel_meshes(models_dir: Path, ids: list[int]) -> int:
    """Drop degenerate off-world sentinel surfaces (clamped to +/-32767..32768 in N64 s16)
    so AABBs and workshop camera centering match the actual pod hull."""
    removed = 0
    for mid in ids:
        jp = models_dir / f"{mid}.json"
        bp = models_dir / f"{mid}.bin"
        if not jp.is_file() or not bp.is_file():
            continue
        info = json.loads(jp.read_text(encoding="utf-8"))
        buf = bp.read_bytes()
        kept = []
        for m in info.get("meshes", []):
            start, count = int(m["start"]), int(m["count"])
            all_sentinel = count > 0
            for k in range(start, start + count):
                x, y, z = struct.unpack_from("<3f", buf, k * 28)
                if max(abs(x), abs(y), abs(z)) < 32000.0:
                    all_sentinel = False
                    break
            if all_sentinel:
                removed += 1
            else:
                kept.append(m)
        if len(kept) != len(info.get("meshes", [])):
            info["meshes"] = kept
            jp.write_text(json.dumps(info, separators=(",", ":")), encoding="utf-8")
    return removed


def import_hd_pods(game_dir: Path, data_dir: Path, hd_dir: Path, variant: str,
                   cache: Path, local_dir: Path | None, progress: Progress) -> dict:
    resolved = exe_compat.resolve_source(game_dir)
    if not resolved["supported"]:
        raise ValueError(f"Unsupported or incomplete original installation: {game_dir}")
    resolved_dir = Path(resolved["path"])
    stock_mb_path = exe_compat.child_icase(exe_compat.child_icase(exe_compat.child_icase(resolved_dir, "data"), "lev01"), "out_modelblock.bin")
    if not stock_mb_path.is_file():
        raise FileNotFoundError(f"Stock modelblock not found: {stock_mb_path}")
    pod_data_path = data_dir / "pod_data.json"
    if not pod_data_path.is_file():
        raise FileNotFoundError(f"pod_data.json not found: {pod_data_path} (run setup_data.py first)")

    mod_mb_path, mod_tb_path, source_url = obtain_pod_blocks(variant, cache, local_dir, progress)
    stock_mb = stock_mb_path.read_bytes()
    mod_mb = mod_mb_path.read_bytes()
    mod_tb = mod_tb_path.read_bytes()

    pod_entries = json.loads(pod_data_path.read_text(encoding="utf-8"))
    pod_target_ids: list[int] = []
    seen = set()
    for p in pod_entries:
        for field in ("pod", "alt"):
            mid = int(p.get(field, -1))
            if mid >= 0 and mid not in seen:
                seen.add(mid)
                pod_target_ids.append(mid)

    count = min(struct.unpack_from(">I", stock_mb, 0)[0], struct.unpack_from(">I", mod_mb, 0)[0])
    all_changed = [mid for mid in range(count) if model_slice(stock_mb, mid) != model_slice(mod_mb, mid)]
    changed_pods = [mid for mid in pod_target_ids if mid in all_changed]
    skipped_other = [mid for mid in all_changed if mid not in seen]
    changed_display_pods = [mid for mid in changed_pods if mid in DISPLAY_POD_IDS]

    print(f"Changed models in pack: {len(all_changed)} total, {len(changed_pods)} pod/alt imported, "
          f"{len(skipped_other)} non-pod skipped ({skipped_other[:12]}{'...' if len(skipped_other) > 12 else ''})")

    out_models = hd_dir / "models"
    out_textures = hd_dir / "textures"
    for d in (out_models, out_textures):
        if d.exists():
            shutil.rmtree(d)
        touch_gdignore(d)
    (hd_dir / "display_scene.json").unlink(missing_ok=True)

    hd_tex_count = 0
    if changed_pods:
        with tempfile.TemporaryDirectory(prefix="eor-hd-build-") as tmp:
            tmp_path = Path(tmp)
            disp_json = tmp_path / "display_pod_hd.json"
            if changed_display_pods:
                progress.emit("display_pods", f"Computing display poses for {len(changed_display_pods)} HD pods ...", 45)
                cmd = [sys.executable, "-I", str(ROOT / "tools" / "display_pod.py"),
                       str(resolved_dir), str(disp_json), "--modelblock", str(mod_mb_path),
                       *(str(mid) for mid in changed_display_pods)]
                res = subprocess.run(cmd, capture_output=True, text=True)
                if res.stdout:
                    print(res.stdout.rstrip())
                if res.returncode != 0:
                    raise RuntimeError(f"display_pod.py failed ({res.returncode}):\n{res.stderr}")
                scene_src = disp_json.with_name("display_scene.json")
                if scene_src.is_file():
                    shutil.copy2(scene_src, hd_dir / "display_scene.json")
                disp_data = json.loads(disp_json.read_text(encoding="utf-8"))
            else:
                disp_data = {}

            progress.emit("convert_pods", f"Converting {len(changed_pods)} HD pod/alt models ...", 60)
            tmp_tex = tmp_path / "textures"
            import_model.export_models(mod_mb, mod_tb, changed_pods, display=disp_data,
                                       out_models=out_models, out_textures=tmp_tex)
            dropped = strip_sentinel_meshes(out_models, changed_pods)
            if dropped:
                print(f"Filtered {dropped} degenerate off-world sentinel surface(s)")
            stock_tex_dir = data_dir / "textures"
            for tex_file in tmp_tex.glob("*.png"):
                stock_tex = stock_tex_dir / tex_file.name
                if not stock_tex.is_file() or tex_file.read_bytes() != stock_tex.read_bytes():
                    shutil.copy2(tex_file, out_textures / tex_file.name)
                    hd_tex_count += 1

    print(f"HD pod export complete: {len(changed_pods)} models, {hd_tex_count} overridden textures")
    return {
        "variant": variant,
        "source": source_url,
        "models": changed_pods,
        "skipped_non_pod_models": skipped_other,
        "textures_count": hd_tex_count,
    }


def import_hd_fonts(hd_dir: Path, cache: Path, local_dir: Path | None, progress: Progress) -> dict:
    src_dir = local_dir if local_dir else cache / "sw_racer_re_fonts"
    progress.emit("download_fonts", "Downloading SW_RACER_RE HD font atlases ...", 75)
    raw_pages: dict[str, tuple[int, int, bytes]] = {}
    for fname in FONT_FILES:
        path = src_dir / fname if local_dir else download(FONT_RAW_BASE + fname, src_dir / fname)
        if not path.is_file():
            raise FileNotFoundError(f"HD font file missing: {path}")
        w, h, rgba = read_png_rgba(path.read_bytes())
        raw_pages[fname] = (w, h, luminance_to_white_alpha(rgba))

    out_fonts = hd_dir / "fonts"
    if out_fonts.exists():
        shutil.rmtree(out_fonts)
    touch_gdignore(out_fonts)

    progress.emit("convert_fonts", "Packing HD font strips ...", 88)
    font_meta = {}
    for fi, names in FONT_MAP.items():
        w = raw_pages[names[0]][0]
        h_total = sum(raw_pages[n][1] for n in names)
        combined = b"".join(raw_pages[n][2] for n in names)
        out_file = out_fonts / f"font{fi}.png"
        import_model.png(out_file, w, h_total, combined)
        font_meta[f"font{fi}.png"] = {"width": w, "height": h_total, "pages": len(names)}
        print(f"Wrote {out_file.name}: {w}x{h_total}")

    return {
        "source": str(local_dir) if local_dir else "https://github.com/tim-tim707/SW_RACER_RE",
        "fonts": font_meta,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Import optional HD Pods and HD UI fonts into game/data/hd/.")
    ap.add_argument("--game", type=Path, help="Path to original Star Wars Episode I: Racer directory")
    ap.add_argument("--data", type=Path,
                    default=Path(os.environ.get("EOR_DATA") or ROOT / "game" / "data"),
                    help="Target game/data directory")
    ap.add_argument("--cache", type=Path, default=ROOT / "tools" / "downloads",
                    help="Download cache directory")
    ap.add_argument("--pods", choices=("full", "lite", "none"), default="full",
                    help="SWE1R-model-overhaul pod variant to install")
    ap.add_argument("--ui", choices=("fonts", "none"), default="fonts",
                    help="SW_RACER_RE HD UI font pack to install")
    ap.add_argument("--local-pods-dir", type=Path, default=None,
                    help="Local folder containing modded out_modelblock.bin and out_textureblock.bin")
    ap.add_argument("--local-fonts-dir", type=Path, default=None,
                    help="Local folder containing font0_0.png..font4_0.png")
    ap.add_argument("--clear", action="store_true", help="Remove existing game/data/hd/ before installing")
    ap.add_argument("--progress-jsonl", action="store_true", help="Emit JSONL progress events")
    args = ap.parse_args()

    progress = Progress(args.progress_jsonl)
    hd_dir = args.data / "hd"

    if args.clear and hd_dir.exists():
        shutil.rmtree(hd_dir)
        print("Removed existing HD override directory:", hd_dir)

    if args.pods == "none" and args.ui == "none":
        progress.emit("done", "HD packs cleared." if args.clear else "Nothing requested.", 100)
        return 0

    if args.pods != "none" and not args.game:
        ap.error("--game <original install dir> is required when importing HD pods.")

    touch_gdignore(hd_dir)
    manifest_path = hd_dir / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.is_file() else {}
    manifest["updated_at"] = datetime.now(timezone.utc).isoformat()

    if args.pods != "none":
        manifest["pods"] = import_hd_pods(args.game.resolve(), args.data.resolve(), hd_dir,
                                          args.pods, args.cache.resolve(), args.local_pods_dir, progress)
    if args.ui != "none":
        manifest["ui"] = import_hd_fonts(hd_dir, args.cache.resolve(), args.local_fonts_dir, progress)

    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    progress.emit("done", "HD asset packs imported cleanly.", 100)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
