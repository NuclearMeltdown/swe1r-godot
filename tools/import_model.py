"""Convert original models (pods, pilots, hangar props) into game/data/models/<id>.json + .bin
and their textures into game/data/textures/<index>.png. Private use only; the output stays on
this machine and is not distributed.

Reads data/lev01/out_modelblock.bin and out_textureblock.bin (big endian, N64 layout).
The node tree is kept in original coordinates (Z up, original units); the Godot loader
(orig_model.gd) puts the axis change and the unit scale on the root. Written per model:
  <id>.bin   per vertex: float32 pos[3] (frame of the vertex's node), uint8 rgba[4],
             float32 uv[2] (4096 = one texture period), int8 normal[3] + pad
  <id>.json  nodes: parent, name, original 3x4 row-vector matrix (rvec, lvec, uvec, pos),
                    pivot (applied like the game: pos - pivot.R + pivot), visibility
             meshes: node, material, first vertex, vertex count
             materials: texture index, size, wrap per axis (0 repeat, 1 mirror, 2 clamp),
                    lit (vertices carry normals), alpha (0 opaque, 1 cut, 2 blend),
                    cull (0 none, 1 back, 2 front), primitive colour, uv offset
             anims: target node (8 axis-angle, 9 translation, 0xA scale) or material
                    (0xB/0xC uv scroll; 2 flipbook: mats, frames [texture, w, h] per key),
                    flags, durations, speed, key times and values

A display-pod json from display_pod.py (--display file) replaces node matrices, node flags,
selector values and cable vertices with what the game sets in the vehicle selection.

Usage: venv/Scripts/python -I import_model.py <game dir> [--display file.json] [--modelblock file] [--textureblock file] [--out-models dir] [--out-textures dir] <ids...|pods|pilots>
"""
import argparse, json, pathlib, struct, sys, zlib
import os
DATA = pathlib.Path(os.environ.get("EOR_DATA") or pathlib.Path(__file__).resolve().parent.parent / "game" / "data")

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT_MODELS = DATA / "models"
OUT_TEX = DATA / "textures"
NODE_MESH_GROUP, NODE_SELECTOR, NODE_LOD = 0x3064, 0x5065, 0x5066
NODE_TRANSFORMED, NODE_PIVOT, HAS_CHILDREN = 0xD064, 0xD065, 0x4000
POD_MODELS = [2, 4, 6, 8, 9, 12, 14, 17, 16, 20, 22, 24, 26, 28, 30, 32, 34, 36, 38, 40, 42, 44, 46]
PILOT_MODELS = [87, 86, 91, 93, 105, 89, 96, 99, 92, 95, 98, 88, 97, 100, 103, 106, 107, 90, 102, 94, 104, 101, 108]
VERTEX = struct.Struct("<3f4B2f3bx")
MISSING = [0]   # triangles that referenced a vertex the display list never loaded


def png(path, w, h, rgba):
    rows = b"".join(b"\0" + rgba[y * w * 4:(y + 1) * w * 4] for y in range(h))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def rgba5551(v):
    r, g, b = (v >> 11) & 31, (v >> 6) & 31, (v >> 1) & 31
    return bytes(((r << 3) | (r >> 2), (g << 3) | (g >> 2), (b << 3) | (b >> 2), 255 if v & 1 else 0))


