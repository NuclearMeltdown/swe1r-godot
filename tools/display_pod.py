"""Computes vehicle-selection and workshop display poses for pod models directly from
PodVisualData (0x4c7088) and PodData (0x4c2700) in the original SWEP1RCR.EXE .data section.

Usage: venv/Scripts/python -I display_pod.py <game dir> <out.json> [--modelblock path] [pod model ids...]
Compatible with Steam, GOG, and CD PC builds without executing or unpacking .text code.
Writes per model:
  {mid: {"xf": {off: [12 floats]}, "flags1": {off: n}, "sel": {off: n}, "verts": {off: [...]}}}
and alongside it display_scene.json with full-size workshop poses (scale 70 equivalent).
"""
from __future__ import annotations

import argparse
import json
import math
import pathlib
import struct
import sys
import pefile

TOOLS = pathlib.Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import exe_compat  # noqa: E402

POD_MODELS = [2, 4, 6, 8, 9, 12, 14, 17, 16, 20, 22, 24, 26, 28, 30, 32, 34, 36, 38, 40, 42, 44, 46]
POD_DATA_VA = 0x4C2700
POD_VISUAL_VA = 0x4C7088
SECRET = {299: (8, 0), 301: (22, 1)}

# Exact PodData / PodVisualData .data overrides applied by the two secret pods.
SECRET_VISUAL_PATCHES = {
    0: {  # pod 299 (base 8)
        0x4C73F4: 0x408DC28F, 0x4C740C: 0x3FA147AE, 0x4C7410: 0x3E75C28F,
        0x4C7414: 0xBEEB851F, 0x4C7418: 0x3E851EB8, 0x4C741C: 0xC068F5C3,
        0x4C7420: 0xBE9EB852, 0x4C7424: 0x400E147B, 0x4C7428: 0x4031EB85,
        0x4C742C: 0,
    },
    1: {  # pod 301 (base 22)
        0x4C7A00: 0xBDA3D70A, 0x4C7A04: 0xBFD47AE1, 0x4C7A08: 0x4009999A,
        0x4C7A0C: 0x3F851EB8, 0x4C7A10: 0x40051EB8, 0x4C7A14: 0xBF8A3D71,
    },
}


def u32(d: bytes, o: int) -> int:
    return struct.unpack_from(">I", d, o)[0]


def orig_xf(d: bytes, nd: int) -> tuple[float, ...]:
    return struct.unpack_from(">12f", d, nd + 28)


def walk(d: bytes, node: int, out: dict, seen: set[int]) -> None:
    if not node or node in seen or node + 28 > len(d):
        return
    seen.add(node)
    t = u32(d, node)
    out["nodes"].append(node)
    if t in (0xD064, 0xD065):
        out["xf"].append(node)
    if t == 0x5065:
        out["sel"].append(node)
    n, kids = u32(d, node + 20), u32(d, node + 24)
    if t == 0x3064:
        for i in range(n):
            mesh = u32(d, kids + 4 * i)
            if mesh:
                out["meshes"].append(mesh)
    elif t & 0x4000:
        for i in range(n):
            walk(d, u32(d, kids + 4 * i), out, seen)


def cable_matrix(start: tuple[float, float, float], end: tuple[float, float, float], zero_basis: bool = False) -> list[float]:
    dx, dy, dz = start[0] - end[0], start[1] - end[1], start[2] - end[2]
    length = math.sqrt(dx * dx + dy * dy + dz * dz)
    if length < 1e-6:
        if zero_basis:
            return [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, start[0], start[1], start[2]]
        return [0.004, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.004, start[0], start[1], start[2]]
    ux, uy, uz = dx / length, dy / length, dz / length
    return [
        uy * 0.004, -ux * 0.004, 0.0,
        dx * 0.01, dy * 0.01, dz * 0.01,
        -ux * uz * 0.004, -uy * uz * 0.004, (ux * ux + uy * uy) * 0.004,
        start[0], start[1], start[2],
    ]


