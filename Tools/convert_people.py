"""Rocketbox 人物（MIT）→ 游戏用 USDZ：骨骼、ARKit 表情、捏脸形变、换脸用的脸部展开图。
blender -b --factory-startup --python Tools/convert_people.py -- <人物目录> <输出目录> <编号>
输出：<编号>.usdz、<编号>_hair.png（透明贴图）、<编号>.face（贴脸用）、thumb/<编号>.png（半身照）、front/<编号>.png（正面照，给 face_marks.swift 找五官）。"""
import bpy, sys, os, struct
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
SRC, OUT, ID = sys.argv[sys.argv.index("--") + 1:][:3]
SIZE = 1024
T = os.path.join(OUT, "tex_" + ID)
for d in (T, OUT + "/thumb", OUT + "/front"): os.makedirs(d, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
fbx = next(f for f in os.listdir(SRC) if f.endswith("_facial.fbx"))
bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, fbx), use_image_search=False)
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE"); rig.animation_data_clear()
for b in rig.pose.bones: b.matrix_basis.identity()
ms = [o for o in bpy.data.objects if o.type == "MESH"]
for o in ms:
    if o.data.shape_keys: o.data.shape_keys.animation_data_clear()
main = max((o for o in ms if o.data.shape_keys), key=lambda o: len(o.data.vertices))
bpy.context.view_layer.update()

# ── 只留 ARKit 那套里用得上的表情
KEEP = """BrowDownLeft BrowDownRight BrowInnerUp BrowOuterUpLeft BrowOuterUpRight CheekPuff CheekSquintLeft CheekSquintRight EyeBlinkLeft EyeBlinkRight EyeSquintLeft EyeSquintRight
EyeWideLeft EyeWideRight JawForward JawLeft JawOpen JawRight MouthFrownLeft MouthFrownRight MouthFunnel MouthLeft MouthRight MouthPressLeft MouthPressRight MouthPucker MouthRollLower MouthShrugUpper
MouthSmileLeft MouthSmileRight MouthStretchLeft MouthStretchRight MouthUpperUpLeft MouthUpperUpRight NoseSneerLeft NoseSneerRight""".split()
# 有几个 ARKit 形变幅度太小（笑只动 4 毫米），换成库里同样意思、幅度大的；再统一校准到这么多毫米
SWAP = {"SR_34_Mouth_Smile_Left": "mouthSmileLeft", "SR_35_Mouth_Smile_Right": "mouthSmileRight", "SR_32_Mouth_Sad_Left": "mouthFrownLeft", "SR_33_Mouth_Sad_Right": "mouthFrownRight", "AU_18_LipPuckerer": "mouthPucker", "AU_13_CheekPuffer": "cheekPuff"}
MM = {"mouthSmileLeft": 11, "mouthSmileRight": 11, "mouthFrownLeft": 9, "mouthFrownRight": 9, "mouthPucker": 13, "cheekPuff": 12, "browDownLeft": 8, "browDownRight": 8, "browOuterUpLeft": 9, "browOuterUpRight": 9, "browInnerUp": 12,
      "eyeWideLeft": 3.4, "eyeWideRight": 3.4, "eyeSquintLeft": 4, "eyeSquintRight": 4, "jawOpen": 24, "mouthUpperUpLeft": 7, "mouthUpperUpRight": 7, "mouthStretchLeft": 7, "mouthStretchRight": 7, "noseSneerLeft": 7, "noseSneerRight": 7}
def raw(k): a = np.empty(len(k.data) * 3, np.float32); k.data.foreach_get("co", a); return a.reshape(-1, 3)
taken = set(SWAP.values()); gain = {}
for o in sorted((o for o in ms if o.data.shape_keys), key=lambda o: o != main):
    kb = o.data.shape_keys.key_blocks; base = raw(kb[0]); unit = o.matrix_world.to_scale()[0] * 1000
    for k in list(kb)[1:]:
        n = k.name.split("_")[-1]; n = n[0].lower() + n[1:]
        n = SWAP.get(k.name) or (n if k.name.startswith("AK_") and n[0].upper() + n[1:] in KEEP and n not in taken else None)
        if n is None: o.shape_key_remove(k); continue
        d = raw(k) - base
        if n not in gain: gain[n] = min(1.9, max(1.0, MM[n] / max(.1, np.linalg.norm(d, axis=1).max() * unit))) if n in MM else 1.0
        k.data.foreach_set("co", (base + d * gain[n]).ravel()); k.name = n; k.value = 0
