"""棋牌室：Blender 建模 + 光线追踪烘焙。
blender -b --python room.py -- preview <art> <out.png> [home|seat|front|left|right|back|chair]
blender -b --python room.py -- bake    <art> <out_dir>     （烘焙房间，约十几分钟）
blender -b --python room.py -- table   <art> <out_dir>     （只导出实时打光的牌桌、杯子和木纹贴图）
坐标一律用 App 里的坐标（x 右，y 上，z 朝本家，单位米），建网格时再换成 Blender 的 z 向上。
"""
import bpy, bmesh, sys, os, math, random
from mathutils import Vector, Matrix
import numpy as np

mode, ART, OUT, *rest = sys.argv[sys.argv.index("--") + 1:]
random.seed(7)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
TOP, FELT, OUTER = 0.76, 0.43, 0.485
pi = math.pi
B = lambda p: Vector((p[0], -p[2], p[1]))

# ───────────────────────── 材质 ─────────────────────────
MATS = {}
def lin(c): return tuple((x / 12.92 if x <= .04045 else ((x + .055) / 1.055) ** 2.4) for x in c) + (1,)

def mat(name, color=(.8, .8, .8), rough=.6, kind=None, emit=0, metal=0, cls=None, **k):
    """cls：导出时按光泽度分组，App 按它给反光。"""
    if name in MATS: return MATS[name]
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; N = nt.nodes; L = nt.links
    b = next(n for n in N if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = lin(color); b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = lin(color); b.inputs["Emission Strength"].default_value = emit
    m["cls"] = cls or ("r90" if rough > .75 else "r60" if rough > .45 else "r30")
    MATS[name] = m
    tc = N.new("ShaderNodeTexCoord")
    def node(t, **kw):
        n = N.new(t)
        for a, v in kw.items(): setattr(n, a, v)
        return n
    def mapping(scale, rot=(0, 0, 0)):
        mp = node("ShaderNodeMapping"); mp.inputs["Scale"].default_value = scale; mp.inputs["Rotation"].default_value = rot
        L.new(tc.outputs["Object"], mp.inputs["Vector"]); return mp.outputs["Vector"]
    def ramp(fac, stops):
        r = node("ShaderNodeValToRGB"); e = r.color_ramp.elements
        while len(e) < len(stops): e.new(.5)
        for el, (p, c) in zip(e, stops): el.position = p; el.color = lin(c)
        L.new(fac, r.inputs[0]); return r.outputs[0]
    def noise(vec, scale, detail=6, rough=.55, dist=0):
        n = node("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough; n.inputs["Distortion"].default_value = dist
        L.new(vec, n.inputs["Vector"]); return n.outputs[0]
    def bump(h, strength, dist=.002):
        n = node("ShaderNodeBump"); n.inputs["Strength"].default_value = strength; n.inputs["Distance"].default_value = dist
        L.new(h, n.inputs["Height"]); L.new(n.outputs[0], b.inputs["Normal"])
    def mix(fac, a, c, blend="MIX"):
        n = node("ShaderNodeMix", data_type="RGBA", blend_type=blend)
        if isinstance(fac, (int, float)): n.inputs[0].default_value = fac
        else: L.new(fac, n.inputs[0])
        for s, v in ((6, a), (7, c)):
            if isinstance(v, tuple): n.inputs[s].default_value = lin(v)
            else: L.new(v, n.inputs[s])
        return n.outputs[2]
    base = b.inputs["Base Color"]
    s = lambda f: tuple(max(0, min(1, x * f)) for x in color)
    if kind == "wood":                       # grain 沿 axis 方向
        ax = k.get("axis", "x"); sc = {"x": (1.2, 16, 16), "y": (16, 1.2, 16), "z": (16, 16, 1.2)}[ax]
        v = mapping(sc)
        g = noise(v, 1.5, 9, .62, 1.1); fine = noise(mapping(tuple(q * 7 for q in sc)), 2.2, 4)
        c = ramp(g, [(.30, s(.52)), (.46, s(.92)), (.56, s(1.12)), (.72, s(.70))])
        L.new(mix(.35, c, ramp(fine, [(.35, s(.55)), (.65, s(1.1))])), base); bump(fine, .12)
    elif kind == "planks":
        br = node("ShaderNodeTexBrick", offset=.37, squash=1)
        for nme, v in (("Scale", 1), ("Mortar Size", .0016), ("Mortar Smooth", .3), ("Bias", 0), ("Brick Width", 1.25), ("Row Height", .155)):
            br.inputs[nme].default_value = v
        br.inputs["Color1"].default_value = (0, 0, 0, 1); br.inputs["Color2"].default_value = (1, 1, 1, 1); br.inputs["Mortar"].default_value = (.5, .5, .5, 1)
        L.new(mapping((1, 1, 1)), br.inputs["Vector"])
        # 每块板子用自己的随机值把木纹错开
        add = node("ShaderNodeVectorMath", operation="ADD"); L.new(mapping((1.1, 13, 1)), add.inputs[0])
        mul = node("ShaderNodeVectorMath", operation="SCALE"); L.new(br.outputs["Color"], mul.inputs[0]); mul.inputs["Scale"].default_value = 37
        L.new(mul.outputs[0], add.inputs[1])
        g = noise(add.outputs[0], 1.7, 9, .62, 1.3)
        c = ramp(g, [(.30, s(.60)), (.46, s(.95)), (.58, s(1.12)), (.74, s(.72))])
        tone = ramp(br.outputs["Color"], [(0, (.74, .72, .70)), (1, (1, 1, 1))])
        c = mix(1.0, c, tone, "MULTIPLY"); c = mix(br.outputs["Fac"], c, s(.22))
        L.new(c, base); bump(br.outputs["Fac"], .25)
    elif kind == "marble":                   # 灰色大理石：斜向流纹 + 细白筋；tiles=地砖缝
        flow = mapping((.20, 1.05, 1.05), (0, 0, .62)); br_ = None
        if k.get("tiles"):
            br_ = node("ShaderNodeTexBrick", offset=.5)
            for nme, v in (("Scale", 1), ("Mortar Size", .0011), ("Mortar Smooth", .2), ("Bias", 0), ("Brick Width", 1.5), ("Row Height", .75)): br_.inputs[nme].default_value = v
            br_.inputs["Color1"].default_value = (0, 0, 0, 1); br_.inputs["Color2"].default_value = (1, 1, 1, 1); br_.inputs["Mortar"].default_value = (.5, .5, .5, 1); L.new(mapping((1, 1, 1)), br_.inputs["Vector"])
            add = node("ShaderNodeVectorMath", operation="ADD"); L.new(flow, add.inputs[0]); mul = node("ShaderNodeVectorMath", operation="SCALE"); L.new(br_.outputs["Color"], mul.inputs[0]); mul.inputs["Scale"].default_value = 11; L.new(mul.outputs[0], add.inputs[1]); flow = add.outputs[0]
        g1 = noise(flow, 1.6, 10, .62, 1.6); g2 = noise(flow, 4.5, 8, .6, 2.4)
        c = ramp(g1, [(.28, s(.70)), (.45, s(.95)), (.58, s(1.08)), (.75, s(.84))]); c = mix(.35, c, ramp(g2, [(.3, s(.72)), (.7, s(1.15))]))
        v_ = k.get("vein", 1); line = ramp(g2, [(.485, (0, 0, 0)), (.5, (v_, v_, v_)), (.515, (0, 0, 0))]); c = mix(line, c, s(1.38) if color[0] < .8 else s(.72))
        if br_: c = mix(br_.outputs["Fac"], c, s(.55))
        L.new(c, base)
    elif kind == "wallpaper":                # 细竖纹 + 淡淡的团花
        w = node("ShaderNodeTexWave", wave_type="BANDS", bands_direction="DIAGONAL"); w.inputs["Scale"].default_value = 9; w.inputs["Distortion"].default_value = 0
        sep = node("ShaderNodeSeparateXYZ"); L.new(tc.outputs["Object"], sep.inputs[0])
        sm = node("ShaderNodeMath", operation="ADD"); L.new(sep.outputs[0], sm.inputs[0]); L.new(sep.outputs[1], sm.inputs[1])
        cb = node("ShaderNodeCombineXYZ"); L.new(sm.outputs[0], cb.inputs[0]); L.new(sep.outputs[2], cb.inputs[1])
        w.bands_direction = "X"; w.inputs["Scale"].default_value = 10; L.new(cb.outputs[0], w.inputs["Vector"])
        stripe = ramp(w.outputs["Fac"], [(.42, s(.955)), (.58, s(1.0))])
        vo = node("ShaderNodeTexVoronoi", feature="F1", voronoi_dimensions="2D"); vo.inputs["Scale"].default_value = 5.2; vo.inputs["Randomness"].default_value = 0
        L.new(cb.outputs[0], vo.inputs["Vector"])
        petal = node("ShaderNodeTexWave", wave_type="RINGS", rings_direction="SPHERICAL"); petal.inputs["Scale"].default_value = 3.2; L.new(vo.outputs["Distance"], petal.inputs["Vector"])
        flower = ramp(vo.outputs["Distance"], [(.06, (.955, .94, .91)), (.15, (1, 1, 1)), (.22, (.965, .955, .93)), (.30, (1, 1, 1))])
        c = mix(1.0, stripe, flower, "MULTIPLY")
        c = mix(1.0, c, ramp(noise(tc.outputs["Object"], 1.3, 5), [(.3, (.94, .93, .91)), (.7, (1, 1, 1))]), "MULTIPLY")
        L.new(c, base); bump(noise(tc.outputs["Object"], 260, 2), .12)
    elif kind in ("plaster", "fabric", "leather", "clay"):
        sc, lo = {"plaster": (3, .985), "fabric": (420, .74), "leather": (9, .78), "clay": (14, .72)}[kind]
        L.new(ramp(noise(tc.outputs["Object"], sc, 6), [(.3, s(lo)), (.7, s(1.06))]), base)
        bump(noise(tc.outputs["Object"], {"plaster": 180, "fabric": 500, "leather": 240, "clay": 60}[kind], 3), .25)
    elif kind == "leaf":
        L.new(ramp(noise(tc.outputs["Object"], 7, 4), [(.3, s(.62)), (.6, s(1)), (.8, (.36, .50, .16))]), base)
        b.inputs["Transmission Weight"].default_value = 0
    elif kind == "image":
        t = node("ShaderNodeTexImage"); t.image = bpy.data.images.load(os.path.join(ART, k["file"]), check_existing=True)
        uv = node("ShaderNodeUVMap", uv_map="img"); L.new(uv.outputs[0], t.inputs[0]); L.new(t.outputs[0], base)
    elif kind == "sheer":                    # 透光纱帘：褶皱处深浅不同
        g = node("ShaderNodeNewGeometry"); sp = node("ShaderNodeSeparateXYZ"); L.new(g.outputs["Normal"], sp.inputs[0])
        a = node("ShaderNodeMath", operation="ABSOLUTE"); L.new(sp.outputs[0], a.inputs[0])
        sepp = node("ShaderNodeSeparateXYZ"); L.new(tc.outputs["Object"], sepp.inputs[0])
        hgt = node("ShaderNodeMapRange"); L.new(sepp.outputs[2], hgt.inputs[0]); hgt.inputs[1].default_value = .9; hgt.inputs[2].default_value = 2.3; hgt.inputs[3].default_value = .72; hgt.inputs[4].default_value = 1.0
        c = ramp(a.outputs[0], [(.25, s(.50)), (1, s(1))])
        L.new(c, b.inputs["Emission Color"]); mm = node("ShaderNodeMath", operation="MULTIPLY"); L.new(hgt.outputs[0], mm.inputs[0]); mm.inputs[1].default_value = emit
        L.new(mm.outputs[0], b.inputs["Emission Strength"])
    return m

# ───────────────────────── 网格 ─────────────────────────
GROUPS = {}
def emit_mesh(group, verts, faces, m, uvs=None, smooth=False, bevel=0, xf=None, segs=3, keep=False):
    me = bpy.data.meshes.new(group); bm = bmesh.new()
    xf = xf or Matrix.Identity(4)
    vs = [bm.verts.new(B(xf @ Vector(v))) for v in verts]
    uvl = bm.loops.layers.uv.new("img")
    for fi, f in enumerate(faces):
        try: fc = bm.faces.new([vs[i] for i in f])
        except ValueError: continue
        fc.smooth = smooth
        if uvs:
            for lp, i in zip(fc.loops, f): lp[uvl].uv = uvs[i]
    if not uvs and not keep: bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=segs, affect="EDGES", profile=.5)
        for f in bm.faces: f.smooth = True
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(group, me); scene.collection.objects.link(o); me.materials.append(m)
    if bevel:
        md = o.modifiers.new("wn", "WEIGHTED_NORMAL"); md.keep_sharp = False
    GROUPS.setdefault(group, []).append(o); return o

def T(x=0, y=0, z=0, ry=0): return Matrix.Translation((x, y, z)) @ Matrix.Rotation(ry, 4, "Y")

def box(g, w, h, d, at, m, bevel=0, xf=None, tilt=None):
    x, y, z = w / 2, h / 2, d / 2
    v = [(-x, -y, -z), (x, -y, -z), (x, y, -z), (-x, y, -z), (-x, -y, z), (x, -y, z), (x, y, z), (-x, y, z)]
    f = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6), (1, 2, 6, 5), (0, 4, 7, 3)]
    M = (xf or Matrix.Identity(4)) @ Matrix.Translation(at)
    if tilt: M = M @ Matrix.Rotation(tilt[0], 4, tilt[1])
    return emit_mesh(g, v, f, m, bevel=min(bevel, min(w, h, d) * .48), xf=M)

