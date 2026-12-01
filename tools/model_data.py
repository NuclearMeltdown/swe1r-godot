"""Typed entries in a model archive's Data section (big-endian source layout)."""
from __future__ import annotations

import struct


def light_streaks(data: bytes) -> list[tuple[float, float, float]]:
    """Read LStr + float xyz records consumed by LoadAllLightStreaks (0x465480).

    Data's count is its length in 32-bit words. Other tagged/unknown words are skipped;
    an LStr entry consumes four words. The PC renderer stores at most forty positions.
    """
    offset = 4
    while offset + 4 <= len(data) and data[offset:offset + 4] != b"\xff\xff\xff\xff":
        offset += 4
    offset += 4
    if offset + 8 > len(data) or data[offset:offset + 4] != b"Data":
        return []
    words, = struct.unpack_from(">I", data, offset + 4)
    cursor = offset + 8
    end = cursor + words * 4
    if end > len(data):
        raise ValueError("Model Data section extends beyond the archive entry")
    result = []
    while cursor < end:
        if data[cursor:cursor + 4] == b"LStr":
            if cursor + 16 > end:
                raise ValueError("Truncated LStr position in model Data section")
            if len(result) < 40:
                result.append(struct.unpack_from(">3f", data, cursor + 4))
            cursor += 16
        else:
            cursor += 4
    return result