print("KEYS", len(main.data.shape_keys.key_blocks))

# ── 圆滑：原模型一条胳膊只有一百多个面，肩膀、手肘、手指都带棱角。躯干、四肢和手细分一次，新点顺着弧面鼓出来
def smoothen(o):
    import bmesh
    me = o.data; gn = {g.index: g.name for g in o.vertex_groups}
    want = ("Clavicle", "UpperArm", "Forearm", "Hand", "Finger", "Thigh")          # 领口、胸前的衣领领带不动，一鼓就皱
    top = [max(((w.weight, gn.get(w.group, "")) for w in v.groups), default=(0, ""))[1] for v in me.vertices]
    wide = .125 / max(1e-6, o.matrix_world.to_scale()[0]); on = np.array([any(k in t for k in want) and not ("Clavicle" in t and abs(v.co.x) < wide) or ("Spine2" in t or "Spine1" in t) and abs(v.co.x) > wide * 1.12 for t, v in zip(top, me.vertices)]); skip = {i for i, m in enumerate(me.materials) if any(k in m.name.lower() for k in ("opacity", "glass", "keff"))}
    at = me.attributes.new("keepn", "FLOAT_VECTOR", "CORNER"); cn = np.empty(len(me.loops) * 3, np.float32); me.corner_normals.foreach_get("vector", cn); at.data.foreach_set("vector", cn)
    bm = bmesh.new(); bm.from_mesh(me); bm.verts.ensure_lookup_table(); base = bm.verts.layers.shape.get(me.shape_keys.key_blocks[0].name); keys = [bm.verts.layers.shape[k.name] for k in me.shape_keys.key_blocks]
    # 每种表情先存成“位移”，细分时按直线插值，最后再加回去；直接留给系统插，会连身体一起鼓
    flat = bm.verts.layers.float_vector.new("flat"); move = [(k, bm.verts.layers.float_vector.new("d%d" % i)) for i, k in enumerate(keys[1:])]; base = bm.verts.layers.shape.get(me.shape_keys.key_blocks[0].name); keys = [bm.verts.layers.shape[k.name] for k in me.shape_keys.key_blocks]; flat = bm.verts.layers.float_vector["flat"]
    move = [(k, bm.verts.layers.float_vector["d%d" % i]) for i, k in enumerate(keys[1:])]
    for v in bm.verts:
        v[flat] = v.co
        for k, l in move: v[l] = v[k] - v[base]
    bm.verts.ensure_lookup_table()
    ed = [e for e in bm.edges if on[e.verts[0].index] and on[e.verts[1].index] and all(f.material_index not in skip for f in e.link_faces)]
    tree = BVHTree.FromBMesh(bm); mm = .001 / max(1e-6, o.matrix_world.to_scale()[0]); n0 = len(bm.faces); r = bmesh.ops.subdivide_edges(bm, edges=ed, cuts=1, smooth=.85, smooth_falloff="LINEAR", use_grid_fill=True, use_smooth_even=True)
    for v in r["geom_inner"]:
        if isinstance(v, bmesh.types.BMVert):
            if any(e.is_boundary or not e.smooth for e in v.link_edges): v.co = v[flat]          # 衣摆、领带边、折线保持原样
            d = v.co - v[flat]
            if d.length > .02 * mm:                             # 外面还贴着一层（领带、衣领、外套）就别鼓，会顶穿
                hit = tree.ray_cast(v[flat] + d.normalized() * .6 * mm, d, d.length + 14 * mm)
                if hit[0] is not None: v.co = v[flat]
    for v in bm.verts:
        v[base] = v.co
        for k, l in move: v[k] = v.co + v[l]
    for l in [flat, *(l for _, l in move)][::-1]: bm.verts.layers.float_vector.remove(bm.verts.layers.float_vector[l.name])
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3]); bm.normal_update(); bm.to_mesh(me); bm.free()
    # 法线用原来画师调好的，细分时跟着插值
    P = np.empty(len(me.loops) * 3, np.float32); me.attributes["keepn"].data.foreach_get("vector", P); P = P.reshape(-1, 3); P /= np.maximum(np.linalg.norm(P, axis=1, keepdims=True), 1e-9)
    if me.has_custom_normals: bpy.context.view_layer.objects.active = o; o.select_set(True); bpy.ops.mesh.customdata_custom_splitnormals_clear()
    me.normals_split_custom_set(P.tolist()); me.attributes.remove(me.attributes["keepn"])
    print("SMOOTH", n0, "→", len(me.polygons), "verts", len(me.vertices))
