"""Import local original text resources; no game text is shipped in the repository.

Usage: import_texts.py <exe> [--tab=<racer.tab>] [--locale=de]
The EXE supplies English fallback strings. racer.tab overrides its keys, following
ParseRacerTab0x421120 (optional RCNE/XOR0xdd, escapes, CP1252). SCREENTEXT_n and
MONDOTEXT_H_n retain the port's Tn/Mn aliases; all other original keys are retained.
"""
import argparse
import json
import os
from pathlib import Path
import re
import struct

import pefile

DATA = Path(os.environ.get("EOR_DATA") or Path(__file__).resolve().parent.parent / "game" / "data")
KEY_VALUE = re.compile(rb"/([A-Z][A-Z0-9_]{1,63})/([^\x00]*)\x00")


def key_alias(key: str) -> str:
    key = key.upper()
    match = re.fullmatch(r"(SCREEN|MONDO)TEXT_(?:H_)?(\d+)", key)
    return ("T" if match[1] == "SCREEN" else "M") + str(int(match[2])) if match else key


def unescape(data: bytes) -> bytes:
    """swrText_UnescapeString0x4214c0; unknown escapes discard only the backslash."""
    out = bytearray()
    escapes = {ord('"'):34,ord("'"):39,ord("?"):63,92:92,ord("a"):7,ord("b"):8,
               ord("f"):12,ord("n"):10,ord("r"):13,ord("t"):9,ord("v"):11}
    pos = 0
    while pos < len(data):
        c = data[pos]
        if c != 92 or pos + 1 >= len(data):
            out.append(c)
            pos += 1
            continue
        c = data[pos + 1]
        if 48 <= c <= 57 and pos + 3 < len(data):
            value = 0
            for digit in data[pos + 1:pos + 4]:
                value = ((value << 3) | (digit - 48)) & 255
            out.append(value)
            pos += 4
        elif c in (ord("x"), ord("X")) and pos + 3 < len(data):
            try:
                out.append(int(data[pos + 2:pos + 4], 16))
                pos += 4
            except ValueError:
                if 48 <= data[pos + 2] <= 57:
                    out.append(data[pos + 2] - 48)
                    pos += 3
                else:
                    pos += 1
        elif c in escapes:
            out.append(escapes[c])
            pos += 2
        else:
            pos += 1
    return bytes(out)


def read_tab(data: bytes) -> dict[str, str]:
    if data.startswith(b"RCNE"):
        data = bytes(b ^ 0xdd for b in data[4:])
    out = {}
    for raw in re.split(rb"[\r\n]+", data):
        line = unescape(raw)
        if b"\t" not in line:
            continue
        key, value = line.split(b"\t", 1)
        key = key.decode("cp1252").upper()
        if key and value:
            text = value.decode("cp1252")
            out[key] = text
            out[key_alias(key)] = text
    return out


def extract(image: bytes, image_base: int) -> tuple[dict[str, str], dict[str, str]]:
    texts = {}
    for match in KEY_VALUE.finditer(image):
        key = match[1].decode("ascii")
        value = match[2].decode("cp1252")
        texts.setdefault(key, value)
        texts.setdefault(key_alias(key), value)
    taunts = {}
    for i in range(23):
        pointer = struct.unpack_from("<I", image, 0x4c0238 - image_base + 4 * i)[0] - image_base
        raw = image[pointer:image.index(b"\0", pointer)]
        match = re.match(rb"/([^/]+)/", raw)
        if match:
            taunts["TAUNT%d" % i] = match[1].decode("ascii").upper()
            texts["TAUNT%d" % i] = texts[taunts["TAUNT%d" % i]]
    return texts, taunts


def detect_tab_locale(texts: dict[str, str]) -> str | None:
    sample = " ".join(texts.get(k, "") for k in ("M374", "M375", "M388", "T366", "T403", "T525")).lower()
    if not sample.strip():
        return None
    markers = {
        "de": ("einzelspieler", "turnier", "beenden", "bist du sicher", "sind sie sicher", "traktion", "fahrzeug"),
        "fr": ("un joueur", "tournoi", "quitter", "etes-vous", "êtes-vous", "selectionner", "sélectionner", "traction"),
        "es": ("un jugador", "torneo", "salir", "seguro", "traccion", "tracción", "vehiculo", "vehículo"),
        "it": ("giocatore singolo", "torneo", "esci", "sei sicuro", "sicuro", "trazione", "veicolo"),
    }
    best_lang, best_hits = None, 0
    for lang, words in markers.items():
        hits = sum(1 for w in words if w in sample)
        if hits > best_hits:
            best_lang, best_hits = lang, hits
    return best_lang if best_hits >= 1 else None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--tab", type=Path)
    parser.add_argument("--locale", choices=["en", "de", "fr", "es", "it"])
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    pe = pefile.PE(str(args.exe))
    texts, taunts = extract(pe.get_memory_mapped_image(), pe.OPTIONAL_HEADER.ImageBase)
    if args.tab:
        translated = read_tab(args.tab.read_bytes())
        texts.update(translated)
        for alias, source_key in taunts.items():
            if source_key in translated:
                texts[alias] = translated[source_key]
    dst = args.out or (DATA / "texts.json" if not args.locale else DATA / "locales" / args.locale / "texts.json")
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(json.dumps(texts, ensure_ascii=False, indent=0, sort_keys=True), encoding="utf-8")
    print(len(texts), "text keys ->", dst)


if __name__ == "__main__":
    main()