def lathe(g, prof, at, m, seg=40, xf=None, ribs=0, ribd=0, smooth=True, cap=True):
    v, f = [], []
    for r, y in prof:
        for s in range(seg):
            a = 2 * pi * s / seg; rr = r * (1 - ribd * (1 - abs(math.cos(a * ribs / 2)))) if ribs else r
            v.append((rr * math.sin(a), y, rr * math.cos(a)))
    n = len(prof)
    for i in range(n - 1):
        for s in range(seg):
            t = (s + 1) % seg; f.append((i * seg + s, i * seg + t, (i + 1) * seg + t, (i + 1) * seg + s))
    if cap and prof[0][0] > 1e-5: f.append(tuple(reversed(range(seg))))
    if cap and prof[-1][0] > 1e-5: f.append(tuple(range((n - 1) * seg, n * seg)))
    o = emit_mesh(g, v, f, m, smooth=smooth, xf=(xf or Matrix.Identity(4)) @ Matrix.Translation(at))
    if smooth: sharp(o, 40)
    return o

def sharp(o, deg):
    bm = bmesh.new(); bm.from_mesh(o.data)
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(deg): e.smooth = False
    bm.to_mesh(o.data); bm.free()

def sweep(g, half, cr, prof, m, xf=None, cap=False):
    """把剖面 [(外扩, 高度)] 沿圆角方框扫一圈。"""
    seg = 8; v, f = [], []; cnt = 4 * (seg + 1)
    for o, y in prof:
        r = max(cr + o, .001); c = half - cr
        for q in range(4):
            for s in range(seg + 1):
                a = q * pi / 2 + s / seg * pi / 2; sx = [1, -1, -1, 1][q]; sz = [1, 1, -1, -1][q]
                v.append((sx * c + r * math.cos(a), y, sz * c + r * math.sin(a)))
    for i in range(len(prof) - 1):
        for s in range(cnt):
            t = (s + 1) % cnt; f.append((i * cnt + s, i * cnt + t, (i + 1) * cnt + t, (i + 1) * cnt + s))
    if cap: f += [tuple(range((len(prof) - 1) * cnt, len(prof) * cnt)), tuple(range(cnt))]
    o = emit_mesh(g, v, f, m, smooth=True, xf=xf); sharp(o, 35); return o