smoothen(main)

def bone(n): return np.array(rig.matrix_world @ rig.data.bones["Bip01 " + n].head_local)
def coords(o, block=None):
    v = block.data if block else o.data.vertices; a = np.empty(len(v) * 3, np.float32); v.foreach_get("co", a); a = a.reshape(-1, 3)
    m = np.array(o.matrix_world); return a @ m[:3, :3].T + m[:3, 3]
def weight(o, names):
    gi = {g.index for g in o.vertex_groups if g.name in names}
    return np.array([sum(g.weight for g in v.groups if g.group in gi) for v in o.data.vertices])

# ── 捏脸：以两眼中点为原点，按瞳距缩放的平滑位移场（x 左右，y 前后，前 = 负，z 上下）
L, R = bone("LEye"), bone("REye"); mid = (L + R) / 2; D = float(np.linalg.norm(L - R)); mouth = (bone("LMouthCorner") + bone("RMouthCorner")) / 2; nose = bone("MNose")
mz = mouth[2]; chin = mz - .62 * D
def g(p, c, s): return np.exp(-(((p - c) / s) ** 2).sum(1))
def ramp(x, a, b): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def fields(p):
    x, y, z = p.T; o = np.zeros_like(x); H = ramp(z, chin - .55 * D, chin + .15 * D); side = np.tanh((x - mid[0]) / (.2 * D)); X = x - mid[0]
    front = 1 - ramp(y, mid[1] + .5 * D, mid[1] + 1.6 * D)
    v = lambda a=o, b=o, c=o: np.stack([a, b, c], 1)
    eyes = [(c, g(p, c, .46 * D)[:, None]) for c in (L, R)]
    jaw = np.exp(-((z - (mz - .10 * D)) / (.62 * D)) ** 2) * H
    low = 1 - ramp(z, chin, mz - .12 * D)
    nb = nose + np.array([0, -.10 * D, -.05 * D])
    return {
        "shapeFace": v(.085 * X * H), "shapeJaw": v(.17 * X * jaw), "shapeChin": v(o, -.03 * D * low * H * front, -.17 * D * low * H * front),
        "shapeEye": sum(.30 * (p - c) * w for c, w in eyes), "shapeEyeGap": v(.10 * D * side * (eyes[0][1] + eyes[1][1])[:, 0]),
        "shapeNose": .42 * (p - nb) * np.array([1.2, .5, .7]) * g(p, nb, np.array([.40, .6, .42]) * D)[:, None],
        "shapeNoseHigh": v(o, -.13 * D * g(p, nb + [0, 0, .12 * D], np.array([.24, .6, .50]) * D)),
        "shapeMouth": v(.36 * X * g(p, mouth, np.array([.75, .8, .30]) * D)),
        "shapeLips": v(o, -.08 * D * g(p, mouth, np.array([.42, .6, .18]) * D), .85 * (z - mz) * g(p, mouth, np.array([.45, .6, .20]) * D)),
        "shapeCheek": v(.17 * D * side * (g(p, mouth + [.62 * D, .2 * D, .35 * D], .55 * D) + g(p, mouth + [-.62 * D, .2 * D, .35 * D], .55 * D)), -.05 * D * (g(p, mouth + [.55 * D, 0, .35 * D], .45 * D) + g(p, mouth + [-.55 * D, 0, .35 * D], .45 * D))),
        "shapeBrow": v(o, o, .15 * D * g(p, mid + [0, -.2 * D, .42 * D], np.array([1.1, .8, .26]) * D)),
    }
for o in ms:
    if not o.data.shape_keys: o.shape_key_add(name="Basis")
    base = o.data.shape_keys.key_blocks[0]; p = coords(o, base).astype(np.float64); inv = np.linalg.inv(np.array(o.matrix_world))
    for n, d in fields(p).items():
        if np.abs(d).max() < 1e-5: continue
        q = (p + d) @ inv[:3, :3].T + inv[:3, 3]; k = o.shape_key_add(name=n, from_mix=False); k.data.foreach_set("co", q.astype(np.float32).ravel()); k.value = 0

