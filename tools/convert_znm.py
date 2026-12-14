#!/usr/bin/env python3
"""Convert the original gzip-wrapped SMUSH movies (.znm) to local Godot video/audio assets."""
from __future__ import annotations

import argparse
import gzip
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def _pick_source_media(candidates: dict[str, Path], name: str, prefer_avi: bool = False) -> Path | None:
    znm = candidates.get((name + ".znm").lower())
    avi = candidates.get((name + ".avi").lower())
    if avi is not None and (avi.name.lower().endswith("-null.avi") or avi.stat().st_size < 100_000):
        avi = None
    order = (avi, znm) if prefer_avi else (znm, avi)
    for cand in order:
        if cand is not None:
            return cand
    return None


def _probe_duration_s(info: dict, video: dict) -> float:
    for candidate in (info.get("format", {}).get("duration"), video.get("duration")):
        if candidate is not None:
            try:
                val = float(candidate)
                if val > 0.0:
                    return val
            except (TypeError, ValueError):
                pass
    try:
        frames = float(video.get("nb_frames") or 0)
        rate = str(video.get("r_frame_rate") or video.get("avg_frame_rate") or "")
        if frames > 0 and "/" in rate:
            num, den = rate.split("/", 1)
            fps = float(num) / float(den)
            if fps > 0.0:
                return frames / fps
    except (TypeError, ValueError, ZeroDivisionError):
        pass
    return 0.0


def _parse_progress_us(line: str) -> int | None:
    s = line.strip()
    if s.startswith("out_time_us="):
        val = s[12:].strip()
        if val.isdigit():
            return int(val)
        return None
    if s.startswith("out_time="):
        val = s[9:].strip()
        parts = val.split(":")
        if len(parts) == 3:
            try:
                hh = int(parts[0])
                mm = int(parts[1])
                ss = float(parts[2])
                if hh >= 0 and mm >= 0 and ss >= 0.0:
                    return int(round(((hh * 3600) + (mm * 60) + ss) * 1_000_000.0))
            except ValueError:
                return None
    return None


def _run_ffmpeg_progress(cmd: list[str], duration_s: float, pct_start: int, pct_end: int,
                         flags: int, on_pct) -> None:
    full_cmd = [cmd[0], "-progress", "pipe:1", "-nostats", *cmd[1:]]
    proc = subprocess.Popen(
        full_cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL,
        creationflags=flags,
    )
    assert proc.stdout is not None
    last_pct = pct_start
    other_lines: list[str] = []
    for raw in proc.stdout:
        line = raw.strip()
        if not line:
            continue
        if line == "progress=end":
            if last_pct < pct_end:
                last_pct = pct_end
                on_pct(pct_end)
            continue
        if duration_s > 0.0 and (line.startswith("out_time_us=") or line.startswith("out_time=")):
            us = _parse_progress_us(line)
            if us is not None:
                frac = min(max(us / (duration_s * 1_000_000.0), 0.0), 1.0)
                pct = pct_start + int(round(frac * (pct_end - pct_start)))
                if pct >= last_pct + 2 or (pct > last_pct and pct >= pct_end):
                    last_pct = pct
                    on_pct(pct)
            continue
        key = line.split("=", 1)[0] if "=" in line else ""
        if key not in {"frame", "fps", "bitrate", "total_size", "dup_frames", "drop_frames", "speed", "progress"} and not key.startswith("stream_"):
            other_lines.append(line)
    rc = proc.wait()
    if rc != 0:
        tail = " | ".join(other_lines[-5:]) if other_lines else "unknown ffmpeg error"
        raise RuntimeError(f"FFmpeg exited with code {rc}: {tail}")


