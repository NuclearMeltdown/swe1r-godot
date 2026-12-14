"""Copies the game's sound bank to game/data/sounds: one wav per bank slot, named by slot index.

The game plays sounds by bank slot (playASoundImpl 0x426a00 takes the slot as its id). The bank is
built by swrSound_LoadSoundMap 0x421f30 from data/Sounds.map: a "<key>=<count>" header, then one
wav per line in slot order (a second column is ignored), until the stop word; a "<key>=<n>" line
of the second keyword only lowers the declared count. swrSound_RegisterSound 0x4227e0 refuses the
placeholder name and a missing file; the loader then registers its default wav in that slot.
Slots naming the same wav share one copy: sounds/bank.json maps slot -> file number.
The 22 kHz set is taken (the original's hi-res option), 11 kHz where a wav only exists there.

Usage: venv/Scripts/python -I import_sounds.py "<game folder>"
"""
import argparse, json, os, pathlib, re, shutil, sys

import pefile

TOOLS = pathlib.Path(__file__).resolve().parent
DATA = pathlib.Path(os.environ.get("EOR_DATA") or TOOLS.parent / "game" / "data")
HEAD, STOP, SKIP_KEY, PLACEHOLDER, DEFAULT = 0x4b742c, 0x4b3e7c, 0x4b7420, 0x4b7580, 0x4b286c


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game", type=pathlib.Path)
    parser.add_argument("--names-only", action="store_true", help="Only write sounds/names.json without copying .wav files")
    args = parser.parse_args()
    if str(TOOLS) not in sys.path:
        sys.path.insert(0, str(TOOLS))
    import exe_compat
    resolved = exe_compat.resolve_source(args.game)
    if not resolved["supported"]:
        raise SystemExit(f"Unsupported game directory: {args.game} ({resolved})")
    game = pathlib.Path(resolved["path"])
    pe = pefile.PE(resolved["exe"], fast_load=True)
    img = pe.get_memory_mapped_image()
    base = pe.OPTIONAL_HEADER.ImageBase

    def cstr(va):
        off = va - base
        return img[off:img.index(b"\0", off)].decode("latin1")

    wavs = {}
    wavs_dir = exe_compat.child_icase(exe_compat.child_icase(game, "data"), "wavs")
    for rate in ("11K", "Music", "22K"):   # 22K last: it wins; music loops live in their own folder
        for p in exe_compat.child_icase(wavs_dir, rate).rglob("*"):
            if p.is_file() and p.suffix.lower() == ".wav":
                wavs[p.name.lower()] = p
    names = []
    started = False
    sounds_map = exe_compat.child_icase(exe_compat.child_icase(game, "data"), "Sounds.map")
    for line in sounds_map.read_text("latin1").splitlines():
        t = [x for x in re.split(r"[\s=]+", line) if x]
        if not t or t[0].startswith("#"):
            continue
        if not started:
            started = t[0].lower() == cstr(HEAD).lower()
            continue
        if t[0] == cstr(STOP):
            break
        if t[0].lower() == cstr(SKIP_KEY).lower():
            continue
        n = pathlib.PureWindowsPath(t[0]).name.lower()
        names.append(n if n != cstr(PLACEHOLDER).lower() and n in wavs else
                     pathlib.PureWindowsPath(cstr(DEFAULT)).name.lower())

    out = DATA / "sounds"
    out.mkdir(parents=True, exist_ok=True)
    if not args.names_only:
        for old in out.glob("*.wav"):
            old.unlink()
    files, bank = {}, []
    for n in names:
        if n not in files and n in wavs:
            files[n] = len(files)
            if not args.names_only:
                shutil.copy2(wavs[n], out / ("%d.wav" % files[n]))
        bank.append(files.get(n, -1))
    (out / "names.json").write_text(json.dumps(files, separators=(",", ":")), encoding="utf-8")
    if args.names_only:
        print("names", len(files), "->", out / "names.json")
        return
    (out / "bank.json").write_text(json.dumps(bank, separators=(",", ":")))
    voices = resolve_ids(img, base, cstr, names)
    (out / "voices.json").write_text(json.dumps(voices, separators=(",", ":")))
    print("slots", len(bank), "files", len(files), "missing", bank.count(-1), "voice ids", len(voices))


def resolve_ids(img, base, cstr, names):
    """swrSound_ResolveSfxId 0x427110 for every (category, speaker, line) it accepts: a line
    1..max with a remap entry >= 0 names a wav (category prefix, for categories 0/1 behind the
    speaker's prefix, then the line as %.3i; a second format if the first isn't registered),
    looked up in the sound hash table; we take the first bank slot with that name.
    Keys: "c:s:v" for categories 0/1, "c:v" for the rest (they ignore the speaker)."""
    def u32(va):
        return int.from_bytes(img[va - base:va - base + 4], "little")

    def s16(va):
        return int.from_bytes(img[va - base:va - base + 2], "little", signed=True)

    slot = {}
    for i, n in enumerate(names):
        slot.setdefault(n, i)
    remap = (0x4b7fb0, 0x4b8018, 0x4b8068, 0x4b80e0, 0x4b80f0, 0x4b81c0, 0x4b8318, 0x4b83f0)
    limit = (0x33, 0x26, 0x39, 5, 0x68, 0xa9, 0x69, 0xa8)
    out = {}
    for c in range(8):
        pre = cstr(u32(0x4b86c8 + 4 * c))
        per_speaker = c in (0, 1)
        for s in range(0x17 if per_speaker else 1):
            sp = cstr(u32(0x4b86e8 + 4 * s))
            for v in range(1, limit[c]):
                if s16(remap[c] + 2 * v) < 0:
                    continue
                fmts = (0x4b9190, 0x4b9180) if per_speaker else (0x4b91ac, 0x4b91a0)
                for f in fmts:
                    n = (cstr(f) % ((sp, pre, v) if per_speaker else (pre, v))).lower()
                    if n in slot:
                        out["%d:%d:%d" % (c, s, v) if per_speaker else "%d:%d" % (c, v)] = slot[n]
                        break
    return out


if __name__ == "__main__":
    main()