# 素材里的笑和撇嘴偏平：嘴角再往上、往外（往下）带一段
def corner(p, s, up, out):
    c = bone(("L" if s > 0 else "R") + "MouthCorner"); w = g(p, c, np.array([.30, .50, .26]) * D) ; X = np.sign(c[0] - mid[0])
    ch = c + np.array([X * .12 * D, .05 * D, .42 * D]); wc = g(p, ch, np.array([.34, .5, .28]) * D) * (up > 0)
    return np.stack([X * out * D * w, (.03 * w - .06 * wc) * D, up * D * w + .05 * D * wc], 1)
for o in ms:
    kb = o.data.shape_keys.key_blocks; p = coords(o, kb[0]).astype(np.float64); inv = np.linalg.inv(np.array(o.matrix_world))[:3, :3]
    for n, s, up, out in (("mouthSmileLeft", 1, .125, .075), ("mouthSmileRight", -1, .125, .075), ("mouthFrownLeft", 1, -.085, .01), ("mouthFrownRight", -1, -.085, .01)):
        if n not in kb: continue
        k = kb[n]; k.data.foreach_set("co", (raw(k) + corner(p, s, up, out) @ inv.T).astype(np.float32).ravel())

# ── 贴图
files = {f.lower(): os.path.join(SRC, f) for f in os.listdir(SRC) if f.lower().endswith(".tga")}
def load(part, kind): return next((bpy.data.images.load(p) for f, p in sorted(files.items()) if part in f and kind in f), None)
def pix(i): a = np.empty(i.size[0] * i.size[1] * 4, np.float32); i.pixels.foreach_get(a); return a.reshape(i.size[1], i.size[0], 4)
def save(a, name, n, data=False, jpg=True):
    h, w = a.shape[:2]; i = bpy.data.images.new(name, w, h, alpha=False)
    if data: i.colorspace_settings.name = "Non-Color"
    b = np.ones((h, w, 4), np.float32); b[..., :3] = a[..., :3] if a.ndim == 3 else a[..., None]; i.pixels.foreach_set(b.ravel())
    if w > n: i.scale(n, n)
    i.file_format = "JPEG" if jpg else "PNG"; i.filepath_raw = os.path.join(T, name + (".jpg" if jpg else ".png")); i.save(quality=96 if name.endswith("_n") else 88) if jpg else i.save()          # 法线压狠了平地上会起疙瘩
    j = bpy.data.images.load(i.filepath_raw); bpy.data.images.remove(i)          # 重新从文件读，导出时才会原样打包
    if data: j.colorspace_settings.name = "Non-Color"
    return j
me = main.data; uv = np.empty(len(me.loops) * 2, np.float32); me.uv_layers[0].data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
me.calc_loop_triangles(); tris = np.array([t.vertices for t in me.loop_triangles]); tl = np.array([t.loops for t in me.loop_triangles]); tm = np.array([t.material_index for t in me.loop_triangles])
def kind(m): n = m.name.lower(); return "face" if "head" in n else "hair" if "opacity" in n else "body" if "body" in n else "glas" if "glass" in n else "body2"
eyew = weight(main, {"Bip01 LEye", "Bip01 REye"}); handw = weight(main, {g_.name for g_ in main.vertex_groups if " Hand" in g_.name or "Finger" in g_.name})
def paint(sel, n):                      # 选中的三角形在 UV 上占的地方
    m = np.zeros((n, n), np.float32)
    for t in np.nonzero(sel)[0]:
        q = (uv[tl[t]] % 1.0001) * n; a, b = np.floor(q.min(0)).astype(int) - 1, np.ceil(q.max(0)).astype(int) + 2; a = np.maximum(a, 0); b = np.minimum(b, n)
        if (b - a > n * .6).any(): continue
        X, Y = np.meshgrid(np.arange(a[0], b[0]) + .5, np.arange(a[1], b[1]) + .5); d = np.cross(q[1] - q[0], q[2] - q[0])
        if abs(d) < 1e-9: continue
        u = ((q[1, 0] - X) * (q[2, 1] - Y) - (q[2, 0] - X) * (q[1, 1] - Y)) / d; w = ((q[2, 0] - X) * (q[0, 1] - Y) - (q[0, 0] - X) * (q[2, 1] - Y)) / d
        e = 1.5 / max(1, abs(d) ** .5); m[a[1]:b[1], a[0]:b[0]][(u > -e) & (w > -e) & (1 - u - w > -e)] = 1
    return m