def convert(source: Path, ffmpeg: Path, clips: list[str], output: Path | None = None,
            skip_missing: bool = False, prefer_avi: bool = False,
            progress_cb=None, progress_jsonl: bool = False) -> int:
    output = output or Path(os.environ.get("EOR_DATA", str(ROOT / "game" / "data"))) / "videos"
    output.mkdir(parents=True, exist_ok=True)
    ffprobe = ffmpeg.with_name("ffprobe" + ffmpeg.suffix)
    candidates = {p.name.lower(): p for p in source.iterdir() if p.is_file()}
    flags = subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0

    resolved: list[tuple[str, Path]] = []
    for name in clips:
        media = _pick_source_media(candidates, name, prefer_avi=prefer_avi)
        if media is None:
            if skip_missing:
                if not progress_jsonl:
                    print(f"Skipping missing clip: {name}", flush=True)
                continue
            raise FileNotFoundError(source / (name + ".znm"))
        resolved.append((name, media))

    total = len(resolved)
    if total == 0:
        return 0

    def emit(clip_idx: int, name: str, clip_pct: int) -> None:
        clip_pct = max(0, min(100, int(clip_pct)))
        overall_pct = int(round((((clip_idx - 1) + (clip_pct / 100.0)) / total) * 100.0))
        ev = {
            "phase": "movies",
            "message": f"Converting cutscenes ({clip_idx}/{total}): {name} ({clip_pct}%)",
            "percent": overall_pct,
            "clip_index": clip_idx,
            "clip_total": total,
            "clip_name": name,
            "clip_percent": clip_pct,
        }
        if progress_cb is not None:
            progress_cb(ev)
        if progress_jsonl:
            print(json.dumps(ev, ensure_ascii=False), flush=True)

    for idx, (name, media) in enumerate(resolved, start=1):
        emit(idx, name, 0)
        with tempfile.TemporaryDirectory(prefix="swe1r-znm-") as temp:
            if media.suffix.lower() == ".znm":
                src_media = Path(temp) / (name + ".snm")
                with gzip.open(media, "rb") as compressed, src_media.open("wb") as target:
                    shutil.copyfileobj(compressed, target)
            else:
                src_media = media
            info = json.loads(subprocess.check_output([
                str(ffprobe), "-v", "error", "-show_streams", "-show_format", "-of", "json", str(src_media)
            ], text=True, encoding="utf-8", creationflags=flags))
            video = next(s for s in info["streams"] if s["codec_type"] == "video")
            has_audio = any(s["codec_type"] == "audio" for s in info["streams"])
            duration_s = _probe_duration_s(info, video)
            if not progress_jsonl:
                print(f"{name} ({idx}/{total}): {video['codec_name']} {video['width']}x{video['height']}", flush=True)
            video_temp = output / (name + ".partial.ogv")
            vid_end = 90 if has_audio else 100
            _run_ffmpeg_progress([
                str(ffmpeg), "-hide_banner", "-loglevel", "error", "-y", "-i", str(src_media),
                "-map", "0:v:0", "-vf", "scale=1280:-2:flags=lanczos,fps=24",
                "-c:v", "libtheora", "-q:v", "7", "-pix_fmt", "yuv420p", "-an", str(video_temp),
            ], duration_s, 0, vid_end, flags, lambda pct, _i=idx, _n=name: emit(_i, _n, pct))
            video_temp.replace(output / (name + ".ogv"))
            if has_audio:
                audio_temp = output / (name + ".partial.mp3")
                _run_ffmpeg_progress([
                    str(ffmpeg), "-hide_banner", "-loglevel", "error", "-y", "-i", str(src_media),
                    "-map", "0:a:0", "-vn", "-c:a", "libmp3lame", "-q:a", "3", str(audio_temp),
                ], duration_s, 90, 100, flags, lambda pct, _i=idx, _n=name: emit(_i, _n, pct))
                audio_temp.replace(output / (name + ".mp3"))
            emit(idx, name, 100)
            if not progress_jsonl:
                print(f"Converted {name}", flush=True)
    return total


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--ffmpeg", type=Path, required=True)
    parser.add_argument("--clips", nargs="+", default=["Goldie", "PlanetJ"])
    parser.add_argument("--output", type=Path)
    parser.add_argument("--skip-missing", action="store_true")
    parser.add_argument("--prefer-avi", action="store_true")
    parser.add_argument("--progress-jsonl", action="store_true")
    args = parser.parse_args()
    convert(args.source.resolve(), args.ffmpeg.resolve(), args.clips, args.output,
            skip_missing=args.skip_missing, prefer_avi=args.prefer_avi,
            progress_jsonl=args.progress_jsonl)


if __name__ == "__main__":
    main()