class Textures:
    """out_textureblock.bin: u32 count, then per texture (pixels, palette, next) offsets.
    Type = N64 format * 256 + size: 2 RGBA16, 3 RGBA32, 0x200/0x201 CI4/CI8 (RGBA5551 palette),
    0x300-0x302 IA4/8/16, 0x400/0x401 I4/I8."""

    def __init__(self, data, out_dir=None):
        self.d = data
        self.out_dir = pathlib.Path(out_dir) if out_dir else OUT_TEX
        self.done = {}

    def export(self, idx, tp, w, h):
        key = idx
        if key in self.done:
            return self.done[key]
        pix, pal, nxt = struct.unpack_from(">III", self.d, 4 + 8 * idx)
        px = self.d[pix:pal or nxt]
        out = bytearray()
        n = w * h
        if tp in (0x200, 0x201):
            entries = 16 if tp == 0x200 else 256
            colours = [rgba5551(struct.unpack_from(">H", self.d, pal + 2 * i)[0]) for i in range(entries)]
            for i in range(n):
                c = (px[i // 2] >> (4 if i % 2 == 0 else 0)) & 15 if tp == 0x200 else px[i]
                out += colours[c]
        elif tp == 2:
            for i in range(n):
                out += rgba5551(struct.unpack_from(">H", px, 2 * i)[0])
        elif tp == 3:
            out += px[:4 * n]
        elif tp in (0x400, 0x401):
            for i in range(n):
                v = ((px[i // 2] >> (4 if i % 2 == 0 else 0)) & 15) * 17 if tp == 0x400 else px[i]
                out += bytes((v, v, v, v))
        elif tp == 0x300:
            for i in range(n):
                v = (px[i // 2] >> (4 if i % 2 == 0 else 0)) & 15
                ii = ((v >> 1) * 255) // 7
                out += bytes((ii, ii, ii, 255 if v & 1 else 0))
        elif tp == 0x301:
            for i in range(n):
                ii, a = (px[i] >> 4) * 17, (px[i] & 15) * 17
                out += bytes((ii, ii, ii, a))
        elif tp == 0x302:
            for i in range(n):
                out += bytes((px[2 * i],) * 3 + (px[2 * i + 1],))
        else:
            raise ValueError("texture %d: unknown type 0x%x" % (idx, tp))
        if len(out) < 4 * n:
            out += b"\0" * (4 * n - len(out))
        self.out_dir.mkdir(parents=True, exist_ok=True)
        png(self.out_dir / ("%d.png" % idx), w, h, bytes(out[:4 * n]))
        self.done[key] = True
        return True


class Model:
    def __init__(self, data, display):
        self.d = data
        self.disp = display or {}
        self.xf = {int(k): v for k, v in self.disp.get("xf", {}).items()}
        self.flags1 = {int(k): v for k, v in self.disp.get("flags1", {}).items()}
        self.sel = {int(k): v for k, v in self.disp.get("sel", {}).items()}
        self.verts = {int(k): v for k, v in self.disp.get("verts", {}).items()}
        self.nodes = []          # output nodes
        self.node_index = {}     # node offset -> output index
        self.mats = []
        self.mat_index = {}
        self.meshes = []
        self.pending = []        # (mesh, output node) found by the walk
        self.vbuf = bytearray()
        self.nverts = 0

    def u16(self, o): return struct.unpack_from(">H", self.d, o)[0]
    def s16(self, o): return struct.unpack_from(">h", self.d, o)[0]
    def u32(self, o): return struct.unpack_from(">I", self.d, o)[0]
    def s32(self, o): return struct.unpack_from(">i", self.d, o)[0]
    def f32(self, o): return struct.unpack_from(">f", self.d, o)[0]

    def roots(self):
        o, r = 4, []
        while self.u32(o) != 0xFFFFFFFF:
            r.append(self.u32(o))
            o += 4
        return r, o + 4

    def flags(self, node):
        return self.flags1.get(node, self.u32(node + 4))

    def matrix(self, node):
        if node in self.xf:
            return self.xf[node]
        return [self.f32(node + 28 + 4 * i) for i in range(12)]

    def add_node(self, node, parent, name):
        t = self.u32(node)
        entry = {"parent": parent, "name": name, "off": node}
        if t in (NODE_TRANSFORMED, NODE_PIVOT):
            entry["xf"] = [round(v, 6) for v in self.matrix(node)]
            if t == NODE_PIVOT and self.u16(node + 12) & 0x10:
                entry["pivot"] = [self.f32(node + 76 + 4 * i) for i in range(3)]
        self.node_index[node] = len(self.nodes)
        self.nodes.append(entry)
        return len(self.nodes) - 1

    def walk(self, node, parent, name=None):
        """Emits root and transformed nodes; selectors, LODs and groups fold into their parent."""
        if not node or node >= len(self.d) or node in self.node_index:
            return
        t = self.u32(node)
        if name is not None or t in (NODE_TRANSFORMED, NODE_PIVOT):
            parent = self.add_node(node, parent, name or "n%x" % node)
            if not self.flags(node) & 3:
                self.nodes[parent]["hidden"] = True
        elif not self.flags(node) & 3:
            return
        n, kids = self.u32(node + 20), self.u32(node + 24)
        if t == NODE_MESH_GROUP:
            for i in range(n):
                mesh = self.u32(kids + 4 * i)
                if mesh and self.u32(mesh + 48):
                    self.pending.append((mesh, parent))
            return
        if not t & HAS_CHILDREN:
            return
        sel = range(n)
        if t == NODE_SELECTOR:
            s = self.sel.get(node, self.s32(node + 28))
            sel = [] if s == -2 else (range(n) if s == -1 else [s])
        elif t == NODE_LOD:
            sel = range(min(n, 1))
        for i in sel:
            if i < n:
                child = self.u32(kids + 4 * i)
                if child and child < len(self.d) and (self.flags(child) & 3 or child in self.node_index):
                    self.walk(child, parent)
                elif child and self.u32(child) in (NODE_TRANSFORMED, NODE_PIVOT):
                    # hidden part: kept (hidden) so the game logic can show it
                    p = self.add_node(child, parent, "n%x" % child)
                    self.nodes[p]["hidden"] = True
                    self.walk_children(child, p)

    def walk_children(self, node, parent):
        n, kids = self.u32(node + 20), self.u32(node + 24)
        for i in range(n):
            child = self.u32(kids + 4 * i)
            if child and child < len(self.d):
                self.walk(child, parent)

    def material(self, mm):
        if mm in self.mat_index:
            return self.mat_index[mm]
        m = {"tex": -1}
        if mm:
            tp = self.u32(mm)
            m["lit"] = bool(tp & 0x11)
            m["cull"] = 1 if tp & 0x8 else (2 if tp & 0x40 else 0)
            mt, mat = self.u32(mm + 8), self.u32(mm + 12)
            if mt:
                idx = self.u32(mt + 0x38)
                ttype, w, h = self.u16(mt + 0xc), self.u16(mt + 0x10), self.u16(mt + 0x12)
                if idx >> 24 == 0xA and (idx & 0xFFFFFF) < TEX_COUNT:
                    idx &= 0xFFFFFF
                    textures.export(idx, ttype, w, h)
                    m.update(tex=idx, size=[w, h], ttype=ttype)
                    res = (self.s16(mt + 4), self.s16(mt + 6))
                    m["uv_off"] = [self.s16(mm + 4 + 2 * k) / res[k] if res[k] else 0.0 for k in range(2)]
                    m["res"] = list(res)
                sp = self.u32(mt + 0x1c)
                f = self.u32(sp) if sp else 0
                m["wrap"] = [1 if f & 0x10 else (2 if f & 0x20 else 0), 1 if f & 0x1 else (2 if f & 0x2 else 0)]
            if mat:
                # swrModel_Material: combine modes at +6..+21, render modes +24/+28, primitive colour +34
                m["cc"] = ["%08x" % self.u32(mat + 6 + 4 * k) for k in range(4)]
                rm = (self.u32(mat + 24), self.u32(mat + 28))
                m["rm"] = ["%08x" % v for v in rm]
                m["prim"] = list(self.d[mat + 34:mat + 38])
                m["alpha"] = alpha_mode(*rm)
                m["zcmp"] = bool(rm[1] & 0x10)
        self.mat_index[mm] = len(self.mats)
        self.mats.append(m)
        return self.mat_index[mm]

    def mesh(self, mesh, node):
        mm = self.u32(mesh)
        mi = self.material(mm)
        normals = bool(mm and self.u32(mm) & 0x11)
        cache = [None] * 64
        verts = self.u32(mesh + 52)
        if not self.u32(mesh + 44) and self.u32(mesh + 40):
            # bone mesh: slots below vertex_base_offset hold this mesh's first vertices,
            # placed by the referenced node; the rest pose puts them into this node's frame
            base = self.s16(mesh + 62)
            to_own = self.frame_change(self.u32(mesh + 40), node)
            for k in range(min(base, 64)):
                cache[k] = self.vertex(verts + 16 * k, normals, to_own)
        start = self.nverts
        o = self.u32(mesh + 48)
        while o + 8 <= len(self.d):
            c = self.d[o]
            if c == 1:
                n = (self.u16(o + 1) >> 4) & 0xFF
                v0 = (self.d[o + 3] >> 1) - n
                src = self.u32(o + 4)
                for k in range(n):
                    cache[v0 + k] = self.vertex(src + 16 * k, normals, None)
            elif c in (5, 6):
                for tri in ((1, 2, 3),) if c == 5 else ((1, 2, 3), (5, 6, 7)):
                    for k in tri:
                        v = cache[self.d[o + k] // 2]
                        if v is None:
                            MISSING[0] += 1
                            v = (0.0, 0.0, 0.0, 255, 0, 255, 255, 0.0, 0.0, 0, 0, 0)
                        self.vbuf += VERTEX.pack(*v)
                        self.nverts += 1
            elif c == 0xDF:
                break
            o += 8
        if self.nverts > start:
            self.meshes.append({"node": node, "mat": mi, "start": start, "count": self.nverts - start})

    def vertex(self, v, normals, m):
        # cable vertices as the display-pod animator deformed them
        base = None
        for vp, arr in self.verts_index():
            if vp <= v < vp + 16 * len(arr):
                base = arr[(v - vp) // 16]
                break
        x, y, z = base if base else (self.s16(v), self.s16(v + 2), self.s16(v + 4))
        if m:
            x, y, z = (x * m[0][k] + y * m[1][k] + z * m[2][k] + m[3][k] for k in range(3))
        s, t = self.s16(v + 8) / 4096.0, self.s16(v + 10) / 4096.0
        if normals:
            nx, ny, nz = struct.unpack_from(">3b", self.d, v + 12)
            return (x, y, z, 255, 255, 255, self.d[v + 15], s, t, nx, ny, nz)
        return (x, y, z, *self.d[v + 12:v + 16], s, t, 0, 0, 0)

    def verts_index(self):
        if not hasattr(self, "_vi"):
            self._vi = sorted(self.verts.items())
        return self._vi

    def world(self, node_index):
        m = [(1, 0, 0), (0, 1, 0), (0, 0, 1), (0, 0, 0)]
        i = node_index
        while i >= 0:
            nd = self.nodes[i]
            if "xf" in nd:
                f = nd["xf"]
                r = [tuple(f[0:3]), tuple(f[3:6]), tuple(f[6:9]), tuple(f[9:12])]
                if "pivot" in nd:
                    p = nd["pivot"]
                    r[3] = tuple(r[3][k] - sum(p[j] * r[j][k] for j in range(3)) + p[k] for k in range(3))
                m = mat_mul(m, r)
            i = nd["parent"]
        return m

    def frame_change(self, ref, own_index):
        """Matrix taking points of the referenced node's frame into the own node's frame."""
        i = None
        x = ref
        while x and i is None:
            i = self.node_index.get(x)
            x = self.parent_of.get(x, 0)
        a = self.world(i) if i is not None else IDENT
        b = self.world(own_index)
        return mat_mul(a, invert(b))

    def anims(self, after_roots):
        o = after_roots
        if self.d[o:o + 4] == b"Data":
            o += 8 + 4 * self.u32(o + 4)
        out = []
        if self.d[o:o + 4] != b"Anim":
            return out
        o += 4
        while self.u32(o):
            a = self.u32(o)
            o += 4
            flags = self.u32(a + 256)
            tp, target = flags & 0xF, self.u32(a + 292)
            n = self.u32(a + 260)
            per = {2: 0, 8: 4, 9: 3, 0xA: 3, 0xB: 1, 0xC: 1}.get(tp)
            if per is None or not target:
                continue
            times, vals = self.u32(a + 284), self.u32(a + 288)
            # same fields as the track objects (track.gd _anim_step) plus the raw flags
            e = {"type": tp, "flags": flags, "loop": bool(flags & 0x10),
                 "dur": self.f32(a + (268 if flags & 0x20 else 264)),
                 "speed": self.f32(a + 272), "times": [self.f32(times + 4 * i) for i in range(n)],
                 "values": [round(self.f32(vals + 4 * i), 6) for i in range(n * per)]}
            if tp == 2:
                # flipbook 0x426080: a null-ended list of mesh materials gets the key's
                # MaterialTexture (+8); per key here its texture index and size
                mats, tl = [], target
                while self.u32(tl):
                    if self.u32(tl) in self.mat_index:
                        mats.append(self.mat_index[self.u32(tl)])
                    tl += 4
                frames = []
                for i in range(n):
                    mt = self.u32(vals + 4 * i)
                    idx, ttype = self.u32(mt + 0x38), self.u16(mt + 0xc)
                    w, h = self.u16(mt + 0x10), self.u16(mt + 0x12)
                    if idx >> 24 != 0xA or (idx & 0xFFFFFF) >= TEX_COUNT:
                        break
                    textures.export(idx & 0xFFFFFF, ttype, w, h)
                    frames.append([idx & 0xFFFFFF, w, h])
                if not mats or len(frames) != n:
                    continue
                e["mats"], e["frames"] = mats, frames
                out.append(e)
                continue
            if tp in (0xB, 0xC):
                if target not in self.mat_index:
                    continue
                e["mat"] = self.mat_index[target]
            else:
                if target not in self.node_index:
                    continue
                e["node"] = self.node_index[target]
            out.append(e)
        return out

    def convert(self):
        roots, after = self.roots()
        self.parent_of = {}
        seen = set()

        def parents(n, p):
            if not n or n in seen or n >= len(self.d):
                return
            seen.add(n)
            self.parent_of[n] = p
            if self.u32(n) & HAS_CHILDREN and self.u32(n) != NODE_MESH_GROUP:
                c, kids = self.u32(n + 20), self.u32(n + 24)
                for i in range(c):
                    parents(self.u32(kids + 4 * i), n)
        for r in roots:
            parents(r, 0)
        # roots reachable from root 0 (pods: everything) are named after their part index
        part_of = {r: i for i, r in reversed(list(enumerate(roots))) if r}
        alt = self.altn(after)
        # alt model (no part 0): the game draws its alt nodes, the part table only points into
        # them, so their subtrees come first (pilot 0's cockpit flaps hang below one)
        if alt and not (roots and roots[0]):
            for j, a in enumerate(alt):
                if a and a not in self.node_index and (self.u32(a) in (NODE_TRANSFORMED, NODE_PIVOT,
                        NODE_MESH_GROUP) or self.u32(a) & HAS_CHILDREN):
                    self.walk(a, -1, "alt%d" % j)
        self.walk(roots[0], -1, "part0") if roots and roots[0] else None
        for i, r in enumerate(roots):
            if r and r not in self.node_index and r not in seen_below(self, roots[0]):
                self.walk(r, -1, "part%d" % i)
        for r, i in part_of.items():
            if r in self.node_index:
                self.nodes[self.node_index[r]]["name"] = "part%d" % i
        # AltN (swrModel_FixupAltNodePointers 0x448c70): a pod model lists child cells that
        # the game fills with the nodes its alt model lists, in the same order
        slots, alt_nodes, cells = [], [], []
        for j, a in enumerate(alt):
            c = self.u32(a)
            cells.append(-1 if not c else self.node_index.get(c, -2 - (self.u32(c) & 0xFFFF)))
            if self.u32(a) in (NODE_TRANSFORMED, NODE_PIVOT, NODE_MESH_GROUP) or a in self.node_index \
                    or self.u32(a) & HAS_CHILDREN:
                if a not in self.node_index:
                    self.walk(a, -1, "alt%d" % j)
                alt_nodes.append(self.node_index.get(a, -1))
            slots.append(self.cell_parent(a))
        # meshes after the walk: bone meshes need the node they reference placed
        for mesh, node in self.pending:
            self.mesh(mesh, node)
        info = {"nodes": self.nodes, "meshes": self.meshes, "materials": self.mats,
                "anims": self.anims(after)}
        if alt and all(i >= 0 for i in alt_nodes) and len(alt_nodes) == len(alt):
            info["alt_nodes"] = alt_nodes
        elif alt:
            info["alt_slots"] = slots
            info["alt_cells"] = cells   # what the cell held: node index, -1 empty, -2-type merged
        return info

    def altn(self, after_roots):
        """Entries of the AltN block after Data and Anim (layout as 0x448c70 skips them)."""
        o = after_roots
        if self.d[o:o + 4] == b"Data":
            o += 8 + 4 * max(self.s32(o + 4), 0)
        if self.d[o:o + 4] == b"Anim":
            o += 4
            while self.u32(o):
                o += 4
            o += 4
        out = []
        if self.d[o:o + 4] != b"AltN":
            return out
        o += 4
        while self.u32(o):
            out.append(self.u32(o))
            o += 4
        return out

    def cell_parent(self, cell):
        """Output node holding child cell `cell` (nearest kept ancestor), or -1."""
        for n in self.parent_of:
            t = self.u32(n)
            if not t & HAS_CHILDREN or t == NODE_MESH_GROUP:
                continue
            kids, cnt = self.u32(n + 24), self.u32(n + 20)
            if kids <= cell < kids + 4 * cnt:
                while n and n not in self.node_index:
                    n = self.parent_of.get(n, 0)
                return self.node_index.get(n, -1)
        return -1


def seen_below(model, root):
    if not hasattr(model, "_below"):
        model._below = set()
        stack = [root] if root else []
        while stack:
            n = stack.pop()
            if not n or n in model._below or n >= len(model.d):
                continue
            model._below.add(n)
            t = model.u32(n)
            if t & HAS_CHILDREN and t != NODE_MESH_GROUP:
                c, kids = model.u32(n + 20), model.u32(n + 24)
                stack += [model.u32(kids + 4 * i) for i in range(c)]
    return model._below


IDENT = [(1, 0, 0), (0, 1, 0), (0, 0, 1), (0, 0, 0)]


def mat_mul(a, b):
    """Row-vector affine 3x4 matrices (rvec, lvec, uvec, pos): apply a, then b."""
    r = [tuple(a[i][0] * b[0][k] + a[i][1] * b[1][k] + a[i][2] * b[2][k] for k in range(3)) for i in range(3)]
    p = a[3]
    r.append(tuple(p[0] * b[0][k] + p[1] * b[1][k] + p[2] * b[2][k] + b[3][k] for k in range(3)))
    return r


def invert(m):
    (a, b, c), (d, e, f), (g, h, i) = m[0], m[1], m[2]
    det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
    inv = [((e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det),
           ((f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det),
           ((d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det)]
    p = m[3]
    inv.append(tuple(-(p[0] * inv[0][k] + p[1] * inv[1][k] + p[2] * inv[2][k]) for k in range(3)))
    return inv


def alpha_mode(rm1, rm2):
    """N64 render mode (rm1 = cycle 1 blender, here pass or fog; rm2 = cycle 2 and the flags):
    Z-updating alpha-compare threshold surfaces (e.g. 0x00104979) are cutout geometry, not
    depthless translucent overlays; otherwise FORCE_BL in cycle 2 blends IN * A_IN + MEM * (1 - A)."""
    if (rm2 & 0x20) and ((rm1 | rm2) & 3 == 1):
        return 1
    if rm2 & 0x4000 and (rm2 >> 20) & 3 == 1 and (rm2 >> 16) & 3 == 0:
        return 2
    if (rm1 | rm2) & 3 == 1 or rm2 & 0x3000 == 0x3000:
        return 1
    return 0


def load_textures(tb, out_dir=None):
    """Sets the texture block Model.material exports from (also used by import_track)."""
    global textures, TEX_COUNT
    TEX_COUNT = struct.unpack_from(">I", tb, 0)[0]
    textures = Textures(tb, out_dir=out_dir)


def export_models(mb_bytes, tb_bytes, ids, display=None, out_models=None, out_textures=None):
    """Convert specific model IDs from arbitrary block buffers into target directories."""
    out_models = pathlib.Path(out_models) if out_models else OUT_MODELS
    out_textures = pathlib.Path(out_textures) if out_textures else OUT_TEX
    display = display or {}
    load_textures(tb_bytes, out_dir=out_textures)
    for d in (out_models, out_textures):
        # read with FileAccess like the sprites; Godot does not need to import them
        d.mkdir(parents=True, exist_ok=True)
        (d / ".gdignore").touch()
    stats = []
    for mid in ids:
        _, a, b = struct.unpack_from(">III", mb_bytes, 4 + 8 * mid)
        m = Model(mb_bytes[a:b], display.get(str(mid)))
        # swrObjTrig_LoadAndInitializeTriggerModels (0x47df16) uses BOTH children
        # of model 197's root selector: 1 upright, 0 knocked over. Preserve their
        # actual geometry so the SpawnFlag trigger can switch states at runtime.
        if mid == 197:
            for root in m.roots()[0]:
                if m.u32(root) == NODE_SELECTOR:
                    m.sel[root] = -1
        info = m.convert()
        (out_models / ("%d.bin" % mid)).write_bytes(bytes(m.vbuf))
        (out_models / ("%d.json" % mid)).write_text(json.dumps(info, separators=(",", ":")))
        print("model %d: %d nodes, %d meshes, %d materials, %d verts, %d anims" % (
            mid, len(info["nodes"]), len(info["meshes"]), len(info["materials"]), m.nverts, len(info["anims"])))
        stats.append((mid, len(info["nodes"]), len(info["meshes"]), m.nverts))
    print("textures:", len(textures.done))
    return stats


def main():
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument("--display", default=None)
    ap.add_argument("--modelblock", default=None)
    ap.add_argument("--textureblock", default=None)
    ap.add_argument("--out-models", default=None)
    ap.add_argument("--out-textures", default=None)
    ns, rest = ap.parse_known_args(sys.argv[1:])
    tools_dir = str(pathlib.Path(__file__).resolve().parent)
    if tools_dir not in sys.path:
        sys.path.insert(0, tools_dir)
    import exe_compat
    root = pathlib.Path(rest[0])
    data_dir = exe_compat.child_icase(root, "data")
    lev = exe_compat.child_icase(data_dir, "lev01")
    mb = (pathlib.Path(ns.modelblock) if ns.modelblock else exe_compat.child_icase(lev, "out_modelblock.bin")).read_bytes()
    tb = (pathlib.Path(ns.textureblock) if ns.textureblock else exe_compat.child_icase(lev, "out_textureblock.bin")).read_bytes()
    display = json.loads(pathlib.Path(ns.display).read_text()) if ns.display else {}
    ids = []
    for a in rest[1:]:
        ids += POD_MODELS if a == "pods" else PILOT_MODELS if a == "pilots" else [int(a)]
    export_models(mb, tb, ids, display=display, out_models=ns.out_models, out_textures=ns.out_textures)


if __name__ == "__main__":
    main()
