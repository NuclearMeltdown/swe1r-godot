"""Add original LStr world points to existing local track exports without rebuilding meshes."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import struct

from model_data import light_streaks


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game", type=Path, help="original installation containing data/lev01")
    parser.add_argument("--tracks", type=Path,
                        default=Path(__file__).resolve().parents[1] / "game/data/tracks")
    args = parser.parse_args()
    block = (args.game / "data/lev01/out_modelblock.bin").read_bytes()
    for path in sorted(args.tracks.glob("[0-9][0-9]/track.json")):
        info = json.loads(path.read_text(encoding="utf-8"))
        _, start, end = struct.unpack_from(">III", block, 4 + 8 * info["model"])
        positions = light_streaks(block[start:end])
        info["light_streaks"] = [[x / 3.6, z / 3.6, -y / 3.6] for x, y, z in positions]
        temporary = path.with_suffix(".json.tmp")
        temporary.write_text(json.dumps(info), encoding="utf-8")
        temporary.replace(path)
        print(f"{path.parent.name}: {len(positions)} original light positions")


if __name__ == "__main__":
    main()
