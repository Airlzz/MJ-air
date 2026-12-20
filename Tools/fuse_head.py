"""把没有骨骼的模型（man-base-mesh 大胡子）的头，接到生成的、有骨骼有衣服的身体上。
blender -b --python Tools/fuse_head.py -- <MakeHuman data> <输出目录> <man-base-mesh 目录> [preview 图片前缀]"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh, numpy as np
from mathutils import Vector, kdtree
from mathutils.bvhtree import BVHTree
import make_people as mp
SRC = mp.rest[0]; PV = mp.rest[1] if len(mp.rest) > 1 else None; NAME = "seat3_beard"; T = SRC + "/textures/"
EYE_SRC, SCALE = np.array([0, -.070, 1.7332]), .92       # 原模型两眼中点（米，已居中）
CUT_D, BLEND_D = .176, .098                                # 接缝在两眼下方多少米；从 BLEND 往下逐渐贴到身体皮肤上

# ── 先读头，量脖子肤色，让身体跟它一致
bpy.ops.wm.obj_import(filepath=SRC + "/Man_test_4.obj"); src = bpy.context.selected_objects[0]; bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
me = src.data; n = len(me.vertices); co = np.empty(n * 3, np.float32); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3); co[:, 0] -= (co[:, 0].min() + co[:, 0].max()) / 2; co /= 100
uv = np.empty(len(me.loops) * 2, np.float32); me.uv_layers[0].data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
faces = [tuple(p.vertices) for p in me.polygons]; fuv = [uv[list(p.loop_indices)] for p in me.polygons]; fm = [p.material_index for p in me.polygons]
skin = mp.image_np(T + "Body_D2.tga.png"); px = lambda u: skin[np.clip((u[:, 1] * 2048).astype(int), 0, 2047), np.clip((u[:, 0] * 2048).astype(int), 0, 2047), :3]
neck = np.concatenate([px(u) for f, u, m in zip(faces, fuv, fm) if m == 3 and 1.52 < co[list(f)][:, 2].mean() < 1.58 and abs(co[list(f)][:, 0]).mean() < .07])
P = dict(mp.PEOPLE["seat3_qiang"]); base = mp.image_np(mp.diffuse_of(os.path.join(mp.DATA, "skins", P["skin"], P["skin"] + ".mhmat"))); b_ = base[1100:1700, 700:900, :3].reshape(-1, 3)
P["tone"] = tuple(float(x) for x in np.median(neck, 0) / np.median(b_, 0)); print("TONE", np.round(P["tone"], 2), "neck", np.round(np.median(neck, 0), 2))
bpy.data.objects.remove(src, do_unlink=True)

body, rig, parts = mp.build(NAME, P); mp.TS.bake_targets(body); bpy.context.view_layer.update()
eyes = [rig.matrix_world @ rig.data.bones[f"eye.{s}"].head_local for s in "LR"]; mid = np.array((eyes[0] + eyes[1]) / 2); CUT, BLEND = mid[2] - CUT_D, mid[2] - BLEND_D; print("EYES", np.round(mid, 3))
new = (co - EYE_SRC) * SCALE + mid

# ── 身体表面（只取真正的皮肤，不要辅助几何）
gi = body.vertex_groups["body"].index; MW = body.matrix_world; real = {v.index for v in body.data.vertices if any(g.group == gi for g in v.groups)}
bco = [MW @ v.co for v in body.data.vertices]; tree = BVHTree.FromPolygons(bco, [tuple(p.vertices) for p in body.data.polygons if all(i in real for i in p.vertices)])
kd = kdtree.KDTree(len(real)); [kd.insert(bco[i], i) for i in real]; kd.balance()
bn = {g.index: g.name for g in body.vertex_groups if g.name in rig.data.bones}
def weights(p, k=4):
    acc = {}
    for _, i, d in kd.find_n(Vector(p), k):
        for g in body.data.vertices[i].groups:
            if g.group in bn: acc[bn[g.group]] = acc.get(bn[g.group], 0) + g.weight / (d + .002)
    t = sum(acc.values()) or 1; return {a: x / t for a, x in acc.items() if x / t > .01}

def is_eye(f, u, m): c = new[list(f)].mean(0); return m == 3 and .25 < u[:, 0].mean() < .35 and u[:, 1].mean() > .89 and c[2] > 1.45
def make(name, pick, rigid=None, blend=False):
    ids = [i for i in range(len(faces)) if pick(i)]; used = sorted({v for i in ids for v in faces[i]}); ix = {v: k for k, v in enumerate(used)}; pts = [Vector(new[v]) for v in used]
    if blend:
        for k, p in enumerate(pts):
            t = min(1, max(0, (BLEND - p.z) / (BLEND - CUT - .012)))
            if t > 0:
                q, nrm, _, _ = tree.find_nearest(p)
                if q: pts[k] = p.lerp(q + nrm * .0012, t * t * (3 - 2 * t))
    m = bpy.data.meshes.new(name); m.from_pydata(pts, [], [tuple(ix[v] for v in faces[i]) for i in ids]); l = m.uv_layers.new(name="UVMap"); l.data.foreach_set("uv", np.concatenate([fuv[i] for i in ids]).ravel()); m.validate()
    o = bpy.data.objects.new(name, m); bpy.context.scene.collection.objects.link(o)
    for k, p in enumerate(pts):
        w = rigid(p) if rigid else weights(p)
        for a, x in w.items(): (o.vertex_groups.get(a) or o.vertex_groups.new(name=a)).add([k], x, "REPLACE")
    o.modifiers.new("a", "ARMATURE").object = rig; return o
zc = [new[list(f)].mean(0) for f in faces]
class _P:
    def __init__(s, c): s.co = Vector(c)
eye_pts = [_P(new[v]) for i in range(len(faces)) if is_eye(faces[i], fuv[i], fm[i]) for v in faces[i]]
head = make("head", lambda i: fm[i] == 3 and not is_eye(faces[i], fuv[i], fm[i]) and zc[i][2] > CUT and (abs(zc[i][0]) < .088 or zc[i][2] > mid[2] - .075), blend=True)
# 眼皮：按绕眼球的仰角给上/下眼皮骨分权重，转动骨头就能合眼
hv = head.data.vertices; cnt = 0
for e, s in zip(eyes, "LR"):
    ln = {b.name: (rig.matrix_world @ b.tail_local).z for b in rig.data.bones if b.name in (f"orbicularis03.{s}", f"orbicularis04.{s}")}; top = max(ln, key=ln.get); bot = min(ln, key=ln.get)
    ex = float(np.mean([p.x for p in (v.co for v in eye_pts) if (p.x > 0) == (s == "L")]))
    for v in hv:
        dx, dy, dz = v.co.x - ex, v.co.y - e.y, v.co.z - e.z; r = (dx * dx + dy * dy + dz * dz) ** .5
        if abs(dx) > .021 or r > .030 or dy > 0: continue
        a = np.arctan2(dz, -dy); side = max(0, 1 - (abs(dx) / .021) ** 2.5)
        w = side * (1 if a < .30 else max(0, 1 - (a - .30) / .24)) if a > .02 else side * max(0, 1 + (a + .02) / .5) * (a > -.5)
        if w < .02: continue
        cnt += 1
        for q in v.groups: q.weight *= 1 - w
        nme = top if a > .02 else bot; (head.vertex_groups.get(nme) or head.vertex_groups.new(name=nme)).add([v.index], w, "ADD")
print("LIDS", cnt)
eye = make("eyeballs", lambda i: is_eye(faces[i], fuv[i], fm[i]), rigid=lambda p: {"eye.L" if p.x > 0 else "eye.R": 1.0})
hair = make("hairtop", lambda i: fm[i] == 0, rigid=lambda p: {"head": 1.0}); beard = make("beard", lambda i: fm[i] == 1)
bpy.context.view_layer.objects.active = body
bm = bmesh.new(); bm.from_mesh(body.data); bm.verts.ensure_lookup_table()          # 去掉原来的头
bmesh.ops.delete(bm, geom=[v for v in bm.verts if (MW @ v.co).z > CUT + .030 and abs((MW @ v.co).x) < .16], context="VERTS"); bm.to_mesh(body.data); bm.free()
for k in ("hair", "brow", "lash", "eyes", "teeth"): bpy.data.objects.remove(parts.pop(k), do_unlink=True)

# ── 材质
tmp = os.path.join(mp.OUT, "tex_" + NAME); spec = mp.image_np(T + "Body_S2.tga.png")[..., :3].mean(-1)
nm = mp.image_np(T + "Body_N2.tga.png")[..., :3]; nm[..., 1] = 1 - nm[..., 1]                                  # 3ds Max 的法线绿通道相反
c = mp.save_np(skin[..., :3], tmp + "/bhead.png"); ni = mp.save_np(nm, tmp + "/bhead_n.png", True, 1024); ro = np.clip(.64 - spec * .5, .42, .66); ri = mp.save_np(np.repeat(ro[..., None], 3, 2), tmp + "/bhead_r.png", True, 1024)
mp.material(head, "bhead", c, ni, rough_img=ri, sss=.2); mp.material(eye, "eyes", c, rough=.1)
for o, key, a, b in ((hair, "hair", "hair_01_c", "hair_01_alpha"), (beard, "bear", "haer-1", "haer-1A")):
    rgb = mp.image_np(T + a + ".tga.png")[..., :3]; al = mp.image_np(T + b + ".tga.png")[..., :3].mean(-1, keepdims=True); rgb = rgb * .9 + np.array((.045, .036, .03)) * .6
    al = np.clip(al * (2.6 if key == "hair" else 1.5), 0, 1)        # 远看时细发丝会被平均掉，先加浓
    im = mp.save_np(np.concatenate([rgb, al], 2).astype(np.float32), f"{tmp}/{key}.png"); mp.save_np(np.repeat(al, 3, 2), f"{tmp}/{key}_a.png", True); mp.material(o, key, im, rough=.55, alpha=True)

if PV:
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.cycles.use_denoising = True; w = bpy.data.worlds.new("w"); sc.world = w; w.node_tree.nodes["Background"].inputs[0].default_value = (.62, .62, .64, 1)
    cam = bpy.data.cameras.new("c"); k = bpy.data.objects.new("c", cam); sc.collection.objects.link(k); sc.camera = k; cam.lens = 85; sc.render.resolution_x = sc.render.resolution_y = 480
    for tag, loc in (("a", (0, -1.15, 1.5)), ("b", (-.85, -.8, 1.55))):
        k.location = loc; k.rotation_euler = (Vector((0, -.03, 1.46)) - k.location).to_track_quat("-Z", "Y").to_euler(); sc.render.filepath = f"{PV}_{tag}.png"; bpy.ops.render.render(write_still=True)
mp.export(NAME, body, rig, parts, groups={"solid": [body, head, eye] + [parts[q] for q in ("suit", "shoes") if q in parts], "hair": [hair], "beard": [beard]})
