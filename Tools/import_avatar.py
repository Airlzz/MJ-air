"""导入第三方写实人物（Mixamo 骨骼 + ARKit 表情形变的 FBX）→ 游戏用 USDZ。
blender -b --python Tools/import_avatar.py -- <fbx> <textures 目录> <输出.usdz> [preview 图片]
骨骼改成游戏动作系统认的名字；表情形变换算成“平移骨”：骨头沿主方向移动，顶点按形变量占权重。"""
import bpy, sys, os
import numpy as np
from mathutils import Vector
FBX, TEX, OUT, *rest = sys.argv[sys.argv.index("--") + 1:]
PV = rest[0] if rest else None; BASE = os.path.splitext(OUT)[0]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.fbx(filepath=FBX)
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE"); rig.animation_data_clear()
for b in rig.pose.bones: b.matrix_basis.identity()
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
bpy.context.view_layer.update()
def act(o): bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o

# ── 角膜那层是从照片拍扁投影的模糊眼睛，去掉，露出清晰的眼球
for o in [m for m in meshes if "Cornea" in m.name]: meshes.remove(o); bpy.data.objects.remove(o, do_unlink=True)

# ── 表情形变 → 平移骨
MORPH = {"Blink": ["eyeBlinkLeft", "eyeBlinkRight"], "JawOpen": ["jawOpen"], "SmileL": ["mouthSmileLeft"], "SmileR": ["mouthSmileRight"], "BrowUp": ["browInnerUp"]}
K = 4.0                                     # 骨头走 K 倍路程、权重缩到 1/K，多个表情叠加也不会超过 1
def co(block, n): a = np.empty(n * 3, np.float32); block.foreach_get("co", a); return a.reshape(-1, 3)
morphs = {}
for name, keys in MORPH.items():
    best = None; per = {}
    for o in meshes:
        if not o.data.shape_keys: continue
        kb = o.data.shape_keys.key_blocks; n = len(o.data.vertices); R = np.array(o.matrix_world.to_3x3()); d = np.zeros((n, 3), np.float32)
        for k in keys:
            if k in kb: d += (co(kb[k].data, n) - co(kb["Basis"].data, n)) @ R.T
        if np.abs(d).max() > 1e-5: per[o.name] = d
    h = per["AvatarHead"]; L = np.linalg.norm(h, axis=1); big = L > .7 * L.max(); D = h[big].mean(0); D *= L.max() / np.linalg.norm(D)
    head = bpy.data.objects["AvatarHead"]; pts = co(head.data.shape_keys.key_blocks["Basis"].data, len(h)) @ np.array(head.matrix_world.to_3x3()).T + np.array(head.matrix_world.translation)
    w = {o: np.clip(d @ D / (D @ D), 0, 1) for o, d in per.items()}; err = np.linalg.norm(h - w["AvatarHead"][:, None] * D, axis=1).max()
    morphs[name] = dict(D=D * K, at=pts[big].mean(0), w={o: x / K for o, x in w.items()}); print("MORPH", name, "mm", (D * 1000).round(1), "残差mm", round(float(err) * 1000, 1))

for o in meshes:
    act(o)
    if o.data.shape_keys: bpy.ops.object.shape_key_remove(all=True)
act(rig); bpy.ops.object.mode_set(mode="EDIT"); eb = rig.data.edit_bones; inv = rig.matrix_world.inverted()
for n, m in morphs.items():
    a, D = Vector(m["at"].tolist()), Vector(m["D"].tolist())
    b = eb.new("Morph" + n); b.head = inv @ a; b.tail = inv @ (a + D); b.parent = eb["Head"]
    e = eb.new("MorphEnd" + n); e.head = inv @ (a + D); e.tail = inv @ (a + D * 1.3); e.parent = b