def compute_slot_transforms(v: tuple[float, ...], h_byte: int, has_slots: set[int], scene: bool) -> dict[int, list[float]]:
    quad = (3 in has_slots and 4 in has_slots)
    pos_z = 50.0 + 10.0 * h_byte
    cockpit_z = (-102.0 / 70.0) if scene else v[2]
    all_zero_pos = all(abs(v[i]) < 1e-6 for i in range(6))
    eng_z = cockpit_z if (scene and all_zero_pos) else v[5]
    shadow_z = ((-157.0 - pos_z) / 70.0) if scene else -157.0
    shadow_rx = (v[3] + 1.5) if quad else v[3]

    disc_s = 0.11 if scene else 1.12
    cone_s = 0.11 if scene else 1.12
    c_start_r = (v[0] + v[9], v[1] + v[10], cockpit_z + v[11])
    c_start_l = (v[0] - v[9], v[1] + v[10], cockpit_z + v[11])

    mats: dict[int, list[float]] = {
        1: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, v[3], v[4], eng_z],
        2: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, -v[3], v[4], eng_z],
        3: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, v[3] + 1.5, v[4], eng_z + 3.0],
        4: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, -(v[3] + 1.5), v[4], eng_z + 3.0],
        5: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, v[0], v[1], cockpit_z],
        10: cable_matrix(c_start_r, (v[3] + v[12], v[4] + v[13], v[5] + v[14]), zero_basis=all_zero_pos),
        11: cable_matrix(c_start_l, (-v[3] - v[12], v[4] + v[13], v[5] + v[14]), zero_basis=all_zero_pos),
        12: cable_matrix(c_start_r, (v[3] + 1.5 + v[12], v[4] + v[13], v[5] + 3.0 + v[14]), zero_basis=all_zero_pos),
        13: cable_matrix(c_start_l, (-(v[3] + 1.5) - v[12], v[4] + v[13], v[5] + 3.0 + v[14]), zero_basis=all_zero_pos),
        28: [disc_s, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, disc_s, 0.0, 0.0, 0.0],
        42: [disc_s, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, disc_s, 0.0, 0.0, 0.0],
        29: [1.0, 0.0, 0.0, 0.0, cone_s, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0],
        43: [1.0, 0.0, 0.0, 0.0, cone_s, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0],
        62: [0.004, 0.0, 0.0, 0.0, 0.004, 0.0, 0.0, 0.0, 0.004, shadow_rx, v[4], shadow_z],
        63: [0.004, 0.0, 0.0, 0.0, 0.004, 0.0, 0.0, 0.0, 0.004, -shadow_rx, v[4], shadow_z],
        64: [0.004, 0.0, 0.0, 0.0, 0.004, 0.0, 0.0, 0.0, 0.004, v[0], v[1], shadow_z],
    }
    return mats


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("game_dir", type=pathlib.Path)
    ap.add_argument("out_json", type=pathlib.Path)
    ap.add_argument("--modelblock", type=pathlib.Path, default=None)
    ap.add_argument("pod_ids", nargs="*", type=int)
    args = ap.parse_args()

    resolved = exe_compat.resolve_source(args.game_dir)
    if not resolved["supported"]:
        raise SystemExit(f"Unsupported or incomplete game directory: {args.game_dir} ({resolved})")

    exe_path = pathlib.Path(resolved["exe"])
    mb_path = args.modelblock or exe_compat.child_icase(exe_compat.child_icase(exe_compat.child_icase(pathlib.Path(resolved["path"]), "data"), "lev01"), "out_modelblock.bin")
    mb = mb_path.read_bytes()

    pe = pefile.PE(str(exe_path), fast_load=True)
    base = pe.OPTIONAL_HEADER.ImageBase
    base_img = pe.get_memory_mapped_image()

    result = {}
    scene_result = {}
    for mid in args.pod_ids:
        _, a, b = struct.unpack_from(">III", mb, 4 + 8 * mid)
        d = mb[a:b]
        info = {"nodes": [], "xf": [], "sel": [], "meshes": []}
        o, seen, root_ptrs = 4, set(), []
        while u32(d, o) != 0xFFFFFFFF:
            ptr = u32(d, o)
            root_ptrs.append(ptr)
            walk(d, ptr, info, seen)
            o += 4
        slot_by_node = {ptr: sl for sl, ptr in enumerate(root_ptrs) if ptr}
        has_slots = {sl for sl, ptr in enumerate(root_ptrs) if ptr}
        xf_set = set(info["xf"])

        img = bytearray(base_img)
        if mid in POD_MODELS:
            pilot_idx = POD_MODELS.index(mid)
        elif mid in SECRET:
            pilot_idx, patch_id = SECRET[mid]
            for addr, val in SECRET_VISUAL_PATCHES[patch_id].items():
                struct.pack_into("<I", img, addr - base, val)
        else:
            pilot_idx = 0

        v = struct.unpack_from("<27f", img, POD_VISUAL_VA + pilot_idx * 0x6C - base)
        h_byte = struct.unpack_from("<b", img, POD_DATA_VA + pilot_idx * 0x34 + 0x24 - base)[0]

        dp_slots = compute_slot_transforms(v, h_byte, has_slots, scene=False)
        ds_slots = compute_slot_transforms(v, h_byte, has_slots, scene=True)

        out = {"xf": {}, "flags1": {}, "sel": {}, "verts": {}}
        for sl, mat in dp_slots.items():
            if sl >= len(root_ptrs):
                continue
            nd = root_ptrs[sl]
            if not nd or nd not in xf_set:
                continue
            orig = orig_xf(d, nd)
            if any(abs(m_v - o_v) > 1e-5 for m_v, o_v in zip(mat, orig)):
                out["xf"][nd] = [round(x, 6) for x in mat]

        for sl in (6, 7, 8, 9, 62, 63, 64):
            if sl >= len(root_ptrs) or not root_ptrs[sl]:
                continue
            nd = root_ptrs[sl]
            new_flag = 0xFFFFFFFF if sl >= 62 else 0xFFFFFFFC
            if u32(d, nd + 4) != new_flag:
                out["flags1"][nd] = new_flag

        if root_ptrs and root_ptrs[0] and root_ptrs[0] in info["sel"]:
            out["sel"][root_ptrs[0]] = 0

        scene = {}
        for sl, mat in ds_slots.items():
            if sl >= len(root_ptrs):
                continue
            nd = root_ptrs[sl]
            if not nd or nd not in xf_set:
                continue
            orig = orig_xf(d, nd)
            if any(abs(m_v - o_v) > 1e-5 for m_v, o_v in zip(mat, orig)):
                scene[nd] = [round(x, 6) for x in mat]

        result[mid] = out
        scene_result[mid] = scene
        print("model %d: %d transforms, %d flags, 0 cable meshes" % (mid, len(out["xf"]), len(out["flags1"])))

    args.out_json.write_text(json.dumps(result), encoding="utf-8")
    scene_path = args.out_json.with_name("display_scene.json")
    scene_path.write_text(json.dumps(scene_result, separators=(",", ":")), encoding="utf-8")
    print("scene pose:", scene_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