kinds = [kind(m) for m in me.materials]; tk = np.array(kinds)[tm]
eyeM = paint((tk == "face") & (eyew[tris].min(1) > .5), 1024); handM = paint((tk == "body") & (handw[tris].min(1) > .5), 1024)
def fit(m, n): return np.kron(m, np.ones((n // 1024,) * 2, np.float32)) if n >= 1024 else m[::1024 // n, ::1024 // n]
# ── 写实度：褶皱里的影子（烘焙）、照片里的毛孔、深棕色的眼睛
def blur(a, r):                         # 三次方框模糊，约等于高斯
    for ax in (0, 1):
        for _ in range(3):
            c = np.cumsum(np.concatenate([np.take(a, [0], ax).repeat(r + 1, ax), a, np.take(a, [-1], ax).repeat(r, ax)], ax), ax, dtype=np.float64); m = a.shape[ax]
            a = ((np.take(c, range(2 * r + 1, 2 * r + 1 + m), ax) - np.take(c, range(m), ax)) / (2 * r + 1)).astype(np.float32)
    return a
def bake():                             # 环境光遮蔽：连头发一次、不连一次，各取一半（头发是透的，不能当实心）
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.cycles.device = "CPU"
    if not sc.world: sc.world = bpy.data.worlds.new("ao")
    sc.world.light_settings.distance = .16; res = {}
    for hair in (False, True):
        o = main.copy(); o.data = main.data.copy(); o.shape_key_clear(); sc.collection.objects.link(o); o.modifiers.clear()
        ks = [kind(m) for m in o.data.materials]
        if not hair:
            import bmesh; b = bmesh.new(); b.from_mesh(o.data); bmesh.ops.delete(b, geom=[f for f in b.faces if ks[f.material_index] in ("hair", "glas")], context="FACES"); b.to_mesh(o.data); b.free()
        ims = {}
        for i, k in enumerate(ks):
            m = bpy.data.materials.new("ao" + k); m.use_nodes = True; o.data.materials[i] = m; im = ims.setdefault(k, bpy.data.images.new("ao" + k, 1024, 1024, float_buffer=True)); im.colorspace_settings.name = "Non-Color"
            t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = im; m.node_tree.nodes.active = t
        main.hide_render = True
        for x in bpy.context.selected_objects: x.select_set(False)
        o.select_set(True); bpy.context.view_layer.objects.active = o
        bpy.ops.object.bake(type="AO", margin=12, use_clear=True)
        for k, im in ims.items(): res.setdefault(k, []).append(pix(im)[..., 0].copy())
        bpy.data.objects.remove(o, do_unlink=True); main.hide_render = False
    return {k: v[0] * .5 + v[-1] * .5 for k, v in res.items()}
def ready():                            # 烘过的直接用，REBAKE=1 才重来
    r = {}
    for k in ("face", "body"):
        f = f"{T}/{ID}_{k}_mask.jpg"
        if not os.path.exists(f) or os.environ.get("REBAKE"): return None
        i = bpy.data.images.load(f); i.colorspace_settings.name = "Non-Color"; r[k] = pix(i)[..., 1].copy() ** .8; bpy.data.images.remove(i)
    return r
AO = ready() or bake()
def scalp(a):                           # 脸部贴图里哪些是真皮肤；画在头皮上的头发不算，不然会泛油光
    n = a.shape[0]; q = a[int(n * .58):int(n * .66), int(n * .40):int(n * .60), :3].reshape(-1, 3); mc = np.median(q / np.maximum(q.sum(1, keepdims=True), .05), 0); ml = np.median(q.mean(1))
    b = np.stack([blur(a[..., i], 4) for i in range(3)], 2); c = b / np.maximum(b.sum(-1, keepdims=True), .05); l = b.mean(-1)
    return blur(np.clip(1.9 - np.linalg.norm(c - mc, axis=-1) / .07 - np.abs(l - ml) / (.55 * ml + .05), 0, 1), 4)
def pores(a, nrm, r, gain):             # 照片的明暗细节 → 凹凸，叠到原来的法线上
    l = a[..., :3] @ np.array([.3, .59, .11], np.float32); h = np.clip(l - blur(l, r), -.05, .05); h = blur(h, 1)
    n = nrm[..., :3] * 2 - 1; gy, gx = np.gradient(h); n[..., 0] -= gx * gain; n[..., 1] -= gy * gain; n /= np.linalg.norm(n, axis=2, keepdims=True); return n * .5 + .5
def brown(a, e):                        # 虹膜染成深棕，保留原来的纹理
    n = a.shape[0]; cx, cy, R = 539 * n / 2048, 140 * n / 2048, 35 * n / 2048          # 整套素材的眼睛都画在同一个地方
    Y, X = np.mgrid[:n, :n]; d = np.hypot(X - cx, Y - cy); l = a[..., :3].mean(-1)
    k = np.clip((R + 3 - d) / 5, 0, 1)[..., None]; col = np.clip(l * 1.05, 0, 1)[..., None] ** 1.15 * np.array([1.05, .62, .36], np.float32); print("IRIS", cx, cy, R); a = a.copy(); a[..., :3] = a[..., :3] * (1 - k) + col * k; return a
def skinmask(a, hand):                  # 身体贴图里哪些是皮肤：跟手的颜色像
    n = a.shape[0]; h = fit(hand, n) > .5
    if h.sum() < 50: return np.zeros((n, n), np.float32)
    c = a[..., :3] / np.maximum(a[..., :3].sum(-1, keepdims=True), .05); l = a[..., :3].mean(-1); mc, ml = np.median(c[h], 0), np.median(l[h]); d = np.linalg.norm(c - mc, axis=-1) / .035 + np.abs(l - ml) / .42
    return np.maximum(blur(np.clip(1.6 - d, 0, 1), 3), h)
def half(a): return a.reshape(a.shape[0] // 2, 2, a.shape[1] // 2, 2, *a.shape[2:]).mean((1, 3))
def half2(a, n):
    while a.shape[0] > n: a = half(a)
    return a if a.shape[0] == n else np.kron(a, np.ones((n // a.shape[0],) * 2, np.float32))
def savemask(key, sk, ey):
    n = 1024
    while sk.shape[0] > n: sk = half(sk)
    ao = np.clip(AO[key], 0, 1) ** 1.25
    if key == "face":                   # 遮蔽是闭着嘴烘的，牙齿、舌头、眼白侧面全黑：一张嘴里面是个黑洞。给个底
        v, u = np.mgrid[:n, :n] / n; e = fit(ey, n) > .5; m = (u < .225) & (v < .43) & ~e; l = FACE_L[::FACE_L.shape[0] // n, ::FACE_L.shape[0] // n]
        ao = np.where(m, np.maximum(ao, np.where(l > .30, .74, .50)), np.where(e, np.maximum(ao, .58), ao))
    save(np.stack([fit(sk, n) if sk.shape[0] < n else sk, ao, fit(ey, n)], 2), f"{ID}_{key}_mask", 1024, True)
DYE = {"taozi": (1.00, .34, .56)}          # 染头发
def dye(a, k):                          # k = 哪里是头发
    l = np.clip(a[..., :3].mean(-1), 0, 1)[..., None] ** .45 * 1.55; a[..., :3] = a[..., :3] * (1 - k[..., None]) + np.clip(l * np.array(DYE[ID], np.float32), 0, 1) * k[..., None]; return a
TINT = {"m10": (1.0, .98, 1.13)}         # 原图偏黄，拉回正常肤色
tex = {}
for part, key in (("head", "face"), ("body", "body"), ("keffiyeh", "body2"), ("glasses", "glas")):
    c = load(part, "color"); nrm = load(part, "normal")
    if c is None: continue
    a = pix(c).copy(); n = a.shape[0]
    if ID in TINT and key in ("face", "body"): e = fit(eyeM, n) if key == "face" else 1 - (skinmask(a, handM) if n > 512 else 0); a[..., :3] = np.clip(a[..., :3] * (1 + (np.array(TINT[ID], np.float32) - 1) * (1 - e)[..., None]), 0, 1)
    if key == "face":
        FACE_L = a[..., :3].mean(-1); a = brown(a, fit(eyeM, n)); sk = scalp(a) * (1 - fit(eyeM, n)); savemask(key, sk, eyeM)
        if ID in DYE:                   # 头皮和发髻染色，眉毛、嘴、眼睛不动
            v, u = np.mgrid[:n, :n] / n; k = ((v > .60) & ~((np.abs(u - .5) < .15) & (v < .785))) | ((v < .35) & (u > .33)); a = dye(a, (1 - sk) * (1 - fit(eyeM, n)) * blur(k.astype(np.float32), 6))
    elif key == "body": savemask(key, skinmask(a, handM), np.zeros((1024, 1024), np.float32))
    if key == "face":
        s = load(part, "specular"); s = pix(s)[..., :3].mean(-1) if s else np.full((n, n), .1, np.float32); e = fit(eyeM, s.shape[0])
        rough = np.where(e > .5, .10, np.clip(.64 - s * 1.1, .40, .64) * half2(sk, s.shape[0]) + .95 * (1 - half2(sk, s.shape[0]))); tex[key, "r"] = save(rough, ID + "_face_r", 512, True)
    elif key == "body":
        rough = np.where(fit(handM, n) > .5, .56, np.clip(.92 - a[..., :3].mean(-1) * .18, .70, .92)); tex[key, "r"] = save(rough, ID + "_body_r", 512, True)
    if key == "glas": save(a[..., 3], ID + "_glas", 256, True, False)
    tex[key, "c"] = save(a, f"{ID}_{key}", SIZE * 2 if key in ("face", "body") else SIZE)
    if nrm:
        q = pix(nrm).copy(); q[q[..., :3].sum(-1) < .35] = (.5, .5, 1, 1)          # 图上没用到的地方是黑的，接缝会渗进来变成白点
        q = pores(a, q, 5, 7 if key == "face" else 4) if q.shape[0] == n else q
        tex[key, "n"] = save(q, f"{ID}_{key}_n", SIZE * 2 if key == "face" else SIZE, True)
op = load("opacity", "color")
op = next((bpy.data.images.load(p) for f, p in files.items() if f.endswith("opacity_color.tga") and "glass" not in f), None)
if op:
    a = pix(op).copy(); save(a[..., 3], ID + "_hair", SIZE, True, False)
    if ID in DYE: a = dye(a, (a[..., :3].max(-1) - a[..., :3].min(-1) >= 0).astype(np.float32))
    # 透明处的颜色往外填，边缘不会发白
    al = a[..., 3:] ; mean = (a[..., :3] * al).sum((0, 1)) / max(1e-3, al.sum()); tex["hair", "c"] = save(a[..., :3] * np.clip(al * 3, 0, 1) + mean * (1 - np.clip(al * 3, 0, 1)), ID + "_haircolor", SIZE)
for m, k in zip(me.materials, kinds):
    m.name = k + "_" + ID; m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
    o_ = nt.nodes.new("ShaderNodeOutputMaterial"); b = nt.nodes.new("ShaderNodeBsdfPrincipled"); nt.links.new(b.outputs[0], o_.inputs[0]); b.inputs["Metallic"].default_value = 0; b.inputs["Roughness"].default_value = .55 if k == "hair" else .8
    for s, sock in (("c", "Base Color"), ("r", "Roughness"), ("n", "Normal")):
        i = tex.get((k, s))
        if not i: continue
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = i
        if s == "n": q = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(t.outputs[0], q.inputs["Color"]); nt.links.new(q.outputs[0], b.inputs["Normal"])
        else: nt.links.new(t.outputs[0], b.inputs[sock])
for o in ms:
    while len(o.data.uv_layers) > 1: o.data.uv_layers.remove(o.data.uv_layers[-1])
    o.data.uv_layers[0].name = "UVMap"
    for p in o.data.polygons: p.use_smooth = True

# ── 贴脸数据：正面看得见的脸部三角形，(u, v, 正面图里的 x, y, 权重)
W = 3.9 * D; cen = mid + np.array([0, 0, -.45 * D])
P = coords(main, me.shape_keys.key_blocks[0]).astype(np.float64); N = np.zeros_like(P); fn = np.cross(P[tris[:, 1]] - P[tris[:, 0]], P[tris[:, 2]] - P[tris[:, 0]])
for i in range(3): np.add.at(N, tris[:, i], fn)
N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)
face = (tk == "face"); fv = np.unique(tris[face]); bvh = BVHTree.FromPolygons([Vector(p) for p in P], [t.tolist() for t in tris[face]])
browz = (bone("LInnerEyebrow") + bone("RInnerEyebrow"))[2] / 2; w = np.zeros(len(P)); f = np.stack([(P[:, 0] - cen[0]) / W + .5, .5 - (P[:, 2] - cen[2]) / W], 1)
for i in fv:
    if eyew[i] > .3: continue
    hit = bvh.ray_cast(Vector((P[i, 0], P[i, 1] - 1, P[i, 2])), Vector((0, 1, 0)))
    if hit[0] is None or hit[0].y < P[i, 1] - .004: continue
    w[i] = np.clip((-N[i, 1] - .22) / .35, 0, 1) * ramp(np.array([P[i, 2]]), chin - .22 * D, chin + .10 * D)[0] * (1 - ramp(np.array([P[i, 2]]), browz + .30 * D, browz + .62 * D)[0])      # 额头往上渐隐，免得把刘海也贴上去
keep = face & (w[tris].max(1) > 0); q = tl[keep]; vt = tris[keep]
data = np.concatenate([uv[q], f[vt], w[vt][..., None]], 2).astype("<f4")
open(f"{OUT}/{ID}.face", "wb").write(struct.pack("<I", len(data)) + data.tobytes()); print("FACE tris", len(data))

# ── 照片：半身照和正面照
sc = bpy.context.scene; sc.render.engine = "BLENDER_EEVEE"; sc.view_settings.view_transform = "Standard"; sc.render.film_transparent = True; sc.render.image_settings.file_format = "PNG"
if op:                                   # 只给照片用的头发透明，导出前摘掉
    hm = next(m for m, k in zip(me.materials, kinds) if k == "hair"); nt = hm.node_tree; t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(f"{T}/{ID}_hair.png"); t.image.colorspace_settings.name = "Non-Color"
    al = nt.links.new(t.outputs[0], next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED").inputs["Alpha"])
wd = bpy.data.worlds.new("w"); sc.world = wd; wd.use_nodes = True; wd.node_tree.nodes["Background"].inputs[0].default_value = (.75, .78, .85, 1)
bg = wd.node_tree.nodes["Background"].inputs[1]; lights = []
for loc, e in (((-.8, -1.3, .7), 26), ((1.1, -.6, .4), 9), ((.5, 1.0, .9), 30)):
    l = bpy.data.lights.new("k", "AREA"); l.size = .7; l.energy = e; lo = bpy.data.objects.new("k", l); sc.collection.objects.link(lo); lo.location = Vector(mid) + Vector(loc); lo.rotation_euler = (Vector(mid) - lo.location).to_track_quat("-Z", "Y").to_euler(); lights.append(lo)
cam = bpy.data.cameras.new("c"); co = bpy.data.objects.new("c", cam); sc.collection.objects.link(co); sc.camera = co
def shot(path, loc, at, n, energy):
    bg.default_value = energy; co.location = loc; co.rotation_euler = (Vector(at) - Vector(loc)).to_track_quat("-Z", "Y").to_euler(); sc.render.resolution_x = sc.render.resolution_y = n; sc.render.filepath = path; bpy.ops.render.render(write_still=True)
cam.lens = 85; at = mid + [0, 0, -1.0 * D]; shot(f"{OUT}/thumb/{ID}.png", at + [.22, -1.25, .03], at, 384, .45)
cam.type = "ORTHO"; cam.ortho_scale = W
for l in lights: l.hide_render = True
shot(f"{OUT}/front/{ID}.png", cen + [0, -2, 0], cen, 768, 1.15)
if op: nt.links.remove(al); nt.nodes.remove(t)

# ── 导出
bpy.ops.object.select_all(action="DESELECT")
for o in [co, *lights]: bpy.data.objects.remove(o, do_unlink=True)
props = bpy.ops.wm.usd_export.get_rna_type().properties.keys()
opts = dict(filepath=f"{OUT}/{ID}.usdz", export_materials=True, export_textures=True, export_textures_mode="NEW", export_armatures=True, export_animation=False, only_deform_bones=False, generate_preview_surface=True, export_uvmaps=True, export_normals=True,
            convert_scene_units="METERS", export_hair=False, export_shapekeys=True, relative_paths=True, export_lights=False, export_cameras=False, convert_world_material=False)
bpy.ops.wm.usd_export(**{k: v for k, v in opts.items() if k in props}); print("EXPORTED", ID, os.path.getsize(f"{OUT}/{ID}.usdz") // 1024, "KB verts", len(me.vertices), "stand", round(float(P[:, 2].max()), 2))
