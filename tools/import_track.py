"""Convert an original track from the local game install into game/data/tracks/<n>/.
Private use only; the output stays on this machine and is not distributed.

Reads data/lev01/out_modelblock.bin and out_splineblock.bin (big endian, N64 layout)
and the track table g_aTrackInfos from SWEP1RCR.EXE. Writes, in Godot units
(metres, Y up; original (x, y, z) -> (x, z, -y) / 3.6):
  collision.bin  float32 triangles (9 per tri), ordered by collision group
  collmesh.bin   uint16 mesh index per collision triangle
  visual.bin     per vertex: float32 pos[3], uint8 rgba[4], float32 uv[2]; tris in order
  track.json     visual and collision groups with their zone masks, the mesh table
                 (surface behaviours), the full spline graph in pod units (original
                 units, Godot axes), the lap progress table and the baked mesh samples,
                 and the animated objects

Animated objects: the model's "Anim" list moves transformed nodes every frame (type 8
axis-angle rotation, 9 translation, 0xA scale; swrModel_UpdateAnimations). Their subtrees
are written in the node's own frame (groups with "obj" >= 0); track.json "objects" holds
the static matrix above each node (in its parent object's frame), the rest matrix and the
key frames, all in original coordinates (row-vector 3x4: rvec, lvec, uvec, pos). The
spline mesh samples are baked at the rest pose, as the game bakes them at load.

Zones work as in the original: every node below the root carries flags_1 (render) and
flags_2 (collision). The static bits must contain the track's mask (planet track number
bit | 2, plus 4 for render and for collision above 150 km/h); the high bits must share
a bit with the pod's collision toggles, which surface behaviours switch (unk20/unk21).

Usage: venv/Scripts/python -I import_track.py <game dir> <track index 0-24|all>
"""
import json, math, struct, sys, pathlib
import pefile
import os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import import_model as im      # materials and textures exactly as for the models
from model_data import light_streaks
DATA = pathlib.Path(os.environ.get("EOR_DATA") or pathlib.Path(__file__).resolve().parent.parent / "game" / "data")

UNIT = 1.0 / 3.6
NODE_MESH_GROUP = 0x3064
NODE_SELECTOR = 0x5065
NODE_LOD_SELECTOR = 0x5066
NODE_TRANSFORMED = 0xD064
NODE_TRANSFORMED_WITH_PIVOT = 0xD065
NODE_TRANSFORMED_COMPUTED = 0xD066
HAS_CHILDREN = 0x4000
ZONE_BITS = 0xFFFFFF00
SPEED_BIT = 4
AMBIGUOUS = 8
SAMPLES_PER_SEGMENT = 10
PROGRESS_STEPS = 100


def godot(x, y, z):
    return (x * UNIT, z * UNIT, -y * UNIT)


def pod_units(x, y, z):
    return (x, z, -y)


def f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def mat_mul(a, b):
    """Row-vector affine 3x4 matrices (rvec, lvec, uvec, pos): apply a, then b."""
    r = []
    for i in range(3):
        r.append(tuple(a[i][0] * b[0][k] + a[i][1] * b[1][k] + a[i][2] * b[2][k] for k in range(3)))
    p = a[3]
    r.append(tuple(p[0] * b[0][k] + p[1] * b[1][k] + p[2] * b[2][k] + b[3][k] for k in range(3)))
    return r


def apply(m, x, y, z):
    return tuple(x * m[0][k] + y * m[1][k] + z * m[2][k] + m[3][k] for k in range(3))


IDENTITY = [(1, 0, 0), (0, 1, 0), (0, 0, 1), (0, 0, 0)]


def zone_add(cond, mask):
    """Add a node's zone mask to a path condition (all masks must share a bit with the
    toggles). A mask that contains another one is implied by it and dropped."""
    mask &= ZONE_BITS
    if mask == ZONE_BITS or any(c & mask == c for c in cond):
        return cond
    return tuple(sorted([c for c in cond if c & mask != mask] + [mask]))