def picture(g, w, h, at, m, xf=None):
    x, y = w / 2, h / 2
    return emit_mesh(g, [(-x, -y, 0), (x, -y, 0), (x, y, 0), (-x, y, 0)], [(0, 1, 2, 3)], m,
                     uvs=[(0, 0), (1, 0), (1, 1), (0, 1)], xf=(xf or Matrix.Identity(4)) @ Matrix.Translation(at))

def curtain(g, w, h, at, m, folds, depth, xf=None, seed=0):
    r = random.Random(seed); nx, ny = folds * 14, 12; v, f = [], []; ph = [r.random() * 6 for _ in range(4)]
    for j in range(ny + 1):
        t = j / ny
        for i in range(nx + 1):
            u = i / nx; a = u * folds * 2 * pi + .5 * math.sin(u * 9 + ph[0])
            z = depth * math.sin(a) * (1 + .25 * math.sin(u * 13 + ph[1])) + .012 * math.sin(a * .5 + t * 3 + ph[2]) * t
            v.append(((u - .5) * w * (1 + .02 * t), h / 2 - t * h, z))
    for j in range(ny):
        for i in range(nx):
            a = j * (nx + 1) + i; f.append((a, a + nx + 1, a + nx + 2, a + 1))
    return emit_mesh(g, v, f, m, smooth=True, keep=True, xf=(xf or Matrix.Identity(4)) @ Matrix.Translation(at))

def leaf(g, base, yaw, pitch, length, width, m, droop=.9):
    n = 7; v, f = [], []; p = Vector((0, 0, 0)); ang = pitch
    for i in range(n + 1):
        t = i / n; hw = width * math.sin(pi * min(1, t * .93 + .05)) ** .75 * (1 if t < .98 else .05)
        for s in (-1, 0, 1): v.append((s * hw, p.y + abs(s) * hw * .28, p.z))
        p = p + Vector((0, math.sin(ang), math.cos(ang))) * (length / n); ang -= droop / n
    for i in range(n):
        for s in (0, 1): a = i * 3 + s; f.append((a + 3, a + 4, a + 1, a))
    return emit_mesh(g, v, f, m, smooth=True, keep=True, xf=Matrix.Translation(base) @ Matrix.Rotation(yaw, 4, "Y"))

# ───────────────────────── 用到的材质（照参考照片：灰墙、浅木、灰大理石、深灰+砖红皮椅） ─────────────────────────
oak = mat("oak", (.80, .665, .50), .5, "wood", axis="z"); oakH = mat("oakH", (.80, .655, .475), .5, "wood", axis="x"); oakZ = mat("oakZ", (.80, .655, .475), .5, "wood", axis="y")
white = mat("white", (.90, .90, .89), .4); plast = mat("plast", (.93, .93, .93), .35); black = mat("black", (.035, .035, .04), .28)
lacq = mat("lacq", (.055, .06, .075), .30); porc = mat("porc", (.93, .93, .91), .2); redcloth = mat("redcloth", (.62, .04, .07), .9, "fabric")
brass = mat("brass", (.80, .60, .28), .3, metal=1, cls="brass"); steel = mat("steel", (.74, .74, .75), .25, metal=1, cls="steel"); bronze = mat("bronze", (.46, .33, .24), .3, metal=1, cls="bronze")
greyL = mat("greyL", (.285, .305, .335), .42, "leather"); rust = mat("rust", (.50, .225, .155), .45, "leather"); brownL = mat("brownL", (.43, .245, .165), .42, "leather"); blackL = mat("blackL", (.06, .06, .065), .4, "leather")
ledW = mat("ledW", (1, .86, .62), emit=5); ledN = mat("ledN", (1, .955, .89), emit=7); marbleT = mat("marbleT", (.86, .86, .86), .18, "marble", tiles=False, vein=.55)
wallG = mat("wallG", (.70, .71, .725), .92, "plaster"); ceil = mat("ceiling", (.93, .93, .92), .95)
X0, X1, Z0, Z1, H = -2.75, 5.3, -2.35, 2.35, 2.72
XM = (X0 + X1) / 2

