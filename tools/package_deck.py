#!/usr/bin/env python3
"""Build a Steam Deck / Linux installer tarball containing code and WebRTC, never game assets."""
from __future__ import annotations

import argparse
from pathlib import Path
import sys

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import package_release  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=package_release.ROOT / "dist/swe1r-godot-Deck.tar.gz")
    args = parser.parse_args()
    res = package_release.build_linux_tarball(args.output.resolve())
    mib = res["bytes"] / (1024.0 * 1024.0)
    print(f"{res['output']}: {res['files']} files, {mib:.2f} MiB, no original game assets")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