bpy.ops.object.mode_set(mode="OBJECT")
for n, m in morphs.items():
    for on, w in m["w"].items():
        o = bpy.data.objects[on]; g = o.vertex_groups.new(name="Morph" + n)
        for i in np.nonzero(w > .004)[0]:
            v = o.data.vertices[int(i)]
            for q in v.groups: q.weight -= float(w[i]) * (q.weight if o.vertex_groups[q.group].name.startswith("Morph") is False else 0)
            g.add([int(i)], float(w[i]), "REPLACE")

# ── 贴图与材质
def img(name, data=False):
    i = bpy.data.images.load(os.path.join(TEX, name), check_existing=True)
    if data: i.colorspace_settings.name = "Non-Color"
    return i
def adjust(name, fn, out):
    i = img(name); a = np.empty(i.size[0] * i.size[1] * 4, np.float32); i.pixels.foreach_get(a); a = a.reshape(-1, 4); a[:, :3] = np.clip(fn(a[:, :3]), 0, 1)
    n = bpy.data.images.new(out, i.size[0], i.size[1]); n.pixels.foreach_set(a.ravel()); n.filepath_raw = os.path.join(os.path.dirname(OUT), out); n.file_format = "PNG"; n.save(); return n
rng = np.random.default_rng(1)
suit = adjust("ARARAT_Color_1K.jpeg", lambda c: np.where(c.mean(1, keepdims=True) < .3, c * np.array([1.0, 1.05, 1.22]) * 1.35 + .018 + rng.normal(size=(len(c), 1)) * .010, c * .93), "suit_fix.png")   # 纯黑会糊成一团：提成藏青，加一点织物颗粒
def mat(o, name, color, normal=None, rough=.6, alpha=False, flat=None):
    m = bpy.data.materials.new(name); nt = m.node_tree; b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"); b.inputs["Metallic"].default_value = 0; b.inputs["Roughness"].default_value = rough
    if color:
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = color; nt.links.new(t.outputs[0], b.inputs["Base Color"])
        if alpha: nt.links.new(t.outputs[1], b.inputs["Alpha"])
    else: b.inputs["Base Color"].default_value = flat
    if normal:
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = normal; nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(t.outputs[0], nm.inputs["Color"]); nt.links.new(nm.outputs[0], b.inputs["Normal"])
    o.data.materials.clear(); o.data.materials.append(m)
    for p in o.data.polygons: p.material_index = 0; p.use_smooth = True
for o in meshes:
    n = o.name
    if n == "AvatarHead": mat(o, "skinhead", img("AvatarHeadMale_Color_1K.jpeg"), img("AvatarHeadMale_Normal1_1K.jpeg", True), .52)
    elif n == "AvatarBody": mat(o, "skinbody", img("AvatarBodyMale_Color_1K.jpeg"), img("AvatarBodyMale_Normal1_1K.jpeg", True), .56)
    elif n == "outfit": mat(o, "suit", suit, img("ARARAT_Normal_1K.jpeg", True), .78)
    elif "Eyeball" in n: mat(o, "eyes", img("AvatarEyes_Color_512.jpeg"), None, .10)
    elif "Teeth" in n: mat(o, "teeth", img("AvatarTeeth_Color_1K.jpeg"), img("AvatarTeeth_Normal1_1K.jpeg", True), .3)
    elif n == "AvatarEyelashes": mat(o, "cilia", None, None, .7, flat=(.012, .009, .008, 1))
    elif n == "glasses": mat(o, "glasses", img("glasses_10_Color_256.png"), None, .12, alpha=True)
g = img("glasses_10_Color_256.png"); a = np.empty(256 * 256 * 4, np.float32); g.pixels.foreach_get(a); a = a.reshape(-1, 4); print("GLASS alpha", np.unique(a[:, 3].round(2))[:12]); a[:, :3] = a[:, 3:]; a[:, 3] = 1
n = bpy.data.images.new("ga", 256, 256, alpha=False); n.pixels.foreach_set(a.ravel()); n.filepath_raw = BASE + "_glas.png"; n.file_format = "PNG"; n.save()