class Model:
    def __init__(self, data, all_mask):
        self.d = data
        self.all_mask = all_mask
        self.mm = im.Model(data, None)   # material parser; mats end up in track.json
        self.coll = {}          # (zone condition, slow only) -> list of (tri, mesh index)
        self.bake = []          # (tri in original coords, mesh index), static mask only
        self.groups = {}        # (zone condition, material) -> list of vertices (pos, rgba, uv)
        self.meshes = {}        # mesh offset -> index
        self.seen = set()
        self.anims = {}         # node offset -> list of animations moving it
        self.objects = []       # animated nodes reached by the walks, parents first
        self.sky_order = {}     # material -> draw order below the camera-following sky node
        self.obj_of = {}        # node offset -> object index
        self.mesh_obj = {}      # mesh index -> object index of its collision
        self.descs = []         # trigger descriptions in tree order
        self.mesh_trig = {}     # mesh offset -> first trigger description of its list
        self.trig_nodes = set() # affected nodes a trigger hides: objects without animation
        self.attach_nodes = set() # affected locator nodes for world-prop triggers (208, 308, 310)
        self.f2_clear = {}      # node -> flags_2 bits swrObjTrig clears at load (0x47d380)

    # swrModel_LoadAllAnimationsOfModel: the pointer list after the "Data" chunk.
    def load_anims(self):
        o = 4
        while self.u32(o) != 0xFFFFFFFF:
            o += 4
        o += 4
        if self.d[o:o + 4] == b"Data":
            o += 8 + 4 * self.u32(o + 4)
        if self.d[o:o + 4] != b"Anim":
            return
        o += 4
        while self.u32(o):
            a = self.u32(o)
            o += 4
            flags = self.u32(a + 256)
            tp, node = flags & 0xF, self.u32(a + 292)
            if tp not in (8, 9, 0xA) or not node or flags & 0x80000000 or not flags & 0x10000000:
                continue
            n = self.u32(a + 260)
            per = 4 if tp == 8 else 3
            times, vals = self.u32(a + 284), self.u32(a + 288)
            self.anims.setdefault(node, []).append({
                "type": tp, "loop": bool(flags & 0x10),
                "dur": self.f32(a + (268 if flags & 0x20 else 264)), "speed": self.f32(a + 272),
                "times": [self.f32(times + 4 * i) for i in range(n)],
                "values": [self.f32(vals + 4 * i) for i in range(n * per)]})

    def object(self, node, m, parent):
        if node not in self.obj_of:
            self.obj_of[node] = len(self.objects)
            t = self.u32(node)
            rest = [self.f32(node + 28 + 4 * i) for i in range(12)] \
                if t in (NODE_TRANSFORMED, NODE_TRANSFORMED_WITH_PIVOT) else [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0]
            self.objects.append({
                "parent": parent, "base": [v for row in m for v in row],
                "rest": rest, "anims": self.anims.get(node, [])})
        return self.obj_of[node]

    def is_object(self, node):
        return node in self.anims or node in self.trig_nodes

    # Trigger descriptions (swrModel_Behavior +60, 44 bytes each, linked by +40) hang off the
    # collision meshes. Found before the walks: the nodes they hide become objects, and the
    # load step (swrObjTrig 0x47d380) clears collision bits of some affected nodes.
    HIDES = (100, 102, 103, 201, 202, 212, 213, 306, 314, 501)
    ATTACHES = (208, 308, 310)

    def scan_triggers(self, roots):
        seen = set()
        stack = list(reversed(roots))
        while stack:
            node = stack.pop()
            if not node or node >= len(self.d) or node in seen:
                continue
            seen.add(node)
            t, n, kids = self.u32(node), self.u32(node + 20), self.u32(node + 24)
            if t == NODE_MESH_GROUP:
                for i in range(n):
                    mesh = self.u32(kids + 4 * i)
                    b = self.u32(mesh + 4) if mesh else 0
                    head = self.u32(b + 60) if b else 0
                    if head:
                        self.mesh_trig[mesh] = head
                        d = head
                        while d and d not in self.descs:
                            self.descs.append(d)
                            d = self.u32(d + 40)
            elif t & HAS_CHILDREN:
                stack += [self.u32(kids + 4 * i) for i in reversed(range(n))]
        for d in self.descs:
            tp, aff = self.u16(d + 36), self.u32(d + 32)
            if not aff:
                continue
            if tp in self.HIDES:
                self.trig_nodes.add(aff)
            if tp in self.ATTACHES:
                self.attach_nodes.add(aff)
            if tp == 201:
                self.f2_clear[aff] = self.f2_clear.get(aff, 0) | 2
            elif tp in (202, 212):
                self.f2_clear[aff] = self.f2_clear.get(aff, 0) | SPEED_BIT

    def subtree(self, node, out):
        if not node or node >= len(self.d) or node in out:
            return out
        out.append(node)
        t = self.u32(node)
        if t & HAS_CHILDREN and t != NODE_MESH_GROUP:
            n, kids = self.u32(node + 20), self.u32(node + 24)
            for i in range(n):
                self.subtree(self.u32(kids + 4 * i), out)
        return out

    def triggers(self):
        idx = {d: i for i, d in enumerate(self.descs)}
        out = []
        for d in self.descs:
            aff = self.u32(d + 32)
            # swrModel_NodeSetAnimationFlagsAndSpeed (0x47bd80) reaches the pivot nodes below
            anim = [self.obj_of[x] for x in self.subtree(aff, [])
                    if self.u32(x) == NODE_TRANSFORMED_WITH_PIVOT and x in self.anims and x in self.obj_of]
            out.append({
                "c": [self.f32(d + 4 * k) for k in range(3)], "dir": [self.f32(d + 12 + 4 * k) for k in range(3)],
                "w": self.f32(d + 24), "h": self.f32(d + 28), "type": self.u16(d + 36), "flags": self.u16(d + 38),
                "next": idx.get(self.u32(d + 40), -1), "obj": self.obj_of.get(aff, -1) if aff else -1,
                "own": self.obj_of[aff] if aff in self.anims and aff in self.obj_of else -1, "anim": anim})
        return out

    def u16(self, o): return struct.unpack_from(">H", self.d, o)[0]
    def s16(self, o): return struct.unpack_from(">h", self.d, o)[0]
    def u32(self, o): return struct.unpack_from(">I", self.d, o)[0]
    def s32(self, o): return struct.unpack_from(">i", self.d, o)[0]
    def f32(self, o): return struct.unpack_from(">f", self.d, o)[0]

    def transform(self, node, t, m):
        if t in (NODE_TRANSFORMED, NODE_TRANSFORMED_WITH_PIVOT):
            f = [self.f32(node + 28 + 4 * i) for i in range(12)]
            m = mat_mul([tuple(f[0:3]), tuple(f[3:6]), tuple(f[6:9]), tuple(f[9:12])], m)
        return m

    def mesh_index(self, mesh):
        return self.meshes.setdefault(mesh, len(self.meshes))

    # Collision: swrModel_CollideNodeRecursiveRay walks every child (no selector, no LOD)
    # whose flags_2 contain the static mask and share a bit with the toggles. The bake walk
    # takes every node at rest; the other one starts an object at each animated node.
    def walk_collision(self, node, m, cond, slow, bake, obj=-1):
        if node == 0 or node >= len(self.d):
            return
        t = self.u32(node)
        n = self.u32(node + 20)
        kids = self.u32(node + 24)
        if t == NODE_MESH_GROUP:
            for i in range(n):
                mesh = self.u32(kids + 4 * i)
                key = (mesh, id(m), cond, slow, bake, obj)
                if mesh and self.u32(mesh + 44) and key not in self.seen:
                    self.seen.add(key)
                    mi = self.mesh_index(mesh)
                    tris = self.collision(m, mesh)
                    if bake:
                        self.bake += [(tri, mi) for tri in tris]
                    else:
                        self.coll.setdefault((cond, slow, obj), []).extend((tri, mi) for tri in tris)
                        self.mesh_obj[mi] = obj
            return
        if not t & HAS_CHILDREN:
            return
        if not bake and self.is_object(node):
            obj, m = self.object(node, m, obj), IDENTITY
        else:
            m = self.transform(node, t, m)
        for i in range(n):
            child = self.u32(kids + 4 * i)
            if not child or child >= len(self.d):
                continue
            f2 = self.u32(child + 8) & ~self.f2_clear.get(child, 0)
            if f2 & self.all_mask != self.all_mask:
                continue
            if bake:
                if f2:
                    self.walk_collision(child, m, cond, slow, True)
            elif f2 & ZONE_BITS:
                self.walk_collision(child, m, zone_add(cond, f2), slow or not f2 & SPEED_BIT, False, obj)

    def collision(self, m, o):
        n_prim, p_type = self.u16(o + 32), self.u16(o + 34)
        sizes, idx, cv = self.u32(o + 36), self.u32(o + 40), self.u32(o + 44)

        def vert(i):
            if idx:
                i = self.u16(idx + 2 * i)
            v = cv + 6 * i
            return apply(m, self.s16(v), self.s16(v + 2), self.s16(v + 4))
        tris = []
        if p_type == 3:
            for i in range(n_prim):
                tris.append((vert(3 * i), vert(3 * i + 1), vert(3 * i + 2)))
        elif p_type == 4:
            for i in range(n_prim):
                a, b, c, d = (vert(4 * i + k) for k in range(4))
                tris += [(a, b, c), (a, c, d)]
        elif p_type in (5, 7):
            base = 0
            for s in range(n_prim):
                ln = self.u32(sizes + 4 * s)
                for j in range(ln - 2):
                    tris.append((vert(base + j), vert(base + j + 1), vert(base + j + 2)))
                base += ln
        return tris

    # Rendering: selectors and LODs pick children; flags_1 must contain the static mask
    # plus the render bit and share a bit with the toggles of the followed pod.
    # Sky: header root 2 (someRootNodeChildNodes[0], swrObjJdge 0x465577) holds a computed
    # node with follow_model_position set; its subtree is drawn around the camera.
    def walk_visual(self, node, m, cond, obj=-1, sky=False):
        if node == 0 or node >= len(self.d):
            return
        t = self.u32(node)
        n = self.u32(node + 20)
        kids = self.u32(node + 24)
        if t == NODE_MESH_GROUP:
            for i in range(n):
                mesh = self.u32(kids + 4 * i)
                key = (mesh, id(m), cond, "v", obj, sky)
                if mesh and self.u32(mesh + 48) and key not in self.seen:
                    self.seen.add(key)
                    self.display_list(m, self.u32(mesh), self.u32(mesh + 48), cond, obj, sky)
            return
        if not t & HAS_CHILDREN:
            return
        if t == NODE_TRANSFORMED_COMPUTED and self.u16(node + 28) == 1:
            m, sky = IDENTITY, True
        elif self.is_object(node):
            obj, m = self.object(node, m, obj), IDENTITY
        else:
            m = self.transform(node, t, m)
        sel = range(n)
        if t == NODE_SELECTOR:
            s = self.s32(node + 28)
            sel = [] if s == -2 else (range(n) if s == -1 else [s])
        elif t == NODE_LOD_SELECTOR:
            sel = range(min(n, 1))
        need = self.all_mask | SPEED_BIT
        for i in sel:
            if i >= n:
                continue
            child = self.u32(kids + 4 * i)
            if not child or child >= len(self.d):
                continue
            f1 = self.u32(child + 4)
            if f1 & need == need and f1 & ZONE_BITS:
                self.walk_visual(child, m, zone_add(cond, f1), obj, sky)

    def walk_trigger_locators(self, node, m, obj=-1, seen=None):
        """Register empty trigger locator nodes (208, 308, 310) that lack zone bits."""
        if seen is None:
            seen = set()
        if not node or node >= len(self.d) or node in seen or not self.attach_nodes:
            return
        seen.add(node)
        t = self.u32(node)
        if node in self.obj_of:
            obj, m = self.obj_of[node], IDENTITY
        elif node in self.attach_nodes:
            obj, m = self.object(node, m, obj), IDENTITY
        else:
            m = self.transform(node, t, m)
        if t & HAS_CHILDREN and t != NODE_MESH_GROUP:
            n, kids = self.u32(node + 20), self.u32(node + 24)
            for i in range(n):
                self.walk_trigger_locators(self.u32(kids + 4 * i), m, obj, seen)

    def display_list(self, m, mat, dl, cond, obj, sky):
        normals = bool(mat and self.u32(mat) & 0x11)
        mi = self.mm.material(mat)
        out = self.groups.setdefault((cond, mi, obj, sky), [])
        if sky:
            self.sky_order.setdefault(mi, len(self.sky_order))
        cache = [None] * 64
        o = dl
        while o + 8 <= len(self.d):
            c = self.d[o]
            if c == 1:
                n = (self.u16(o + 1) >> 4) & 0xFF
                v0 = (self.d[o + 3] >> 1) - n
                src = self.u32(o + 4)
                for k in range(n):
                    v = src + 16 * k
                    x, y, z = self.s16(v), self.s16(v + 2), self.s16(v + 4)
                    # in texture periods, 4096 = one period as for the models
                    u, w = self.s16(v + 8) / 4096.0, self.s16(v + 10) / 4096.0
                    rgba = (255, 255, 255, self.d[v + 15]) if normals else tuple(self.d[v + 12:v + 16])
                    nrm = (0.0, 0.0, 0.0)
                    if normals:
                        a, o0 = apply(m, *struct.unpack_from("3b", self.d, v + 12)), apply(m, 0, 0, 0)
                        nrm = godot(*(a[k] - o0[k] for k in range(3)))
                    cache[v0 + k] = (godot(*apply(m, x, y, z)), rgba, (u, w), nrm)
            elif c == 5:
                tri = [self.d[o + 1] // 2, self.d[o + 2] // 2, self.d[o + 3] // 2]
                out += [cache[i] for i in tri]
            elif c == 6:
                for t in ((1, 2, 3), (5, 6, 7)):
                    out += [cache[self.d[o + k] // 2] for k in t]
            elif c == 0xDF:
                break
            o += 8

    def behaviour(self, mesh):
        b = self.u32(mesh + 4)
        if not b:
            return None
        return [self.u16(b), self.u32(b + 44), self.u32(b + 52), self.u32(b + 56), self.u32(b + 60)]


class Spline:
    """swrSpline type 1 (flat Bezier), the only type the 25 tracks use."""

    def __init__(self, d):
        self.count = struct.unpack_from(">i", d, 4)[0]
        self.ids = struct.unpack_from(">i", d, 8)[0]
        self.nodes = []
        for i in range(self.count):
            o = 16 + 84 * i
            nc, pc, n1, n2, p1, p2, p3, p4 = struct.unpack_from(">8h", d, o)
            f = struct.unpack_from(">12f", d, o + 16)
            prog = struct.unpack_from(">h", d, o + 64)[0]
            ids = list(struct.unpack_from(">8h", d, o + 66))
            self.nodes.append({"next": [n1, n2][:max(nc, 0)], "prev": [p1, p2, p3, p4][:max(pc, 0)],
                               "pos": f[0:3], "rot": f[3:6], "h1": f[6:9], "h2": f[9:12],
                               "progress": prog, "set": ids})


class Cursor:
    def __init__(self, sp, n0, n1, bf):
        self.sp, self.n0, self.n1, self.bf, self.t, self.end = sp, n0, n1, bf, 0.0, False

    def copy(self):
        c = Cursor(self.sp, self.n0, self.n1, self.bf)
        c.t, c.end = self.t, self.end
        return c

    def cp(self):
        return self.n0 if self.bf == 0 else self.sp.nodes[self.n0]["set"][self.bf]

    def step(self):
        if self.end:
            return
        nxt = self.sp.nodes[self.n1]["next"]
        if not nxt:
            self.end, self.t = True, 1.0
            return
        self.bf >>= 1
        self.n0, self.n1 = self.n1, nxt[0]

    def normalise(self):
        while self.t >= 1.0 and not self.end:
            self.t -= 1.0
            self.step()
        self.t = min(max(self.t, 0.0), 1.0)

    def pos(self, t=None):
        t = self.t if t is None else t
        a, b = self.sp.nodes[self.n0], self.sp.nodes[self.n1]
        p0, p1, p2, p3 = a["pos"], a["h2"], b["h1"], b["pos"]
        s = 1.0 - t
        return tuple(s * s * s * p0[k] + 3 * s * s * t * p1[k] + 3 * s * t * t * p2[k] + t * t * t * p3[k]
                     for k in range(3))


def build_progress(sp):
    """swrSpline_BuildProgressTable (0x47f470) and TraceProgress (0x47f060), step 100."""
    px = [-1.0] * sp.ids
    py = [0.0] * sp.ids
    order = [0xFFFF] * sp.ids
    state = {"counter": 0, "length": 0.0}
    inv = f32(1.0 / PROGRESS_STEPS)

    def trace(cur):
        cp0 = cur.cp()
        if px[cp0] > 0:
            return
        root = cur.bf == 0
        start = 0.0 if root else px[cur.n0]
        px[cp0] = start
        local = cur.copy()
        dist = 0.0
        prev = local.pos()
        seg, last, end_val = 0, -1, None
        while end_val is None:
            seg += 1
            tt = 0.0
            for _ in range(1, PROGRESS_STEPS):
                tt = f32(tt + inv)
                p = local.pos(tt)
                dist = f32(dist + math.dist(prev, p))
                prev = p
            local.t = 1.0
            local.normalise()
            cp = local.cp()
            if cp == last:
                end_val = 1.0
                break
            last = cp
            p = local.pos()
            dist = f32(dist + math.dist(prev, p))
            prev = p
            if px[cp] < 0:
                px[cp] = dist
                local.t = 0.0
            else:
                end_val = px[cp]
        if end_val == 0:
            end_val = 1.0
        if root:
            state["length"] = dist
        local = cur.copy()
        prev_cp = None
        for i in range(seg):
            cp = local.cp()
            order[cp] = state["counter"]
            r = (px[cp] - start) / dist
            val = f32(r * end_val + (1.0 - r) * start)
            px[cp] = val
            if prev_cp is not None:
                py[prev_cp] = f32(val - px[prev_cp])
            prev_cp = cp
            local.t = 1.0
            local.normalise()
            local.t = 0.0
        py[prev_cp] = f32(end_val - px[prev_cp])
        state["counter"] += 1

    for prog in range(sp.count):
        for n0, node in enumerate(sp.nodes):
            if node["progress"] != prog:
                continue
            bf = 0
            for i, n1 in enumerate(node["next"]):
                bf = (bf & ~1) | (1 if i else 0)
                trace(Cursor(sp, n0, n1, bf))
    return px, py, order, state["length"]


class Grid:
    """XY bucket grid for the vertical bake rays (both faces, nearest hit)."""
    CELL = 64.0

    def __init__(self, tris):
        self.tris = tris
        self.cells = {}
        for i, ((a, b, c), _) in enumerate(tris):
            x0, x1 = min(a[0], b[0], c[0]), max(a[0], b[0], c[0])
            y0, y1 = min(a[1], b[1], c[1]), max(a[1], b[1], c[1])
            for gx in range(int(math.floor(x0 / self.CELL)), int(math.floor(x1 / self.CELL)) + 1):
                for gy in range(int(math.floor(y0 / self.CELL)), int(math.floor(y1 / self.CELL)) + 1):
                    self.cells.setdefault((gx, gy), []).append(i)

    def ray(self, o, up, length):
        best, hit = length, None
        for i in self.cells.get((int(math.floor(o[0] / self.CELL)), int(math.floor(o[1] / self.CELL))), ()):
            (a, b, c), mesh = self.tris[i]
            d = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
            if abs(d) < 1e-9:
                continue
            u = ((o[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (o[1] - a[1])) / d
            v = ((b[0] - a[0]) * (o[1] - a[1]) - (o[0] - a[0]) * (b[1] - a[1])) / d
            if u < 0 or v < 0 or u + v > 1:
                continue
            z = a[2] + u * (b[2] - a[2]) + v * (c[2] - a[2])
            dist = z - o[2] if up else o[2] - z
            if 0 <= dist <= best:
                best, hit = dist, mesh
        return hit


def bake(sp, mdl, order):
    """swrSpline_ForEachSample (step 10) with BakeSampleTrackMesh (0x47ea20): a vertical ray
    from the spline at every sample finds the mesh under it; a mesh that shows up in two
    traces (main line and a branch) is ambiguous and never rebinds the cursor."""
    grid = Grid(mdl.bake)
    table = [-1] * (sp.ids * SAMPLES_PER_SEGMENT)
    sample = {}
    ambiguous = set()
    inv = f32(1.0 / SAMPLES_PER_SEGMENT)
    for n0, node in enumerate(sp.nodes):
        bf = 0
        for i, n1 in enumerate(node["next"]):
            bf = (bf & ~1) | (1 if i else 0)
            cur = Cursor(sp, n0, n1, bf)
            cp = cur.cp()
            t, k = 0.0, 0
            while True:
                o = cur.pos(t)
                mesh = grid.ray(o, False, 5000.0)
                if mesh is None:
                    mesh = grid.ray(o, True, 5000.0)
                idx = cp * SAMPLES_PER_SEGMENT + k
                table[idx] = -1 if mesh is None else mesh
                if mesh is not None:
                    s = sample.get(mesh, 0)
                    if s == 0:
                        sample[mesh] = idx
                    elif order[cp] != order[s // SAMPLES_PER_SEGMENT]:
                        ambiguous.add(mesh)
                t = f32(t + inv)
                k += 1
                if t >= 1.0:
                    break
    return table, sample, ambiguous


def load_model(mb, mid):
    mask, model, nxt = struct.unpack_from(">III", mb, 4 + 8 * mid)
    return mb[model:nxt]


def load_spline(sb, sid):
    a, b = struct.unpack_from(">II", sb, 4 + 4 * sid)
    return Spline(sb[a:b])


def main_loop(sp):
    loop, i = [], 0
    while i not in loop and sp.nodes[i]["next"]:
        loop.append(i)
        i = sp.nodes[i]["next"][0]
    pts = [{"pos": godot(*sp.nodes[j]["pos"]), "up": godot(*(x * 3.6 for x in sp.nodes[j]["rot"])),
            "h1": godot(*sp.nodes[j]["h1"]), "h2": godot(*sp.nodes[j]["h2"])} for j in loop]
    return pts, i == 0


def convert(index, mb, sb, info):
    model_id, spline_id, ptn, planet = info[index][:4]
    all_mask = ((0x10 << ptn) if ptn < 3 else 0x10) | 2
    data = load_model(mb, model_id)
    mdl = Model(data, all_mask)
    roots, o = [], 4
    while mdl.u32(o) != 0xFFFFFFFF:
        r = mdl.u32(o)
        if r and r < len(data) and r not in roots:
            roots.append(r)
        o += 4
    mdl.load_anims()
    mdl.scan_triggers(roots)
    mdl.walk_collision(roots[0], IDENTITY, (), False, False)
    mdl.walk_collision(roots[0], IDENTITY, (), False, True)
    for r in roots:
        mdl.walk_visual(r, IDENTITY, ())
    seen_loc = set()
    for r in roots:
        mdl.walk_trigger_locators(r, IDENTITY, -1, seen_loc)

    sp = load_spline(sb, spline_id)
    px, py, order, length = build_progress(sp)
    table, sample, ambiguous = bake(sp, mdl, order)

    out = DATA / "tracks" / ("%02d" % index)
    out.mkdir(parents=True, exist_ok=True)
    coll_groups, start = [], 0
    with open(out / "collision.bin", "wb") as f, open(out / "collmesh.bin", "wb") as fm:
        for (cond, slow, obj), tris in sorted(mdl.coll.items()):
            for tri, mi in tris:
                for p in tri:
                    f.write(struct.pack("<3f", *godot(*p)))
                fm.write(struct.pack("<H", mi))
            coll_groups.append({"zone": list(cond), "slow": slow, "obj": obj, "start": start, "count": len(tris)})
            start += len(tris)
    n_coll = start
    groups, start = [], 0
    with open(out / "visual.bin", "wb") as f:
        for (cond, key, obj, sky), verts in sorted(mdl.groups.items()):
            verts = [v for v in verts if v is not None]
            verts = verts[:len(verts) - len(verts) % 3]
            if not verts:
                continue
            for p, rgba, uv, n in verts:
                ln = math.sqrt(sum(c * c for c in n)) or 1.0
                f.write(struct.pack("<3f4B2f3bx", *p, *rgba, *uv, *(round(c / ln * 127) for c in n)))
            groups.append({"material": key, "zone": list(cond), "obj": obj, "start": start, "count": len(verts)})
            if sky:     # drawn in the order the walk met it, behind everything
                groups[-1]["sky"] = mdl.sky_order[key]
            start += len(verts)
    meshes = [None] * len(mdl.meshes)
    for mesh, mi in mdl.meshes.items():
        b = mdl.behaviour(mesh)
        if mi in ambiguous:
            b = [AMBIGUOUS, 0, 0, 0, 0] if b is None else [b[0] | AMBIGUOUS] + b[1:]
        meshes[mi] = {"b": b, "s": sample.get(mi, 0), "o": mdl.mesh_obj.get(mi, -1)}
        if mesh in mdl.mesh_trig:
            meshes[mi]["t"] = mdl.descs.index(mdl.mesh_trig[mesh])
    nodes = [{"pos": pod_units(*n["pos"]), "h1": pod_units(*n["h1"]), "h2": pod_units(*n["h2"]),
              "next": n["next"], "prev": n["prev"], "set": n["set"]} for n in sp.nodes]
    loop, closed = main_loop(sp)
    (out / "track.json").write_text(json.dumps({
        "name": "track %02d" % index, "model": model_id, "spline": spline_id,
        "planet": planet, "planet_track": ptn, "mask": all_mask,
        "closed": closed, "groups": groups, "coll_groups": coll_groups, "meshes": meshes,
        "nodes": nodes, "ids": sp.ids, "track_length": length,
        "progress": [[px[i], py[i]] for i in range(sp.ids)], "order": order,
        "samples": table, "spline_points": loop, "objects": mdl.objects, "mats": mdl.mm.mats,
        "triggers": mdl.triggers(), "light_streaks": [godot(*p) for p in light_streaks(data)]}))
    hits = sum(1 for x in table if x >= 0)
    print("%02d %-24s mask %02x coll %6d tris in %2d groups (%d slow), vis %6d tris in %3d groups, "
          "meshes %d (%d ambiguous), spline %d/%d, samples %d/%d, length %.0f, traces %d, objects %d/%d" % (
              index, "track %02d" % index, all_mask, n_coll, len(coll_groups),
              sum(1 for g in coll_groups if g["slow"]), start // 3, len(groups), len(meshes), len(ambiguous),
              sp.count, sp.ids, hits, sp.ids * SAMPLES_PER_SEGMENT, length, max(order) + 1,
              len(mdl.objects), len(mdl.anims)))
    bad = [i for i in range(sp.ids) if px[i] < 0]
    if bad:
        print("   ids without progress:", bad)


def main():
    import exe_compat
    resolved = exe_compat.resolve_source(pathlib.Path(sys.argv[1]))
    if not resolved["supported"]:
        raise SystemExit(f"Unsupported game directory: {sys.argv[1]} ({resolved})")
    game = pathlib.Path(resolved["path"])
    lev = exe_compat.child_icase(exe_compat.child_icase(game, "data"), "lev01")
    mb = exe_compat.child_icase(lev, "out_modelblock.bin").read_bytes()
    im.load_textures(exe_compat.child_icase(lev, "out_textureblock.bin").read_bytes())
    sb = exe_compat.child_icase(lev, "out_splineblock.bin").read_bytes()
    pe = pefile.PE(resolved["exe"], fast_load=True)
    off = pe.get_offset_from_rva(0x4bfee8 - pe.OPTIONAL_HEADER.ImageBase)
    info = [struct.unpack_from("<iiBBBB", pe.__data__, off + 12 * i) for i in range(25)]
    which = range(25) if sys.argv[2] == "all" else [int(sys.argv[2])]
    for i in which:
        convert(i, mb, sb, info)


main()
