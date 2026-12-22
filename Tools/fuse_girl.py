"""把 AI 生成的整块女模型（没骨骼、穿泳装）的头，接到生成的、穿日常衣服的身体上。先跑 align_girl.py 得到转正的 npz。
blender -b --python Tools/fuse_girl.py -- <MakeHuman data> <输出目录> <seat0_pink|seat2_yuki> <npz> <glb> [preview 图片前缀]"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh, numpy as np
from mathutils import Vector, kdtree
from mathutils.bvhtree import BVHTree
import make_people as mp
NAME, NPZ, GLB = mp.rest[:3]; PV = mp.rest[3] if len(mp.rest) > 3 else None; PINK = NAME == "seat0_pink"
# 单位：米（原模型坐标，两眼中点为原点，脸朝 -Y）。eye=(内角x, 外角x, 内角z, 外角z, 上高, 下高) mouth=(半宽, 唇缝z) brow=z
C = dict(S=.92, cut=-.150, blend=(-.108, -.126), eye=(.0215, .061, .001, .001, .0140, .0045), mouth=(.022, -.060), brow=.032) if PINK else \
    dict(S=.90, cut=-.150, blend=(-.104, -.130), eye=(.0205, .062, .000, .008, .0105, .0045), mouth=(.030, -.072), brow=.029)
PERSON = dict(seed=21, detail=1.0, g=0.0, age=.50, weight=.46, muscle=.45, height=.50, hair="ponytail01", shoes="shoes03", brow="eyebrow011", hairc=(.05, .036, .03), tone=(1, 1, 1),
              **(dict(skin="young_caucasian_female", suit="female_casualsuit01", tint=(.60, .60, .64)) if PINK else dict(skin="young_asian_female", suit="female_casualsuit01", tint=(.20, .27, .40))))
S = C["S"]; sm = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
D = np.load(NPZ); co, F, uv, fc = D["co"], D["F"], D["uv"], D["fc"]
_, first, inv = np.unique(np.round(co, 6), axis=0, return_index=True, return_inverse=True); co = co[first]; F = inv.reshape(-1)[F]      # 焊接 UV 接缝处的重点
ok = (F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2]); F, uv, fc = F[ok], uv[ok], fc[ok]; tint = np.ones((len(co), 3))

if PINK:        # 去掉棒棒糖和手：右下半脸用左半脸镜像补上
    ZC, YC, OV = -.038, .020, .0018                      # 先沿三个平面切整齐，补片再往外多盖 OV，免得露缝
    bm = bmesh.new(); vs = [bm.verts.new(p) for p in co]; li = bm.faces.layers.int.new("i"); lu = bm.loops.layers.uv.new("u")
    for i, f in enumerate(F):
        try: q = bm.faces.new([vs[k] for k in f])
        except ValueError: continue
        q[li] = i
        for l, t in zip(q.loops, uv[i]): l[lu].uv = t
    for pc, pn in (((0, 0, 0), (1, 0, 0)), ((0, 0, ZC), (0, 0, 1)), ((0, YC, 0), (0, 1, 0)), ((0, 0, ZC + OV), (0, 0, 1)), ((0, YC + OV, 0), (0, 1, 0))):
        g = [f for f in bm.faces if f.calc_center_median().z < 0 and f.calc_center_median().y < .04]; es = {e for f in g for e in f.edges}; v_ = {v for f in g for v in f.verts}
        bmesh.ops.bisect_plane(bm, geom=list(v_) + list(es) + g, dist=1e-6, plane_co=pc, plane_no=pn)
    bmesh.ops.triangulate(bm, faces=bm.faces); bm.verts.index_update(); co = np.array([v.co for v in bm.verts]); F = np.array([[v.index for v in f.verts] for f in bm.faces]); uv = np.array([[l[lu].uv for l in f.loops] for f in bm.faces]); fc = fc[[f[li] for f in bm.faces]]; bm.free(); tint = np.ones((len(co), 3))
    c = co[F].mean(1); zone = (c[:, 2] < ZC) & (c[:, 1] < YC)
    tree0 = BVHTree.FromPolygons([Vector(p) for p in co], [tuple(map(int, f)) for f, k in zip(F, (c[:, 2] > ZC - .03) | (c[:, 1] > YC - .01)) if k])
    keep = ~(zone & (c[:, 0] < 0)); src = (c[:, 2] < ZC + OV) & (c[:, 1] < YC + OV) & (c[:, 0] > 0)
    u, iv = np.unique(F[src], return_inverse=True); pts = co[u] * [-1, 1, 1]; mF = iv.reshape(-1, 3)[:, ::-1]; mu = uv[src][:, ::-1]
    d = np.minimum(np.maximum(ZC - pts[:, 2], 0), np.maximum(YC - pts[:, 1], 0))                       # 离接缝多远
    for k in np.where(d < .010)[0]:
        q, _n, _, dist = tree0.find_nearest(Vector(pts[k]))
        if q and dist < .008 and pts[k][0] < -1e-5: pts[k] = pts[k] + (np.array(q) - np.array(_n) * (.0003 if d[k] <= 0 else 0) - pts[k]) * (1 - sm(0, .010, d[k]))
    # 两侧打光不同：量出接缝上的颜色比，往里渐渐淡掉
    c2 = (pts[mF]).mean(1); own = fc[src]; kd0 = kdtree.KDTree(int(keep.sum())); [kd0.insert(Vector(c[i]), int(i)) for i in np.where(keep)[0]]; kd0.balance()
    dm = np.minimum(ZC - c2[:, 2], YC - c2[:, 1]); seam = np.where((dm < .0025) & (c2[:, 0] < -.004))[0]
    ratio = np.array([fc[kd0.find(Vector(c2[i]))[1]] / np.maximum(own[i], .05) for i in seam]); ratio = np.clip(ratio, .6, 1.3)
    kd1 = kdtree.KDTree(len(seam)); [kd1.insert(Vector(c2[i]), k) for k, i in enumerate(seam)]; kd1.balance(); mt = np.ones((len(pts), 3))
    for k, p in enumerate(pts):
        near = kd1.find_n(Vector(p), 60); r = np.median([ratio[i] for _, i, _ in near], 0); mt[k] = 1 + (r - 1) * (1 - sm(.002, .045, near[0][2]))
    F = np.concatenate([F[keep], mF + len(co)]); uv = np.concatenate([uv[keep], mu]); fc = np.concatenate([fc[keep], own]); co = np.concatenate([co, pts]); tint = np.concatenate([tint, mt])

# ── 只留头、头发、脖子
c = co[F].mean(1); neckr = np.hypot(c[:, 0] / .068, (c[:, 1] - .10) / .075)
k = (c[:, 2] > C["cut"]) & ((c[:, 2] > -.105) | (neckr < (1.05 if PINK else 1.35)) | ((c[:, 2] > -.122) & (c[:, 1] < .05)) | ((c[:, 2] > -.125) & (fc[:, 0] - fc[:, 1] > .24)))
if PINK: pl = c[:, 2] - (-.138 - .20 * c[:, 0] + .24 * (c[:, 1] - .06)); k &= (neckr > 1.05) | (pl > .003) | ((pl > -.014) & (fc.max(1) < .52) & (fc[:, 2] > fc[:, 0] - .03))                                                      # 颈环以下不要
if not PINK: k &= (c[:, 2] > -.135) | (neckr < 1.12) & (fc.max(1) > .45) & (fc[:, 0] > fc[:, 2] + .04)      # 泳装肩带不要
F, uv, fc = F[k], uv[k], fc[k]
def mesh(nm):
    u, iv = np.unique(F, return_inverse=True); m = bpy.data.meshes.new(nm); m.from_pydata(co[u].tolist(), [], iv.reshape(-1, 3).tolist()); m.uv_layers.new(name="UVMap").data.foreach_set("uv", uv.astype(np.float32).ravel())
    a = m.color_attributes.new("tint", "FLOAT_COLOR", "POINT"); a.data.foreach_set("color", np.concatenate([tint[u], np.ones((len(u), 1))], 1).astype(np.float32).ravel()); return m
hm = mesh("high"); bm = bmesh.new(); bm.from_mesh(hm); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.00012)
seen = set(); junk = []                                                                                   # 碎块（残留的手指、棍子、肩膀）
for v in bm.verts:
    if v in seen: continue
    st = [v]; seen.add(v); comp = []
    while st:
        a = st.pop(); comp.append(a)
        for e in a.link_edges:
            b = e.other_vert(a)
            if b not in seen: seen.add(b); st.append(b)
    if len(comp) < 2500: junk += comp
print("JUNK", len(junk)); bmesh.ops.delete(bm, geom=junk, context="VERTS"); bm.to_mesh(hm); bm.free()

# ── 脖子肤色 → 身体肤色
c = co[F].mean(1); sel = (c[:, 2] < -.085) & (c[:, 2] > -.118) & (np.abs(c[:, 0]) < .03) & (c[:, 1] > .03) & (c[:, 1] < .09) & (fc[:, 0] > .5); cheek = (c[:, 1] < .01) & (np.abs(np.abs(c[:, 0]) - .045) < .012) & (np.abs(c[:, 2] + .04) < .012); neck_c = fc[sel]; mixk = .5 if PINK else .15; tone = mixk * np.median(fc[sel], 0) + (1 - mixk) * np.median(fc[cheek], 0)
base = mp.image_np(mp.diffuse_of(os.path.join(mp.DATA, "skins", PERSON["skin"], PERSON["skin"] + ".mhmat"))); b_ = base[1100:1700, 700:900, :3].reshape(-1, 3); PERSON["tone"] = tuple(float(x) for x in tone / np.median(b_, 0)); print("TONE", np.round(tone, 2), sel.sum())
body, rig, parts = mp.build(NAME, PERSON); mp.TS.bake_targets(body); bpy.context.view_layer.update()
MW = body.matrix_world; ep = [np.array(rig.matrix_world @ rig.data.bones[f"eye.{s}"].head_local) for s in "LR"]; org = (ep[0] + ep[1]) / 2 + np.array([0, -.008, 0]); print("EYES", org.round(3))
W = lambda p: np.asarray(p) * S + org; CUTB = org[2] + C["cut"] * S

high = bpy.data.objects.new("high", hm); bpy.context.scene.collection.objects.link(high); high.data.transform(__import__("mathutils").Matrix.Translation(org) @ __import__("mathutils").Matrix.Scale(S, 4))
act = lambda o: (bpy.ops.object.select_all(action="DESELECT"), o.select_set(True), setattr(bpy.context.view_layer.objects, "active", o))
# ── 脖子往下贴合身体
gi = body.vertex_groups["body"].index; real = {v.index for v in body.data.vertices if any(g.group == gi for g in v.groups)}; bco = [MW @ v.co for v in body.data.vertices]
tree = BVHTree.FromPolygons(bco, [tuple(p.vertices) for p in body.data.polygons if all(i in real for i in p.vertices)]); L = lambda p: (np.array(p) - org) / S
nb = [np.array(rig.matrix_world @ rig.data.bones[n].head_local) for n in ("neck01", "head")]      # 身体脖子的中轴
hv = np.array([v.co for v in high.data.vertices]); lv = (hv - org) / S; isn = (lv[:, 2] < -.104) & (np.hypot(lv[:, 0] / .068, (lv[:, 1] - .10) / .075) < (1.08 if PINK else 1.4))
def src_axis(z): q = lv[isn & (np.abs(lv[:, 2] - z) < .004) & (np.abs(lv[:, 0]) < .06)]; return np.array([(q[:, i].min() + q[:, i].max()) / 2 for i in (0, 1)]) if len(q) > 8 else None
zs = np.linspace(-.170 if not PINK else -.150, -.106, 14); ax_ = [(z, a) for z in zs if (a := src_axis(z)) is not None]; zz = [z for z, _ in ax_]; A_ = np.array([a for _, a in ax_]); fit = [np.polyfit(zz, A_[:, i], 1) for i in (0, 1)]
hits = {}
for i in np.where(isn)[0]:          # 沿水平方向从中轴往外射线，找到身体表面；这样相邻的点不会跳
    l = lv[i]; t = 1 - sm(C["blend"][1], C["blend"][0], l[2])
    if t <= 0: continue
    ctr = W((np.polyval(fit[0], l[2]), np.polyval(fit[1], l[2]), l[2])); dv = hv[i] - ctr; rad = np.hypot(dv[0], dv[1])
    f = (hv[i][2] - nb[0][2]) / (nb[1][2] - nb[0][2]); bc = nb[0] + (nb[1] - nb[0]) * f; dr = Vector((dv[0] / rad, dv[1] / rad, 0)); h = tree.ray_cast(Vector(bc), dr)
    rr = min(h[3], .075 if PINK else .085) if h[0] else .06
    q = Vector(bc) + dr * (rr + (.0022 if PINK else .0006 + .0024 * float(sm(C["cut"], C["cut"] + .02, l[2])))); high.data.vertices[i].co = Vector(hv[i]).lerp(q, float(t))
if not PINK:                        # 原模型的脖子比脸黄一截：从下巴底下开始，把皮肤（头发不动）调到跟脸颊、身体一个颜色
    c_ = co[F].mean(1); at_ = high.data.color_attributes["tint"].data; skinf = (fc[:, 0] > .42) & (fc[:, 0] - fc[:, 2] > .05) & (fc[:, 0] - fc[:, 2] < .42) & (fc[:, 0] >= fc[:, 1]) & (fc[:, 1] > fc[:, 2] - .02)
    allf = np.where(c_[:, 2] < -.07)[0]; ka = kdtree.KDTree(len(allf)); [ka.insert(Vector(c_[i]), int(i)) for i in allf]; ka.balance()
    for i in np.where((lv[:, 2] < -.074) & (np.hypot(lv[:, 0] / .068, (lv[:, 1] - .10) / .075) < 1.5))[0]:
        x, y, z = lv[i]; t = float((1 - sm(-.108, -.084, z + .35 * max(0, .03 - y))) * sm(-.012, .022, y + 3 * max(0, -.118 - z)))
        if t <= 0: continue
        nn = [j for _, j, _ in ka.find_n(Vector(lv[i]), 40)]; sk = [j for j in nn if skinf[j]]
        if len(sk) < 24: continue
        loc = np.median(fc[sk], 0); at_[int(i)].color = (*(1 + (np.clip(tone / loc, .7, 1.9) - 1) * t * min(1, (len(sk) - 24) / 10)), 1)
# ── 减面：脸留细，头发减多
low = high.copy(); low.data = high.data.copy(); low.name = "head"; bpy.context.scene.collection.objects.link(low); act(low); fl = lambda p: (lambda l: abs(l[0]) < .07 and l[1] < .03 and -.10 < l[2] < .045)(L(p.center))
for p in low.data.polygons: p.use_smooth = True
for p in high.data.polygons: p.use_smooth = True
tot = len(low.data.polygons); nf = sum(fl(p) for p in low.data.polygons); print("TRIS", tot, "face", nf)
for want_face, target in ((False, 40000 if PINK else 32000), (True, 22000)):
    for e in low.data.edges: e.select = False
    for v in low.data.vertices: v.select = False
    n = 0
    for p in low.data.polygons: p.select = bool(fl(p) == want_face); n += p.select
    if n > target:
        bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_mode(type="FACE"); bpy.ops.mesh.decimate(ratio=target / n); bpy.ops.object.mode_set(mode="OBJECT")
print("LOW", len(low.data.polygons))
# ── 重新展 UV（脸一张、头发脖子一张），把颜色和法线烤过去
img = next(i for i in bpy.data.images if 0) if False else None
before = set(bpy.data.objects); imgs = set(bpy.data.images); bpy.ops.import_scene.gltf(filepath=GLB)
gl = next(o for o in bpy.data.objects if o not in before and o.type == "MESH"); gm = gl.data.materials[0]
for o in [o for o in bpy.data.objects if o not in before]: bpy.data.objects.remove(o, do_unlink=True)
high.data.materials.clear(); high.data.materials.append(gm); nt = gm.node_tree; bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"); outn = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
src = bsdf.inputs["Base Color"].links[0].from_socket; at = nt.nodes.new("ShaderNodeAttribute"); at.attribute_name = "tint"; mx = nt.nodes.new("ShaderNodeVectorMath"); mx.operation = "MULTIPLY"; nt.links.new(src, mx.inputs[0])
gam = nt.nodes.new("ShaderNodeGamma"); gam.inputs[1].default_value = 2.2; nt.links.new(at.outputs["Color"], gam.inputs[0]); nt.links.new(gam.outputs[0], mx.inputs[1]); em = nt.nodes.new("ShaderNodeEmission"); nt.links.new(mx.outputs[0], em.inputs[0])
tmp = os.path.join(mp.OUT, "tex_" + NAME); low.data.materials.clear(); out_img = {}
for nm in ("gface", "gback"): m = bpy.data.materials.new("bk_" + nm); m.use_nodes = True; low.data.materials.append(m)
for p in low.data.polygons: p.material_index = 0 if fl(p) else 1
act(low); bpy.context.tool_settings.mesh_select_mode = (False, False, True)
for mi in (0, 1):
    for x in (low.data.vertices, low.data.edges): x.foreach_set("select", np.zeros(len(x), bool))
    for p in low.data.polygons: p.select = p.material_index == mi
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=.003, scale_to_bounds=False); bpy.ops.object.mode_set(mode="OBJECT")
sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 1; sc.render.bake.use_selected_to_active = True; sc.render.bake.cage_extrusion = .004; sc.render.bake.max_ray_distance = 0; sc.render.bake.margin = 8
def bake(kind, data, size):
    for m, nm in zip(low.data.materials, ("gface", "gback")):
        i = bpy.data.images.new(f"{nm}_{kind}", size, size, alpha=False, float_buffer=False); i.colorspace_settings.name = "Non-Color" if data else "sRGB"; i.generated_color = (.5, .5, 1, 1) if data else (*(np.median(fc[fc[:, 0] - fc[:, 1] > .24], 0) if nm == "gback" else tone), 1); t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = i; m.node_tree.nodes.active = t; out_img[nm, kind] = i
    bpy.ops.object.select_all(action="DESELECT"); high.select_set(True); low.select_set(True); bpy.context.view_layer.objects.active = low; bpy.ops.object.bake(type="EMIT" if kind == "c" else "NORMAL", use_clear=False)
    for nm in ("gface", "gback"): i = out_img[nm, kind]; i.filepath_raw = f"{tmp}/{nm}_{kind}.png"; i.file_format = "PNG"; i.save()
nt.links.new(em.outputs[0], outn.inputs[0]); bake("c", False, 2048); nt.links.new(bsdf.outputs[0], outn.inputs[0]); bake("n", True, 1024)
bpy.data.objects.remove(high, do_unlink=True)

# ── 眼皮骨挪到这张脸的眼睛上
xi, xo, zi, zo, hu, hd = C["eye"]; xm = (xi + xo) / 2; ltree = BVHTree.FromObject(low, bpy.context.evaluated_depsgraph_get()); R = .020; cen = {}
for s, g in (("L", 1), ("R", -1)):
    zc = (zi + zo) / 2 + (hu - hd) / 2; p = W((g * xm, -.15, zc)); h = ltree.ray_cast(Vector(p), Vector((0, 1, 0)))[0]; cen[s] = np.array(h) + [0, R, 0]
print("EYE SURF", {a: b.round(3).tolist() for a, b in cen.items()}, "LIDCLOSE", round(2 * np.arcsin((hu + hd) * S / 2 / R), 3))
ln = {b.name: (rig.matrix_world @ b.tail_local).z for b in rig.data.bones if b.name.startswith(("orbicularis03", "orbicularis04"))}; top = {s: max((n for n in ln if n.endswith(s)), key=ln.get) for s in "LR"}; bot = {s: min((n for n in ln if n.endswith(s)), key=ln.get) for s in "LR"}
act(rig); bpy.ops.object.mode_set(mode="EDIT"); Mi = rig.matrix_world.inverted()
for s in "LR":
    for n in (top[s], bot[s], f"eye.{s}"):
        b = rig.data.edit_bones[n]; b.use_connect = False
        for q in b.children: q.use_connect = False
        dv = (Mi @ Vector(cen[s])) - b.head; b.head += dv; b.tail += dv
bpy.ops.object.mode_set(mode="OBJECT")
# ── 权重
kd = kdtree.KDTree(len(real)); [kd.insert(bco[i], i) for i in real]; kd.balance(); bn = {g.index: g.name for g in body.vertex_groups if g.name in rig.data.bones}
VG = [[(g.group, g.weight) for g in v.groups] for v in body.data.vertices]      # 先存下来：后面删了头，顶点编号会变
def bw(p):
    acc = {}
    for _, i, d in kd.find_n(p, 4):
        for g_, w_ in VG[i]:
            if g_ in bn: acc[bn[g_]] = acc.get(bn[g_], 0) + w_ / (d + .002)
    t = sum(acc.values()) or 1; return {a: x / t for a, x in acc.items()}
mwid, mz = C["mouth"]; col = None
for v in low.data.vertices:
    x, y, z = L(v.co); ax = abs(x); s = "L" if x > 0 else "R"; w = {}
    if y < .03 and ax < .085:
        u_ = (ax - xm) / ((xo - xi) / 2); dep = max(0, 1 - u_ * u_)
        if dep > 0 and z < .030 and z > -.02:
            line = zi + (zo - zi) * (ax - xi) / (xo - xi); zt, zb = line + hu * dep, line - hd * dep
            w[top[s]] = dep * (float(np.clip((z - zb) / max(zt - zb, 1e-4), 0, 1)) if z < zt else 1 - float(sm(zt, max(C["brow"] - .004, zt + .006), z)))
        if z > .018: w[f"oculi0{1 if ax < xm else 2}.{s}"] = .7 * float(np.exp(-((z - C["brow"]) / .008) ** 2)) * (1 - w.get(top[s], 0)) * float(sm(0, .012, ax))
        band = .0011 + .016 * float(sm(mwid * .80, mwid * 1.5, ax)); j = (1 - float(sm(mz - band, mz + band, z))) * (1 - float(sm(-.01, .06, y)))
        mc = .65 * float(np.exp(-((ax - mwid) ** 2 + (z - mz) ** 2) / .010 ** 2)); 
        if j > .01: w["jaw"] = j * (1 - mc)
        if mc > .02: w[f"levator05.{s}"] = mc
    rest = max(0, 1 - sum(w.values())); t = 1 - float(sm(-.135, -.085, z)); near = np.hypot(x / .068, (y - .10) / .075) < 1.1
    if t > 0 and near:
        for a, q in bw(v.co).items(): w[a] = w.get(a, 0) + rest * t * q
        rest *= 1 - t
    w["head"] = w.get("head", 0) + rest
    for a, q in w.items():
        if q > .004: (low.vertex_groups.get(a) or low.vertex_groups.new(name=a)).add([v.index], float(q), "REPLACE")
low.modifiers.new("a", "ARMATURE").object = rig
if not PINK:                         # 领口边上支出来的碎皮肤
    bm = bmesh.new(); bm.from_mesh(low.data); bmesh.ops.delete(bm, geom=[v for v in bm.verts if (lambda l: -.175 < l[2] < -.118 and np.hypot(l[0], (l[1] - .09)) > .074 and abs(l[0]) > .055)(L(v.co)) and v.link_faces and all(f.material_index == 1 for f in v.link_faces)], context="VERTS"); bm.to_mesh(low.data); bm.free()
# ── 去掉原来的头
bm = bmesh.new(); bm.from_mesh(body.data); bmesh.ops.delete(bm, geom=[v for v in bm.verts if (MW @ v.co).z > org[2] + (-.118 if PINK else -.124) * S and abs((MW @ v.co).x) < .16], context="VERTS"); bm.to_mesh(body.data); bm.free()
sz = parts["suit"]; SM = sz.matrix_world; SN = SM.to_3x3()              # 衣服肩颈处往外撑 4 毫米，给皮肤留余地
for v in sz.data.vertices:
    p = SM @ v.co; t = float(sm(org[2] - .30, org[2] - .22, p.z))
    if t > 0: v.co = SM.inverted() @ (p + (SN @ v.normal).normalized() * .004 * t)
dg = bpy.context.evaluated_depsgraph_get(); dg.update(); st = BVHTree.FromObject(parts["suit"], dg); np_ = 0            # 肩颈处皮肤穿出衣服的，压回衣服里面
for o in (body, low):
    cutv = []; M = o.matrix_world; Mi_ = M.inverted(); N_ = M.to_3x3()
    for v in o.data.vertices:
        p = M @ v.co
        if not (org[2] - .26 < p.z < org[2] - .115 and abs(p.x) < .17): continue
        n = (N_ @ v.normal).normalized(); h, hn, _, d = st.ray_cast(parts["suit"].matrix_world.inverted() @ (p + n * .001), -n, .016)
        if h is None: continue
        np_ += 1
        if o is body: v.co = Mi_ @ (p - n * (d + .003))
        else: cutv.append(v.index)
    if cutv:
        bm = bmesh.new(); bm.from_mesh(o.data); bm.verts.ensure_lookup_table(); bmesh.ops.delete(bm, geom=[bm.verts[i] for i in cutv if (L(bm.verts[i].co)[2] < -.118)], context="VERTS"); bm.to_mesh(o.data); bm.free()
print("JUNK pushed", np_)
# 衣服底下看不见的皮肤直接删掉（离领口、袖口、下摆两圈以内的留着），手臂一动就不会穿出来
M = body.matrix_world; N_ = M.to_3x3(); Si = parts["suit"].matrix_world.inverted(); cov = set()
for v in body.data.vertices:
    p = M @ v.co
    if not (.55 < p.z < org[2] - .10): continue
    n = (N_ @ v.normal).normalized()
    if st.ray_cast(Si @ p, n, .045)[0] is not None: cov.add(v.index)
nb_ = {}
for e in body.data.edges: a_, b_ = e.vertices; nb_.setdefault(a_, []).append(b_); nb_.setdefault(b_, []).append(a_)
for _ in range(2): cov = {i for i in cov if all(j in cov for j in nb_.get(i, []))}
bm = bmesh.new(); bm.from_mesh(body.data); bm.verts.ensure_lookup_table(); bmesh.ops.delete(bm, geom=[bm.verts[i] for i in cov], context="VERTS"); bm.to_mesh(body.data); bm.free(); print("JUNK hidden", len(cov))
if PINK:                             # 原来的颈环碎了，重做一条干净的，顺便盖住接缝
    dg = bpy.context.evaluated_depsgraph_get(); dg.update(); tl, tb = BVHTree.FromObject(low, dg), BVHTree.FromObject(body, dg); vs, fs, ws = [], [], []; n_ = 72; rows = (0, .0015, .0065, .0125, .0175, .019); off = (.0005, .0024, .0028, .0028, .0024, .0005)
    for k in range(n_):
        a_ = 2 * np.pi * k / n_; dr = Vector((np.sin(a_), -np.cos(a_), 0)); col = []
        for h_ in rows:
            z = org[2] - .144 * S + h_ * 1.05 + .010 * (1 - np.cos(a_)) / 2; f_ = (z - nb[0][2]) / (nb[1][2] - nb[0][2]); c_ = Vector(nb[0] + (nb[1] - nb[0]) * f_); o_ = c_ + dr * .085; best = 0
            for t_ in (tl, tb):
                h, _, _, d_ = t_.ray_cast(o_, -dr, .06)
                if h is not None: best = max(best, .085 - d_)
            col.append((c_, best or .05))
        ws.append((dr, col))
    R_ = np.array([[q[1] for q in col] for _, col in ws]); R_ = np.sort(R_, 1)[:, 3]; R_ = np.array([np.median([R_[(k + j) % n_] for j in range(-3, 4)]) for k in range(n_)]); R_ = np.array([np.mean([R_[(k + j) % n_] for j in range(-3, 4)]) for k in range(n_)])
    for k, (dr, col) in enumerate(ws): vs += [tuple(c_ + dr * (R_[k] + off[i])) for i, (c_, _) in enumerate(col)]
    m_ = len(rows); fs = [(k * m_ + i, (k + 1) % n_ * m_ + i, (k + 1) % n_ * m_ + i + 1, k * m_ + i + 1) for k in range(n_) for i in range(m_ - 1)]
    me_ = bpy.data.meshes.new("choker"); me_.from_pydata(vs, [], fs); me_.uv_layers.new(name="UVMap"); ck = bpy.data.objects.new("choker", me_); sc.collection.objects.link(ck)
    for i, v in enumerate(me_.vertices):
        for a, q in bw(v.co).items(): (ck.vertex_groups.get(a) or ck.vertex_groups.new(name=a)).add([i], float(q), "REPLACE")
    ck.modifiers.new("a", "ARMATURE").object = rig; mp.material(ck, "choke", mp.save_np(np.full((8, 8, 3), (.045, .045, .055), np.float32), tmp + "/choke.png"), rough=.45)
for q in ("hair", "brow", "lash", "eyes", "teeth"):
    if q in parts: bpy.data.objects.remove(parts.pop(q), do_unlink=True)
mats = []
for nm, rg in (("gface", .50), ("gback", .46)):
    o = bpy.data.objects.new("t", bpy.data.meshes.new("t")); mats.append(mp.material(o, nm, out_img[nm, "c"], None if PINK and nm == "gback" else out_img[nm, "n"], rough=rg, sss=.2 if nm == "gface" else 0)); bpy.data.objects.remove(o)
idx = [p.material_index for p in low.data.polygons]; low.data.materials.clear(); [low.data.materials.append(m) for m in mats]
for p, i in zip(low.data.polygons, idx): p.material_index = i
if PV:
    sc.cycles.samples = 24; sc.cycles.use_denoising = True; w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (.62, .62, .64, 1)
    cam = bpy.data.cameras.new("c"); kk = bpy.data.objects.new("c", cam); sc.collection.objects.link(kk); sc.camera = kk; cam.lens = 85; sc.render.resolution_x = sc.render.resolution_y = 560; tg = Vector((0, 0, org[2] - .06))
    for tag, d, dist, pose in (("a", (0, -1, 0), 1.15, 0), ("b", (-.75, -.7, .05), 1.15, 0), ("c", (.75, -.7, .05), 1.15, 0), ("d", (0, 1, .1), 1.3, 0), ("e", (0, -1, 0), 1.0, 1)):
        if pose:
            from mathutils import Matrix
            for s in "LR":
                pb = rig.pose.bones[top[s]]; h = pb.bone.head_local; pb.matrix = Matrix.Translation(h) @ Matrix.Rotation(2 * np.arcsin((hu + hd) * S / 2 / R), 4, "X") @ Matrix.Translation(-h) @ pb.bone.matrix_local
            pb = rig.pose.bones["jaw"]; h = pb.bone.head_local; pb.matrix = Matrix.Translation(h) @ Matrix.Rotation(.10, 4, "X") @ Matrix.Translation(-h) @ pb.bone.matrix_local
        kk.location = tg + Vector(d).normalized() * dist; kk.rotation_euler = (tg - kk.location).to_track_quat("-Z", "Y").to_euler(); sc.render.filepath = f"{PV}_{tag}.png"; bpy.ops.render.render(write_still=True)
    for pb in rig.pose.bones: pb.matrix_basis.identity()
mp.export(NAME, body, rig, parts, groups={"solid": [body, low] + ([ck] if PINK else []) + [parts[q] for q in ("suit", "shoes") if q in parts]})