def wall(x0, y0, x1, y1, xf, m, g="shell", z=0): return emit_mesh(g, [(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], [(0, 1, 2, 3)], m, uvs=[(0, 0), (1, 0), (1, 1), (0, 1)], xf=xf)
BACK, FRONT = T(0, 0, Z0), T(0, 0, Z1, pi)                # 局部 x 向右、z 朝屋里
LEFT, RIGHT = T(X0, 0, 0, pi / 2), T(X1, 0, 0, -pi / 2)

emit_mesh("floor", [(X0, 0, Z1), (X1, 0, Z1), (X1, 0, Z0), (X0, 0, Z0)], [(0, 1, 2, 3)], mat("floor", (.64, .62, .60), .12, "marble", tiles=True, vein=.45), uvs=[(0, 0), (1, 0), (1, 1), (0, 1)])
wall(X0, 0, X1, H, BACK, wallG); wall(-X1, 0, -X0, H, FRONT, wallG); wall(-Z1, 0, -Z0, H, RIGHT, wallG)
W0, W1, WY0, WY1 = -1.45, 1.45, .95, 2.42               # 窗洞（左墙）：局部 x = -世界 z
for a in ((-Z1, 0, W0, H), (W1, 0, -Z0, H), (W0, 0, W1, WY0), (W0, WY1, W1, H)): wall(*a, LEFT, wallG)

# 吊顶：四周低、中间抬高，古铜色收边，灯槽洗亮
TX0, TX1, TZ, TH = -2.05, 4.35, 1.72, 2.93
sg = 10; rad = .30
ring = []
for q, (cx, cz) in enumerate(((TX1 - rad, TZ - rad), (TX0 + rad, TZ - rad), (TX0 + rad, -TZ + rad), (TX1 - rad, -TZ + rad))):
    for s in range(sg + 1): a = q * pi / 2 + s / sg * pi / 2; ring.append((cx + rad * math.cos(a), cz + rad * math.sin(a)))
def grow(d): return [(x + d * (1 if x > (TX0 + TX1) / 2 else -1) * (1 if abs(x - (TX0 + TX1) / 2) > (TX1 - TX0) / 2 - rad else 0), z + d * (1 if z > 0 else -1) * (1 if abs(z) > TZ - rad else 0)) for x, z in ring]
n = len(ring)
def band(pts0, y0, pts1, y1, m, g="shell"): emit_mesh(g, [(x, y0, z) for x, z in pts0] + [(x, y1, z) for x, z in pts1], [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)], m, keep=True)
def band2(pts0, y0, pts1, y1, m, g="shell"): emit_mesh(g, [(x, y0, z) for x, z in pts0] + [(x, y1, z) for x, z in pts1], [(n + i, n + (i + 1) % n, (i + 1) % n, i) for i in range(n)], m, keep=True)
# 低吊顶（带洞）：用一圈四边形从洞边连到墙边
outer_ = []
for x, z in ring:
    t = min(((X1 if x > XM else X0) - XM) / (x - XM) if abs(x - XM) > 1e-6 else 9e9, ((Z1 if z > 0 else Z0)) / z if abs(z) > 1e-6 else 9e9); outer_.append((XM + (x - XM) * t, z * t))
corner = [(X1, Z1), (X0, Z1), (X0, Z0), (X1, Z0)]
vs = [(x, H, z) for x, z in ring] + [(x, H, z) for x, z in outer_]; fs = []
for i in range(n):
    j = (i + 1) % n; a, b_ = outer_[i], outer_[j]
    f = [i, j, n + j, n + i]
    if abs(a[0] - b_[0]) > 1e-4 and abs(a[1] - b_[1]) > 1e-4:
        c_ = min(corner, key=lambda c: (c[0] - (a[0] + b_[0]) / 2) ** 2 + (c[1] - (a[1] + b_[1]) / 2) ** 2); vs.append((c_[0], H, c_[1])); f = [i, j, n + j, len(vs) - 1, n + i]
    fs.append(tuple(f))
lo = emit_mesh("shell", vs, fs, ceil, keep=True)
def face_dir(o, want):                                    # 让平面朝指定方向（烘焙只看正面）
    bm = bmesh.new(); bm.from_mesh(o.data); bm.normal_update(); w_ = B(want)
    for f in bm.faces:
        if f.normal.dot(w_) < 0: f.normal_flip()
    bm.to_mesh(o.data); bm.free()
face_dir(lo, (0, -1, 0))
big = grow(.16); up = emit_mesh("shell", [(x, TH, z) for x, z in big], [tuple(range(n))], ceil, keep=True); face_dir(up, (0, -1, 0))
def inward(o, cx=(TX0 + TX1) / 2):
    bm = bmesh.new(); bm.from_mesh(o.data); bm.normal_update()
    for f in bm.faces:
        c = f.calc_center_median(); v = Vector((max(TX0 + rad, min(TX1 - rad, c.x)) - c.x, max(-TZ + rad, min(TZ - rad, c.y)) - c.y, 0))
        if f.normal.dot(v) < 0: f.normal_flip()
    bm.to_mesh(o.data); bm.free()
band(big, H + .06, big, TH, ceil); inward(GROUPS["shell"][-1])
band(ring, H - .035, ring, H + .045, bronze, "props"); inward(GROUPS["props"][-1]); band(ring, H - .035, grow(.02), H - .035, bronze, "props"); face_dir(GROUPS["props"][-1], (0, -1, 0)); band(grow(.02), H - .035, grow(.02), H, bronze, "props")
band(ring, H + .045, grow(.15), H + .045, ceil); face_dir(GROUPS["shell"][-1], (0, 1, 0))
band(grow(.07), H + .052, grow(.11), H + .052, ledN); face_dir(GROUPS["shell"][-1], (0, 1, 0))

# 大圆灯（牌桌正上方）+ 一圈筒灯 + 烟感、喷淋
lathe("shell", [(0, TH - .010), (.50, TH - .010)], (0, 0, 0), mat("moonlamp", (1, .985, .95), emit=6), 72, cap=False); face_dir(GROUPS["shell"][-1], (0, -1, 0))
lathe("shell", [(.50, TH - .010), (.50, TH - .03), (.525, TH - .03), (.525, TH)], (0, 0, 0), lacq, 72, cap=False)
downs = [(-1.35, -1.1), (-1.35, 1.1), (1.35, -1.1), (1.35, 1.1), (3.1, -1.1), (3.1, 1.1)]
for x, z in downs:
    lathe("shell", [(.062, TH), (.066, TH - .006), (.050, TH - .008), (.048, TH - .001)], (x, 0, z), white, 36, cap=False); lathe("shell", [(0, TH - .003), (.048, TH - .003)], (x, 0, z), ledN, 28, cap=False); face_dir(GROUPS["shell"][-1], (0, -1, 0))
for x, z in ((2.1, 0), (-1.75, 0)): lathe("shell", [(.055, TH), (.055, TH - .018), (.045, TH - .034), (0, TH - .036)], (x, 0, z), plast, 32)
lathe("shell", [(.012, TH), (.012, TH - .03), (.022, TH - .034), (.022, TH - .038), (0, TH - .038)], (2.1, 0, .75), steel, 20)
box("shell", .34, .012, .34, (3.9, TH - .006, 0), plast, .004)
for i in range(6): box("shell", .30, .006, .012, (3.9, TH - .014, -.125 + i * .05), white, .002)

