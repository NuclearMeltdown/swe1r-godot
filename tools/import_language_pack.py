#!/usr/bin/env python3
"""Manual localization pack importer (racer.tab/texts, voice .wav, and cutscenes) per locale."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import convert_znm  # noqa: E402
import import_texts  # noqa: E402

LANGS = ("en", "de", "fr", "es", "it")
MOVIES = (
    "Goldie", "TextCrawl", "IntroScene", "PlanetA", "PlanetB", "PlanetC",
    "PlanetD", "PlanetE", "PlanetF", "PlanetG", "PlanetJ", "PlanetTAT",
)
MOVIE_STEMS = {m.lower(): m for m in MOVIES}


class _Emit:
    def __init__(self, jsonl: bool, callback=None):
        self.jsonl = jsonl
        self.callback = callback

    def emit(self, phase: str, message: str, percent: int, **extra):
        if self.callback is not None:
            self.callback(phase, message, percent, **extra)
        elif self.jsonl:
            ev = {"phase": phase, "message": message, "percent": percent, **extra}
            print(json.dumps(ev, ensure_ascii=False), flush=True)


def _safe_extract_zip(archive: Path, dest: Path) -> None:
    dest_resolved = dest.resolve()
    with zipfile.ZipFile(archive, "r") as zf:
        for member in zf.infolist():
            target = (dest_resolved / member.filename).resolve()
            if not target.is_relative_to(dest_resolved):
                raise ValueError(f"Unsafe archive entry path: {member.filename}")
        zf.extractall(dest_resolved)


def _ensure_sound_names(data_dir: Path) -> dict[str, int]:
    names_path = data_dir / "sounds" / "names.json"
    if names_path.is_file():
        return json.loads(names_path.read_text(encoding="utf-8"))
    marker_path = data_dir.parent.parent / "port-install.json"
    if marker_path.is_file():
        try:
            src_str = json.loads(marker_path.read_text(encoding="utf-8")).get("source", "")
            if src_str and Path(src_str).is_dir():
                env = dict(os.environ, EOR_DATA=str(data_dir))
                flags = subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0
                proc = subprocess.run(
                    [sys.executable, "-I", str(TOOLS / "import_sounds.py"), src_str, "--names-only"],
                    env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, creationflags=flags,
                )
                if proc.returncode == 0 and names_path.is_file():
                    return json.loads(names_path.read_text(encoding="utf-8"))
        except Exception:
            pass
    raise ValueError("Sound lookup table (game/data/sounds/names.json) missing. Re-run PATCH & SETUP first.")


def _import_texts_from_pack(src_tree: Path, data_dir: Path, locale_dir: Path, exe_path: Path | None) -> bool:
    tab_files = sorted(p for p in src_tree.rglob("*") if p.is_file() and p.name.lower() == "racer.tab")
    if tab_files:
        base_texts: dict[str, str] = {}
        stock_texts = data_dir / "texts.json"
        if stock_texts.is_file():
            base_texts.update(json.loads(stock_texts.read_text(encoding="utf-8")))
        taunts: dict[str, str] = {}
        if exe_path and exe_path.is_file():
            import pefile
            pe = pefile.PE(str(exe_path), fast_load=True)
            exe_texts, taunts = import_texts.extract(pe.get_memory_mapped_image(), pe.OPTIONAL_HEADER.ImageBase)
            for k, v in exe_texts.items():
                base_texts.setdefault(k, v)
        translated = import_texts.read_tab(tab_files[0].read_bytes())
        base_texts.update(translated)
        for alias, source_key in taunts.items():
            if source_key in translated:
                base_texts[alias] = translated[source_key]
        out_texts = locale_dir / "texts.json"
        out_texts.parent.mkdir(parents=True, exist_ok=True)
        out_texts.write_text(json.dumps(base_texts, ensure_ascii=False, indent=0, sort_keys=True), encoding="utf-8")
        return True

    json_files = sorted(p for p in src_tree.rglob("*") if p.is_file() and p.name.lower() == "texts.json")
    for jf in json_files:
        try:
            obj = json.loads(jf.read_text(encoding="utf-8"))
        except Exception:
            continue
        if isinstance(obj, dict) and ("M374" in obj or "T69" in obj or "M0" in obj):
            out_texts = locale_dir / "texts.json"
            out_texts.parent.mkdir(parents=True, exist_ok=True)
            out_texts.write_text(json.dumps(obj, ensure_ascii=False, indent=0, sort_keys=True), encoding="utf-8")
            return True
    return False


def _find_exe_hint(data_dir: Path, provided: Path | None) -> Path | None:
    if provided and provided.is_file():
        return provided
    marker_path = data_dir.parent.parent / "port-install.json"
    if marker_path.is_file():
        try:
            src_str = json.loads(marker_path.read_text(encoding="utf-8")).get("source", "")
            if src_str:
                import exe_compat
                info = exe_compat.resolve_source(Path(src_str))
                if info.get("exe") and Path(info["exe"]).is_file():
                    return Path(info["exe"])
        except Exception:
            pass
    return None


def _import_wavs_from_pack(src_tree: Path, data_dir: Path, locale_dir: Path) -> int:
    wav_files = sorted(p for p in src_tree.rglob("*") if p.is_file() and p.suffix.lower() == ".wav")
    if not wav_files:
        return 0
    # Sort so 22K overrides 11K if both exist inside pack
    wav_files.sort(key=lambda p: (1 if "22k" in str(p).lower() else 0, str(p).lower()))
    names_map = _ensure_sound_names(data_dir)
    by_name: dict[str, Path] = {}
    for wp in wav_files:
        key = wp.name.lower()
        if key in names_map:
            by_name[key] = wp
    if not by_name:
        return 0
    sounds_out = locale_dir / "sounds"
    sounds_out.mkdir(parents=True, exist_ok=True)
    (sounds_out / ".gdignore").touch()
    for name, src_wav in by_name.items():
        shutil.copy2(src_wav, sounds_out / f"{names_map[name]}.wav")
    return len(by_name)


def _import_videos_from_pack(src_tree: Path, locale_dir: Path, ffmpeg: Path | None, progress: _Emit) -> int:
    all_files = sorted(p for p in src_tree.rglob("*") if p.is_file())
    pre_ogv = {MOVIE_STEMS[p.stem.lower()]: p for p in all_files
               if p.suffix.lower() == ".ogv" and p.stem.lower() in MOVIE_STEMS}
    pre_mp3 = {MOVIE_STEMS[p.stem.lower()]: p for p in all_files
               if p.suffix.lower() == ".mp3" and p.stem.lower() in MOVIE_STEMS}

    videos_out = locale_dir / "videos"
    count = 0
    if pre_ogv:
        videos_out.mkdir(parents=True, exist_ok=True)
        for clip, src_v in pre_ogv.items():
            shutil.copy2(src_v, videos_out / f"{clip}.ogv")
            count += 1
            if clip in pre_mp3:
                shutil.copy2(pre_mp3[clip], videos_out / f"{clip}.mp3")

    raw_by_dir: dict[Path, list[str]] = {}
    for p in all_files:
        ext = p.suffix.lower()
        if ext not in (".znm", ".avi"):
            continue
        stem = p.stem.lower()
        if stem not in MOVIE_STEMS:
            continue
        if ext == ".avi" and (p.name.lower().endswith("-null.avi") or p.stat().st_size < 100_000):
            continue
        canon = MOVIE_STEMS[stem]
        if canon in pre_ogv:
            continue
        raw_by_dir.setdefault(p.parent, [])
        if canon not in raw_by_dir[p.parent]:
            raw_by_dir[p.parent].append(canon)

    if raw_by_dir:
        import install_port
        ff = install_port.get_ffmpeg(ffmpeg, progress, optional=False)
        assert ff is not None
        videos_out.mkdir(parents=True, exist_ok=True)
        for src_dir, clips in raw_by_dir.items():
            progress.emit("lang", f"Converting localized cutscenes ({len(clips)} clip(s)) ...", 55)
            def _on_clip(ev: dict) -> None:
                scaled = 55 + int(round((int(ev.get("percent", 0)) / 100.0) * 40.0))
                progress.emit(
                    "lang",
                    str(ev.get("message", "Converting localized cutscenes ...")),
                    scaled,
                    clip_index=int(ev.get("clip_index", 0)),
                    clip_total=int(ev.get("clip_total", 0)),
                    clip_name=str(ev.get("clip_name", "")),
                    clip_percent=int(ev.get("clip_percent", 0)),
                )
            convert_znm.convert(src_dir, ff, clips, output=videos_out, skip_missing=True, prefer_avi=True, progress_cb=_on_clip)
            count += sum(1 for c in clips if (videos_out / f"{c}.ogv").is_file())
    return count


def _write_manifest(locale_dir: Path, lang: str) -> dict:
    texts_ok = (locale_dir / "texts.json").is_file()
    sounds_cnt = len(list((locale_dir / "sounds").glob("*.wav"))) if (locale_dir / "sounds").is_dir() else 0
    videos_cnt = len(list((locale_dir / "videos").glob("*.ogv"))) if (locale_dir / "videos").is_dir() else 0
    manifest = {
        "lang": lang,
        "texts": texts_ok,
        "sounds": sounds_cnt,
        "videos": videos_cnt,
        "updated_at": datetime.now(timezone.utc).isoformat(),
    }
    (locale_dir / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    return manifest


def import_pack(lang: str, source: Path, data_dir: Path, ffmpeg: Path | None = None,
                exe_hint: Path | None = None, progress: _Emit | None = None) -> dict:
    if lang not in LANGS:
        raise ValueError(f"Unsupported language code: {lang!r}")
    progress = progress or _Emit(False)
    source = source.expanduser().resolve()
    data_dir = data_dir.expanduser().resolve()
    if not source.exists():
        raise FileNotFoundError(source)
    if not data_dir.is_dir():
        raise ValueError(f"Game data folder not found: {data_dir}. Run PATCH & SETUP first.")

    locale_dir = data_dir / "locales" / lang
    progress.emit("lang", f"Scanning localization pack for {lang.upper()} ...", 15)

    if source.is_file():
        if source.suffix.lower() != ".zip":
            raise ValueError(f"Expected folder or .zip archive, got: {source.name}")
        with tempfile.TemporaryDirectory(prefix="swe1r-langzip-") as tmp:
            tmp_path = Path(tmp)
            progress.emit("lang", f"Extracting {source.name} ...", 25)
            _safe_extract_zip(source, tmp_path)
            return _process_tree(tmp_path, lang, data_dir, locale_dir, ffmpeg, exe_hint, progress)
    return _process_tree(source, lang, data_dir, locale_dir, ffmpeg, exe_hint, progress)


def _process_tree(src_tree: Path, lang: str, data_dir: Path, locale_dir: Path,
                  ffmpeg: Path | None, exe_hint: Path | None, progress: _Emit) -> dict:
    exe_path = _find_exe_hint(data_dir, exe_hint)
    locale_dir.mkdir(parents=True, exist_ok=True)
    progress.emit("lang", f"Importing {lang.upper()} texts & voice lines ...", 40)
    wrote_texts = _import_texts_from_pack(src_tree, data_dir, locale_dir, exe_path)
    sounds_imported = _import_wavs_from_pack(src_tree, data_dir, locale_dir)
    videos_imported = _import_videos_from_pack(src_tree, locale_dir, ffmpeg, progress)

    if not wrote_texts and sounds_imported == 0 and videos_imported == 0:
        if not any(locale_dir.iterdir()):
            locale_dir.rmdir()
        raise ValueError("No usable localization files found (expected racer.tab/texts.json, matching .wav voices, or cutscenes).")

    manifest = _write_manifest(locale_dir, lang)
    parts = []
    if wrote_texts:
        parts.append("texts")
    if sounds_imported:
        parts.append(f"{sounds_imported} voice/sound file(s)")
    if videos_imported:
        parts.append(f"{videos_imported} cutscene(s)")
    msg = f"Imported {lang.upper()} pack: " + ", ".join(parts) + "."
    progress.emit("done", msg, 100, manifest=manifest)
    return manifest


def remove_pack(lang: str, data_dir: Path, progress: _Emit | None = None) -> dict:
    if lang not in LANGS:
        raise ValueError(f"Unsupported language code: {lang!r}")
    progress = progress or _Emit(False)
    locale_dir = data_dir.expanduser().resolve() / "locales" / lang
    removed = False
    if locale_dir.exists():
        shutil.rmtree(locale_dir)
        removed = True
    progress.emit("done", f"Removed imported {lang.upper()} pack." if removed else f"No imported {lang.upper()} pack found.", 100, removed=removed)
    return {"lang": lang, "removed": removed}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lang", required=True, choices=LANGS)
    parser.add_argument("--source", type=Path)
    parser.add_argument("--data", type=Path, default=ROOT / "game" / "data")
    parser.add_argument("--ffmpeg", type=Path)
    parser.add_argument("--exe", type=Path)
    parser.add_argument("--remove", action="store_true")
    parser.add_argument("--progress-jsonl", action="store_true")
    args = parser.parse_args()

    emit = _Emit(args.progress_jsonl)
    try:
        if args.remove:
            res = remove_pack(args.lang, args.data, emit)
        else:
            if not args.source:
                parser.error("--source is required unless --remove is passed")
            res = import_pack(args.lang, args.source, args.data, ffmpeg=args.ffmpeg, exe_hint=args.exe, progress=emit)
        if not args.progress_jsonl:
            print(json.dumps(res, ensure_ascii=False))
        return 0
    except Exception as exc:
        emit.emit("error", str(exc), 0)
        if not args.progress_jsonl:
            print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
