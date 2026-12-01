"""Merge the port's German taunt lines into game/data/locales/de/texts.json.

The canonical GOG build contains no German text resource; the MrGameFixer German pack is
optional. These 23 lines are a port translation and are kept as a tracked source file so a
fresh setup_data run reproduces them. Existing German keys are preserved.

Usage: venv/Scripts/python -I import_de_taunts.py
"""
import json
import os
import pathlib

TOOLS = pathlib.Path(__file__).resolve().parent
DATA = pathlib.Path(os.environ.get("EOR_DATA") or TOOLS.parent / "game" / "data")
TARGET = DATA / "locales" / "de" / "texts.json"
SOURCE = TOOLS / "de_taunts.json"


def main() -> None:
    taunts = json.loads(SOURCE.read_text(encoding="utf-8"))
    target = {}
    if TARGET.is_file():
        target = json.loads(TARGET.read_text(encoding="utf-8"))
    target.update(taunts)
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(json.dumps(target, ensure_ascii=False, indent=0) + "\n", encoding="utf-8")
    print("de taunts:", len(taunts), "keys,", len(target), "total")


if __name__ == "__main__":
    main()