# 对面墙：竹子月亮背景（四周暗藏灯带）+ 两侧木格栅
box("shell", 2.62, 2.46, .03, (0, 1.36, .045), mat("muralback", (.86, .85, .845), .9), .004, BACK)
picture("shell", 2.60, 2.364, (0, 1.36, .0615), mat("bamboo", kind="image", file="bamboo.png", rough=.9), BACK)
for x in (-1.325, 1.325): box("shell", .012, 2.46, .012, (x, 1.36, .035), ledW, 0, BACK)
box("shell", 2.62, .012, .012, (0, 2.602, .035), ledW, 0, BACK)
def lattice(X, x, w, h_, y0, nx, ny):
    wall(x - w / 2, y0, x + w / 2, y0 + h_, X, mat("celadon", (.33, .43, .395), .85, "fabric"), z=.012)
    for s in (-1, 1): box("shell", .055, h_, .06, (x + s * (w / 2 - .0275), y0 + h_ / 2, .045), oak, .004, X)
    for y in (y0 + .0275, y0 + h_ - .0275): box("shell", w, .055, .06, (x, y, .045), oakH, .004, X)
    iw, ih = w - .11, h_ - .11
    for i in range(1, nx): box("shell", .016, ih, .026, (x - iw / 2 + iw * i / nx, y0 + h_ / 2, .050), oak, .002, X)
    for j in range(1, ny): box("shell", iw, .016, .022, (x, y0 + .055 + ih * j / ny, .046), oakH, .002, X)
lattice(BACK, -1.80, .80, 2.62, .05, 7, 24); lattice(BACK, 1.80, .80, 2.62, .05, 7, 24)

# 浅木护墙板 + 顶上暖灯带
def wains(X, x0, x1, hh=.92, led=True, hmat=oakH):
    w = x1 - x0; cx = (x0 + x1) / 2; k = max(1, round(w / .62))
    for i in range(k): box("shell", w / k - .006, hh - .07, .018, (x0 + (i + .5) * w / k, .07 + (hh - .07) / 2, .012), oak, .003, X)
    box("shell", w, .07, .022, (cx, .035, .012), lacq, .002, X); box("shell", w, .028, .050, (cx, hh + .014, .026), hmat, .005, X)
    if led: box("shell", w - .04, .008, .010, (cx, hh + .034, .012), ledW, 0, X)
wains(LEFT, -Z1, -Z0, .90, False, oakZ); wains(FRONT, -X1 + 1.55, -X0); wains(BACK, 2.22, X1); wains(RIGHT, -Z1, -Z0, .92, True, oakZ)

# 窗：黑色铝框三扇，窗外居民楼；藏青窗帘
picture("props", 3.3, 1.86, (0, 1.68, -.25), mat("outside", kind="image", file="outside.png", rough=1), LEFT)
OUT_MAT = MATS["outside"]; nt_ = OUT_MAT.node_tree; bb = next(q for q in nt_.nodes if q.type == "BSDF_PRINCIPLED"); tx = next(q for q in nt_.nodes if q.type == "TEX_IMAGE")
nt_.links.new(tx.outputs[0], bb.inputs["Emission Color"]); bb.inputs["Emission Strength"].default_value = 1.35; bb.inputs["Base Color"].default_value = (0, 0, 0, 1)
for l in list(bb.inputs["Base Color"].links): nt_.links.remove(l)
for x in (W0, -.48, .48, W1): box("props", .055, WY1 - WY0, .07, (x, (WY0 + WY1) / 2, .0), black, .005, LEFT)
for y in (WY0, WY0 + .98, WY1): box("props", W1 - W0, .05, .07, (0, y, 0), black, .005, LEFT)
for x in (W0, W1): box("shell", .02, WY1 - WY0, .25, (x, (WY0 + WY1) / 2, -.125), white, 0, LEFT)
box("shell", W1 - W0 + .1, .03, .22, (0, WY0 - .01, -.02), white, .006, LEFT)
navy = mat("navy", (.045, .105, .27), .9, "fabric")
for sx in (-1, 1): curtain("props", .74, 2.50, (sx * 1.66, 1.36, .12), navy, 8, .038, LEFT, 5 + sx)
box("props", 4.2, .10, .16, (0, 2.655, .10), white, .006, LEFT)

# 空调、小牌、开关、摄像头、门（本家身后的墙和右墙）
Xa = FRONT @ T(1.55, 2.36, 0)
box("props", .92, .30, .21, (0, 0, .105), plast, .045, Xa); box("props", .80, .035, .02, (0, -.115, .205), black, .004, Xa, (.5, "X")); box("props", .84, .012, .05, (0, -.135, .19), plast, .004, Xa, (.5, "X"))
picture("props", .46, .184, (-1.1, 1.60, .020), mat("wifi", kind="image", file="wifi.png", rough=.4), FRONT); box("props", .49, .214, .018, (-1.1, 1.60, .010), oakH, .004, FRONT)
for x in (-1.62, -1.71): box("props", .084, .084, .010, (x, 1.28, .006), plast, .003, FRONT)
lathe("props", [(.05, 0), (.05, -.03), (.042, -.05), (.03, -.072), (0, -.08)], (X0 + .5, H, Z1 - .45), plast, 32); lathe("props", [(.018, -.070), (.018, -.083), (0, -.084)], (X0 + .5, H, Z1 - .45), black, 20)
XD = FRONT @ T(-X1 + .78, 0, 0)
box("props", .92, 2.12, .045, (0, 1.06, .03), oak, .004, XD); box("props", 1.08, .08, .07, (0, 2.16, .035), oakH, .006, XD)
for x in (-.50, .50): box("props", .08, 2.20, .07, (x, 1.10, .035), oak, .006, XD)
box("props", .03, .62, .03, (-.36, 1.12, .085), black, .006, XD)
picture("props", .62, .62, (0, 1.72, .02), mat("fu", kind="image", file="fu.png", rough=.8), RIGHT); box("props", .68, .68, .018, (0, 1.72, .009), oakH, .004, RIGHT)

# ───────────────────────── 桌椅 ─────────────────────────
def table(X, g0=None):
    g = lambda a: g0 or "rt_" + a
    rim = mat("rtRim", (.55, .52, .50), .35); sh = mat("rtShell", (.045, .045, .052), .25)
    sweep(g("rim"), FELT, .010, [(-.003, TOP - .02), (0, TOP + .006), (.003, TOP + .0115), (.009, TOP + .014), (.046, TOP + .012), (.053, TOP + .008), (.056, TOP + .001)], rim, X)
    sweep(g("shell"), FELT, .010, [(.056, TOP + .001), (.060, TOP - .006), (.061, TOP - .035), (.057, TOP - .042), (.040, TOP - .046), (.040, TOP - .135), (.032, TOP - .145), (-.06, TOP - .147)], sh, X)
    for q in range(4):
        Q = X @ T(ry=q * pi / 2); K = Q @ T(.405, 0, .405)
        sweep(g("shell"), .036, .012, [(-.004, TOP - .12), (0, TOP - .15), (0, .05), (-.006, .012), (-.006, 0)], sh, K, cap=True)
        box(g("shell"), .22, .030, .010, (0, TOP - .088, FELT + .042), sh, .004, Q); box(g("gold"), .030, .006, .006, (.0, TOP - .060, FELT + .043), steel, .002, Q)

