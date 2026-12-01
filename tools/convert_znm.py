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


def convert(source: Path, ffmpeg: Path, clips: list[str], output: Path | None = None) -> None:
    output = output or Path(os.environ.get("EOR_DATA", str(ROOT / "game" / "data"))) / "videos"
    output.mkdir(parents=True, exist_ok=True)
    scratch = ROOT / "_scratch"
    scratch.mkdir(exist_ok=True)
    ffprobe = ffmpeg.with_name("ffprobe" + ffmpeg.suffix)
    for name in clips:
        candidates = {p.name.lower(): p for p in source.iterdir() if p.is_file()}
        archive = candidates.get((name + ".znm").lower())
        if archive is None:
            raise FileNotFoundError(source / (name + ".znm"))
        with tempfile.TemporaryDirectory(prefix="znm-", dir=scratch) as temp:
            decoded = Path(temp) / (name + ".snm")
            with gzip.open(archive, "rb") as compressed, decoded.open("wb") as target:
                shutil.copyfileobj(compressed, target)
            info = json.loads(subprocess.check_output([
                str(ffprobe), "-v", "error", "-show_streams", "-of", "json", str(decoded)
            ], text=True, encoding="utf-8"))
            video = next(s for s in info["streams"] if s["codec_type"] == "video")
            print(f"{name}: {video['codec_name']} {video['width']}x{video['height']}", flush=True)
            video_temp = output / (name + ".partial.ogv")
            subprocess.run([
                str(ffmpeg), "-hide_banner", "-loglevel", "error", "-y", "-i", str(decoded),
                "-map", "0:v:0", "-vf", "scale=1280:-2:flags=lanczos,fps=24",
                "-c:v", "libtheora", "-q:v", "7", "-pix_fmt", "yuv420p", "-an", str(video_temp),
            ], check=True)
            video_temp.replace(output / (name + ".ogv"))
            if any(s["codec_type"] == "audio" for s in info["streams"]):
                audio_temp = output / (name + ".partial.mp3")
                subprocess.run([
                    str(ffmpeg), "-hide_banner", "-loglevel", "error", "-y", "-i", str(decoded),
                    "-map", "0:a:0", "-vn", "-c:a", "libmp3lame", "-q:a", "3", str(audio_temp),
                ], check=True)
                audio_temp.replace(output / (name + ".mp3"))
            print(f"Converted {name}", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--ffmpeg", type=Path, required=True)
    parser.add_argument("--clips", nargs="+", default=["Goldie", "PlanetJ"])
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    convert(args.source.resolve(), args.ffmpeg.resolve(), args.clips, args.output)


if __name__ == "__main__":
    main()