# ── 骨骼改名
ren = {"Hips": "Pelvis", "Spine": "Spine", "Spine1": "Spine1", "Spine2": "Spine2", "Neck": "Neck", "Head": "Head", "LeftEye": "LEye", "RightEye": "REye"}
for S, s in (("Left", "L"), ("Right", "R")):
    for x, y in (("Shoulder", "Clavicle"), ("Arm", "UpperArm"), ("ForeArm", "Forearm"), ("Hand", "Hand"), ("UpLeg", "Thigh"), ("Leg", "Calf"), ("Foot", "Foot")): ren[S + x] = f"{s} {y}"
    for k, f in enumerate(("Thumb", "Index", "Middle", "Ring", "Pinky")):
        for j in (1, 2, 3): ren[f"{S}Hand{f}{j}"] = f"{s} Finger{k}" + ("" if j == 1 else str(j - 1))
for o in meshes:
    act(o); bpy.ops.object.vertex_group_limit_total(limit=4); bpy.ops.object.vertex_group_normalize_all(lock_active=False); o.data.uv_layers[0].name = "UVMap"
for a, b in ren.items(): rig.data.bones[a].name = "Bip01 " + b
for o in meshes:
    for g in o.vertex_groups:
        if g.name in ren: g.name = "Bip01 " + ren[g.name]

if PV:
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; p = bpy.context.preferences.addons["cycles"].preferences; p.compute_device_type = "METAL"; p.get_devices(); sc.cycles.device = "GPU"; sc.cycles.samples = 32; sc.cycles.use_denoising = True
    w = bpy.data.worlds.new("w"); sc.world = w; w.node_tree.nodes["Background"].inputs[0].default_value = (.6, .6, .62, 1); w.node_tree.nodes["Background"].inputs[1].default_value = .6
    l = bpy.data.lights.new("k", "AREA"); l.size = 1; l.energy = 30; lo = bpy.data.objects.new("k", l); sc.collection.objects.link(lo); lo.location = (-.9, -1.4, 2.4); lo.rotation_euler = (Vector((0, 0, 1.65)) - lo.location).to_track_quat("-Z", "Y").to_euler()
    c = bpy.data.cameras.new("c"); co_ = bpy.data.objects.new("c", c); sc.collection.objects.link(co_); sc.camera = co_; c.lens = 85; co_.location = (.16, -1.0, 1.68); co_.rotation_euler = (Vector((0, 0, 1.66)) - co_.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.resolution_x, sc.render.resolution_y = 420, 480
    for tag, ks in (("rest", {}), ("blink", {"Blink": 1}), ("talk", {"JawOpen": .6}), ("smile", {"SmileL": .8, "SmileR": .8, "BrowUp": .4})):
        for m in morphs:
            pb = rig.pose.bones["Morph" + m]; e = rig.data.bones["MorphEnd" + m]; pb.location = Vector((0, rig.data.bones["Morph" + m].length * ks.get(m, 0), 0))
        sc.render.filepath = f"{PV}_{tag}.png"; bpy.ops.render.render(write_still=True)
    for m in morphs: rig.pose.bones["Morph" + m].location = (0, 0, 0)

bpy.ops.object.select_all(action="DESELECT")
for o in meshes: o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]; bpy.ops.object.join(); body = bpy.context.view_layer.objects.active; body.name = "solid"
for o in list(bpy.data.objects):
    if o not in (body, rig): bpy.data.objects.remove(o, do_unlink=True)
props = bpy.ops.wm.usd_export.get_rna_type().properties.keys()
opts = dict(filepath=OUT, export_materials=True, export_textures=True, export_armatures=True, export_animation=False, only_deform_bones=False, generate_preview_surface=True, export_uvmaps=True, export_normals=True, convert_scene_units="METERS", export_hair=False, export_shapekeys=False, relative_paths=True)
bpy.ops.wm.usd_export(**{k: v for k, v in opts.items() if k in props}); print("EXPORTED", len(body.data.vertices), "verts", len(rig.data.bones), "bones", os.path.getsize(OUT) // 1024, "KB")