def chair(g, X):
    """照片里的棋牌室老板椅：高靠背、深灰皮 + 砖红侧条、黑漆木扶手架。"""
    for s in (-1, 1):
        box(g, .046, .655, .050, (s * .285, .328, -.235), lacq, .008, X, (.045, "X")); box(g, .046, .64, .052, (s * .285, .315, .245), lacq, .008, X, (-.13, "X"))
        box(g, .062, .030, .56, (s * .288, .668, -.005), lacq, .011, X); box(g, .034, .060, .46, (s * .285, .335, .0), lacq, .006, X)
        box(g, .030, .56, .135, (s * .232, .80, .268), rust, .014, X, (.17, "X")); box(g, .026, .070, .44, (s * .247, .435, -.01), rust, .012, X)
    for z in (-.225, .215): box(g, .54, .055, .032, (0, .335, z), lacq, .006, X)
    box(g, .50, .105, .50, (0, .420, -.005), greyL, .040, X); box(g, .46, .050, .45, (0, .482, -.010), greyL, .024, X)
    box(g, .470, .70, .085, (0, .830, .300), greyL, .036, X, (.17, "X"))               # 靠背壳
    for y, h_, d_, z in ((.615, .20, .10, .208), (.800, .20, .085, .232), (.975, .18, .080, .262)): box(g, .425, h_, d_, (0, y, z), greyL, .040, X, (.17, "X"))
    box(g, .445, .155, .125, (0, 1.125, .296), greyL, .055, X, (.20, "X"))             # 头枕

table(T())
emit_mesh("occl", [(-FELT, TOP, FELT), (FELT, TOP, FELT), (FELT, TOP, -FELT), (-FELT, TOP, -FELT)], [(0, 1, 2, 3)], mat("feltM", (.03, .42, .18), .95))
for s in range(4): chair("chairs", T(ry=s * pi / 2) @ T(0, 0, .86))

# 金色双层小圆几（牌桌斜角）：杯子放在这里
def ringt(g, r, y, m, t=.010, X=None): lathe(g, [(r - t, y), (r, y - t * .5), (r + t * .4, y), (r, y + t * .5), (r - t, y)], (0, 0, 0), m, 56, X, cap=False)
glassT = mat("glassT", (.10, .085, .075), .12)
TB = [T(-1.02, 0, -1.00, .3), T(1.02, 0, -1.00, -.5)]
for Q in TB:
    for y in (.16, .575): lathe("furn", [(0, y), (.215, y), (.218, y + .004), (.215, y + .008), (0, y + .008)], (0, 0, 0), glassT, 56, Q); ringt("furn", .222, y + .006, brass, .012, Q)
    ringt("furn", .222, .012, brass, .010, Q); ringt("furn", .222, .64, brass, .008, Q)
    for k in range(4): lathe("furn", [(.007, 0), (.007, .64)], (.222 * math.sin(k * pi / 2), 0, .222 * math.cos(k * pi / 2)), brass, 14, Q)
seedm = mat("seed", (.17, .13, .10), .6); rnd = random.Random(3)
Y = TB[0] @ T(0, .583, 0)
lathe("furn", [(.035, 0), (.04, .004), (.072, .020), (.075, .024), (.071, .024), (.035, .007), (0, .006)], (-.09, 0, .09), porc, 40, Y)
for i in range(70):
    a, r = rnd.random() * 6.3, rnd.random() ** .5 * .048; box("furn", .0105, .0034, .0055, (0, 0, 0), seedm, .0015, Y @ T(-.09 + r * math.cos(a), .012 + (.05 - r) * .25 + rnd.random() * .003, .09 + r * math.sin(a), rnd.random() * 6))
Y = TB[1] @ T(0, .583, 0)
lathe("furn", [(.052, 0), (.058, .004), (.058, .034), (.050, .034), (.048, .012), (0, .010)], (.09, 0, .09), brass, 40, Y)           # 金色烟灰缸
for Q in TB: lathe("furn", [(.03, 0), (.052, .006), (.062, .05), (.055, .09), (.03, .105), (.012, .112), (0, .118)], (.02, .168, 0), porc, 40, Q)

# 四只杯子
def cup(i): return (TB[i // 2] @ T((-.02, .10, .09, -.10)[i], .5832, (-.10, -.02, -.05, -.02)[i]))
K = cup(0)
gl = mat("rtGlass", (.95, .98, .97), .05); tea = mat("rtTea", (.52, .50, .13), .05); tl = mat("rtLeaf", (.15, .22, .06), .6)
lathe("rt_glass", [(0, 0), (.030, 0), (.0325, .004), (.0355, .108), (.0360, .110), (.0345, .110), (.0315, .012), (0, .010)], (0, 0, 0), gl, 48, K)
lathe("rt_tea", [(0, .0105), (.0311, .0125), (.0334, .086), (0, .086)], (0, 0, 0), tea, 48, K); rt = random.Random(8)
for i in range(46):
    a, rr = rt.random() * 6.3, rt.random() ** .5 * .027; leaf("rt_leaf", K @ Vector((rr * math.cos(a), .012 + rt.random() ** 2.5 * .05, rr * math.sin(a))), rt.random() * 6, rt.random() * 1.5, .014 + .008 * rt.random(), .0026, tl, 1.2)
K = cup(1); lathe("rt_porc", [(0, 0), (.030, 0), (.034, .006), (.0365, .03), (.0365, .098), (.038, .100), (.038, .104), (.034, .108), (.018, .115), (.006, .117), (.006, .120), (.010, .126), (.008, .132), (0, .134)], (0, 0, 0), porc, 48, K)
lathe("rt_blue", [(.0367, .072), (.0367, .078)], (0, 0, 0), mat("rtBlue", (.12, .22, .5), .2), 48, K, cap=False)
K = cup(2); lathe("rt_black", [(0, 0), (.034, 0), (.036, .003), (.036, .150), (.034, .156)], (0, 0, 0), black, 48, K); lathe("rt_steel", [(.0345, .155), (.0345, .163)], (0, 0, 0), steel, 48, K, cap=False); lathe("rt_black", [(.0345, .163), (.0345, .196), (.032, .201), (0, .202)], (0, 0, 0), black, 48, K)
K = cup(3); lathe("rt_porc", [(0, 0), (.025, 0), (.026, .003), (.035, .082), (.037, .084), (.0345, .083), (.026, .006), (0, .005)], (0, 0, 0), porc, 44, K); lathe("rt_tea", [(0, .066), (.0328, .066)], (0, 0, 0), tea, 40, K, cap=False)

# ───────────────────────── 右侧休息区：棕皮沙发、红抱枕、大理石茶桌 ─────────────────────────
S = BACK @ T(3.55, 0, .48)
box("furn", 2.30, .20, .74, (0, .22, .02), brownL, .03, S)
for i in range(3):
    x = (i - 1) * .74; box("furn", .73, .17, .62, (x, .385, .06), brownL, .06, S); box("furn", .73, .46, .20, (x, .66, -.22), brownL, .07, S, (.16, "X"))
for x in (-1.12, 1.12): box("furn", .14, .46, .76, (x, .40, .02), brownL, .05, S)
for x, a in ((-.62, .40), (-.22, .46)): box("furn", .40, .40, .13, (x, .66, .02), redcloth, .062, S, (a, "X"))
for x in (-1.0, 1.0):
    for z in (-.28, .30): box("furn", .05, .12, .05, (x, .06, z), black, .006, S)
M = T(3.55, 0, -.98)
box("furn", 1.85, .030, .80, (0, .745, 0), marbleT, .006, M); box("furn", 1.83, .020, .78, (0, .722, 0), lacq, .004, M)
for x in (-.62, .62): box("furn", .10, .70, .56, (x, .36, 0), lacq, .01, M)
lathe("furn", [(.075, 0), (.08, .004), (.08, .045), (.072, .045), (.070, .010), (0, .008)], (-.45, .761, .05), brass, 48, M)
box("furn", .36, .018, .24, (.20, .770, .02), lacq, .006, M)
lathe("furn", [(.028, 0), (.048, .012), (.058, .035), (.050, .062), (.030, .072), (.028, .074), (.014, .082), (.006, .084), (.009, .094), (0, .100)], (.14, .779, .02), mat("zisha", (.40, .20, .13), .5, "clay"), 44, M)
for x, z in ((.25, -.04), (.32, -.04), (.25, .06), (.32, .06)): lathe("furn", [(.013, 0), (.015, .004), (.026, .030), (.0285, .038), (.0262, .038), (.014, .008), (0, .006)], (x, .779, z), porc, 28, M)
def barchair(X):
    for s in (-1, 1):
        for z, a in ((-.19, .07), (.19, -.07)): lathe("furn", [(.016, 0), (.019, .46)], (s * .20, 0, z), black, 16, X)
    box("furn", .46, .085, .46, (0, .47, 0), blackL, .04, X)
    for k in range(7): a = (k - 3) * .30; box("furn", .115, .25, .05, (.235 * math.sin(a) * 1.02, .78, .03 + .215 * math.cos(a)), blackL, .022, X @ Matrix.Identity(4), (a * .55, "Y"))
    for s in (-1, 1): box("furn", .028, .30, .028, (s * .19, .60, .16), black, .008, X)
barchair(T(3.12, 0, -.30, .10)); barchair(T(3.98, 0, -.28, -.12))

# 绿萝柱：心形叶子绕着棕柱往上爬
def heart(g, base, yaw, pitch, L, m, droop):
    v, f = [], []; nl = 8; p = Vector((0, 0, 0)); ang = pitch
    for i in range(nl + 1):
        t = i / nl; hw = L * .46 * (math.sin(pi * min(1, (t + .10) / 1.10) ** .70)) ** .9
        for s in (-1, -.5, 0, .5, 1): v.append((s * hw, p.y - abs(s) * hw * .12 + (.10 * hw if s == 0 else 0) * -1, p.z - (abs(s) * L * .12 if i == 0 else 0)))
        p = p + Vector((0, math.sin(ang), math.cos(ang))) * (L / nl); ang -= droop / nl
    for i in range(nl):
        for s in range(4): a = i * 5 + s; f.append((a + 5, a + 6, a + 1, a))
    return emit_mesh(g, v, f, m, smooth=True, keep=True, xf=Matrix.Translation(base) @ Matrix.Rotation(yaw, 4, "Y"))
def pothos(x, z, h_, sd):
    r = random.Random(sd); lf = mat("leaf", (.10, .33, .085), .32, "leaf"); lf2 = mat("leaf2", (.19, .46, .12), .32, "leaf")
    sweep("furn", .155, .03, [(-.02, 0), (0, .01), (.022, .30), (.022, .33), (.004, .33), (0, .28)], mat("pot", (.88, .87, .85), .3), T(x, 0, z)); lathe("furn", [(0, .285), (.17, .28)], (x, 0, z), mat("soil", (.12, .085, .06), .95, "clay"), 32, cap=False); face_dir(GROUPS["furn"][-1], (0, 1, 0))
    lathe("furn", [(.035, .28), (.035, .28 + h_)], (x, 0, z), mat("stem", (.30, .22, .14), .9, "clay"), 16)
    N_ = int(h_ * 92)
    for i in range(N_):
        t = (i + .5) / N_; a = i * 2.399 + r.random() * .5; y = .34 + t * h_ * 1.02; rr = .05 + .13 * r.random() * (1.15 - t * .5); s_ = .11 + .075 * r.random() * (1.1 - t * .4)
        heart("furn", (x + rr * math.sin(a), y, z + rr * math.cos(a)), a, .35 + t * .5 + r.random() * .4, s_ * 1.25, lf if r.random() < .72 else lf2, 1.0 + r.random() * .9)
pothos(2.02 + .34, Z0 + .42, 1.25, 4); pothos(X0 + .42, Z0 + .40, 1.05, 11); pothos(X1 - .45, Z1 - .5, 1.1, 21)

# ───────────────────────── 灯光 ─────────────────────────
def area(name, at, target, size, power, kelvin, shape="DISK", sy=None):
    l = bpy.data.lights.new(name, "AREA"); l.shape = shape; l.size = size
    if sy: l.size_y = sy
    l.energy = power; l.color = {3000: (1, .72, .46), 4000: (1, .88, .76), 4500: (1, .92, .83), 5000: (1, .95, .90), 7000: (.82, .90, 1)}[kelvin]
    o = bpy.data.objects.new(name, l); scene.collection.objects.link(o); o.location = B(at)
    o.rotation_euler = (B(target) - B(at)).to_track_quat("-Z", "Y").to_euler(); o.visible_camera = False; return o
area("moon", (0, TH - .035, 0), (0, 0, 0), .98, 62, 4500)
for x, z in downs: area("down", (x, TH - .02, z), (x, 0, z), .09, 9, 4500)
area("window", (X0 + .22, 1.68, 0), (0, 1.0, 0), 2.7, 46, 7000, "RECTANGLE", 1.35)
area("muraltop", (0, 2.58, Z0 + .10), (0, 0, Z0 + .07), 2.5, 7, 3000, "RECTANGLE", .03)
w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0, 0, 0, 1)

# ───────────────────────── 渲染设置 ─────────────────────────
scene.render.engine = "CYCLES"; cy_ = scene.cycles
pr = bpy.context.preferences.addons["cycles"].preferences; pr.compute_device_type = "METAL"; pr.get_devices()
for dv in pr.devices: dv.use = dv.type == "METAL"
cy_.device = "GPU"; cy_.max_bounces = 10; cy_.diffuse_bounces = 7; cy_.sample_clamp_indirect = 4; cy_.caustics_reflective = False

def camera(eye, at, fov):
    c = bpy.data.cameras.new("c"); o = bpy.data.objects.new("c", c); scene.collection.objects.link(o); scene.camera = o
    o.location = B(eye); o.rotation_euler = (B(at) - B(eye)).to_track_quat("-Z", "Y").to_euler(); c.sensor_fit = "VERTICAL"; c.angle_y = math.radians(fov); c.clip_start = .02; return o

if mode == "preview":
    view = rest[0] if rest else "home"
    eyes = {"home": ((1.5, 1.75, 1.75), (-.3, .85, -.5), 58), "seat": ((0, TOP + .37, .67), (0, TOP - .01, .10), 48), "front": ((0, 1.5, 2.1), (0, 1.25, -2), 60), "left": ((2.1, 1.6, .3), (-2.7, 1.15, -.1), 60),
            "right": ((-2.2, 1.65, 1.4), (4.5, .9, -1.0), 62), "back": ((-.8, 1.6, -2.0), (.6, 1.1, 2.2), 62), "chair": ((1.7, 1.2, 1.6), (.1, .65, .5), 40)}
    camera(*eyes[view]); scene.render.resolution_x, scene.render.resolution_y = 1200, 552
    cy_.samples = 96; cy_.use_denoising = True; scene.view_settings.view_transform = "AgX"; scene.render.filepath = OUT; bpy.ops.render.render(write_still=True); sys.exit(0)

def select(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
def join(objs, name):
    for o in objs:
        select([o])
        for md in list(o.modifiers): bpy.ops.object.modifier_apply(modifier=md.name)
    select(objs)
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; o.name = name; return o
def export_usd(objs, path):
    select(objs)
    opts = dict(filepath=path, selected_objects_only=True, export_animation=False, export_materials=False, export_uvmaps=True, export_normals=True,
                convert_orientation=True, export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y", triangulate_meshes=True, export_custom_properties=False)
    pn = bpy.ops.wm.usd_export.get_rna_type().properties.keys(); bpy.ops.wm.usd_export(**{k: v for k, v in opts.items() if k in pn})

if mode == "table":
    os.makedirs(OUT, exist_ok=True); ex = []
    for g in [g for g in GROUPS if g.startswith("rt_")]:
        o = join(GROUPS[g], "rt__" + g[3:]); ex.append(o); uv = o.data.uv_layers["img"].data
        for p in o.data.polygons:                                  # 木纹顺着桌边走，1 米 = 1 个重复
            c = p.center; side = abs(c.x) > abs(c.y)
            for li in p.loop_indices:
                v = o.data.vertices[o.data.loops[li].vertex_index].co
                u, w_ = (v.y, v.x) if side else (v.x, v.y)
                uv[li].uv = (u + (.37 if side else 0) + (.21 if (c.x + c.y) > 0 else 0), abs(w_) + v.z * .7)
    export_usd(ex, os.path.join(OUT, "table.usdc"))
    o = emit_mesh("wood", [(0, 0, 0), (1, 0, 0), (1, 0, -1), (0, 0, -1)], [(0, 1, 2, 3)], mat("rimwood", (.43, .255, .15), .4, "wood", axis="x"), uvs=[(0, 0), (1, 0), (1, 1), (0, 1)])
    select([o]); img = bpy.data.images.new("wood", 1024, 1024); t = MATS["rimwood"].node_tree.nodes.new("ShaderNodeTexImage"); t.image = img; MATS["rimwood"].node_tree.nodes.active = t
    cy_.samples = 16; bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, margin=0); img.filepath_raw = os.path.join(OUT, "wood.png"); img.file_format = "PNG"; img.save(); sys.exit(0)

# ───────────────────────── 烘焙 ─────────────────────────
os.makedirs(OUT, exist_ok=True)
SIZES = {"floor": 2048, "shell": 4096, "furn": 4096, "chairs": 2048, "props": 2048}
SPP = int(os.environ.get("SPP", "384"))
# 环境光照图（从牌桌上方看一圈）先渲染
c = camera((0, 1.12, 0), (0, 1.12, -1), 50); c.data.type = "PANO"; c.data.panorama_type = "EQUIRECTANGULAR"
scene.render.resolution_x, scene.render.resolution_y = 1024, 512; cy_.samples = 512; cy_.use_denoising = True
scene.view_settings.view_transform = "Standard"; scene.render.image_settings.file_format = "HDR"; scene.render.filepath = os.path.join(OUT, "env.hdr"); bpy.ops.render.render(write_still=True)

final = []
for g in list(GROUPS):
    if g == "occl" or g.startswith("rt_"): continue
    o = join(GROUPS[g], g); GROUPS[g] = [o]
    size = SIZES[g]; me = o.data
    uv = me.uv_layers.new(name="bake"); me.uv_layers.active = uv
    select([o])
    if g == "floor":
        for a, b_ in zip(me.uv_layers["img"].data, uv.data): b_.uv = a.uv
    else:
        bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.0, scale_to_bounds=False)
        bpy.ops.uv.select_all(action="SELECT"); bpy.ops.uv.average_islands_scale(); bpy.ops.uv.pack_islands(margin=3.0 / size, margin_method="FRACTION", rotate=True)
        bpy.ops.object.mode_set(mode="OBJECT")
    def bake(kind, sz, spp, flt=None):
        img = bpy.data.images.new(f"{g}_{kind}", sz, sz, float_buffer=True, alpha=False); img.colorspace_settings.name = "Non-Color"
        for s in o.material_slots:
            nt = s.material.node_tree; t = nt.nodes.get("BAKE") or nt.nodes.new("ShaderNodeTexImage"); t.name = "BAKE"; t.image = img; nt.nodes.active = t
        cy_.samples = spp; kw = dict(type=kind, margin=6, margin_type="EXTEND", use_clear=True)
        if flt: kw["pass_filter"] = flt
        bpy.ops.object.bake(**kw)
        a = np.empty(sz * sz * 4, np.float32); img.pixels.foreach_get(a); bpy.data.images.remove(img); return a.reshape(sz, sz, 4)[..., :3].astype(np.float16)
    if os.environ.get("ONLY") and g not in os.environ["ONLY"].split(","): final.append(o); continue     # ONLY=props,furn 只重烤这几组
    np.savez(os.path.join(OUT, f"{g}.npz"), color=bake("DIFFUSE", size, 8, {"COLOR"}), emit=bake("EMIT", size, 4), light=bake("DIFFUSE", size // 2, SPP, {"DIRECT", "INDIRECT"}))
    print("BAKED", g, size, flush=True); final.append(o)

# 导出：按光泽度拆开，名字 = 贴图组__光泽度；只留一套 UV
export = []
for o in final:
    select([o]); g = o.name
    while len(o.data.uv_layers) > 1: o.data.uv_layers.remove(next(u for u in o.data.uv_layers if u.name != "bake"))
    o.data.uv_layers[0].name = "UVMap"
    cls = [s.material["cls"] for s in o.material_slots]; uniq = sorted(set(cls))
    mats = {c_: bpy.data.materials.new(f"{g}_{c_}") for c_ in uniq}
    idx = [cls[p.material_index] for p in o.data.polygons]
    o.data.materials.clear()
    for c_ in uniq: o.data.materials.append(mats[c_])
    for p, c_ in zip(o.data.polygons, idx): p.material_index = uniq.index(c_)
    if len(uniq) > 1:
        bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.separate(type="MATERIAL"); bpy.ops.object.mode_set(mode="OBJECT")
    for p in list(bpy.context.selected_objects):
        m_ = p.data.materials[p.data.polygons[0].material_index]; p.name = m_.name.replace("_", "__", 1); export.append(p)
export_usd(export, os.path.join(OUT, "room.usdc"))
print("EXPORT", [(o.name, len(o.data.polygons)) for o in export])
