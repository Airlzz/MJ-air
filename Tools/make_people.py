"""随机生成亚洲素人（MakeHuman / MPFB，CC0 素材；不对应任何真实人物）→ 带骨骼的 USDZ。
blender -b --python Tools/make_people.py -- <素材 data 目录> <输出目录> [preview]"""
import bpy, sys, os, math, random, json
import numpy as np
from mathutils import Vector, Matrix
DATA, OUT, *rest = sys.argv[sys.argv.index("--") + 1:]
PREVIEW = "preview" in rest; ONLY = [a for a in rest if a != "preview"]
os.makedirs(OUT, exist_ok=True)
import importlib
mod = next(m for m in sys.modules if m.endswith(".mpfb") or m == "mpfb")
HS = importlib.import_module(mod + ".services.humanservice").HumanService
TS = importlib.import_module(mod + ".services.targetservice").TargetService
TDIR = os.path.join(os.path.dirname(sys.modules[mod].__file__), "data", "targets")

# 四位牌友：年龄、胖瘦、脸型各不相同；seed 决定五官，换个数字就是另一个人
PEOPLE = {
    "seat0_me":    dict(seed=21, tone=(1.0, .955, .91), g=1.0, age=.545, weight=.50, muscle=.52, height=.52, skin="young_asian_male",      hair="short04", suit="male_casualsuit01", shoes="shoes05", tint=(.62, .66, .70), brow="eyebrow008", hairc=(.045, .038, .034)),
    "seat1_wang":  dict(seed=5, tone=(.99, .93, .875),  g=1.0, age=.735, weight=.72, muscle=.46, height=.42, skin="middleage_asian_male",  hair="short02", suit="male_casualsuit03", shoes="shoes01", tint=(.30, .34, .40), brow="eyebrow012", hairc=(.17, .165, .16)),
    "seat2_li":    dict(seed=12, tone=(1.03, .99, .955), detail=1.0, g=0.0, age=.585, weight=.57, muscle=.42, height=.46, skin="middleage_asian_female", hair="ponytail01", suit="female_casualsuit01", shoes="shoes03", tint=(.58, .33, .36), brow="eyebrow011", hairc=(.05, .036, .03)),
    "seat3_qiang": dict(seed=33, tone=(1.03, .985, .935), g=1.0, age=.525, weight=.46, muscle=.56, height=.56, skin="young_asian_male",      hair="short02", suit="male_casualsuit05", shoes="shoes05", tint=(.30, .33, .30), brow="eyebrow004", hairc=(.04, .034, .03)),
}

def image_np(path):
    im = bpy.data.images.load(path); a = np.empty(im.size[0] * im.size[1] * 4, np.float32); im.pixels.foreach_get(a); r = a.reshape(im.size[1], im.size[0], 4).copy(); bpy.data.images.remove(im); return r
def save_np(a, name, data=False, size=None):
    h, w = a.shape[:2]; im = bpy.data.images.new(os.path.basename(name), w, h, alpha=True)
    if data: im.colorspace_settings.name = "Non-Color"
    if a.shape[2] == 3: a = np.concatenate([a, np.ones((h, w, 1), np.float32)], 2)
    im.pixels.foreach_set(a.astype(np.float32).ravel())
    if size and size < w: im.scale(size, int(h * size / w))
    im.filepath_raw = name; im.file_format = "PNG"; im.save(); return im
def blur(a, r):
    k = np.ones(2 * r + 1, np.float32) / (2 * r + 1)
    for ax in (0, 1):
        p = [(0, 0)] * a.ndim; p[ax] = (r + 1, r); c = np.cumsum(np.pad(a, p, mode="edge"), axis=ax, dtype=np.float64)
        n = a.shape[ax]; a = ((np.take(c, range(2 * r + 1, 2 * r + 1 + n), ax) - np.take(c, range(0, n), ax)) / (2 * r + 1)).astype(np.float32)
    return a
def normal_from(h, k):
    gx = np.roll(h, -1, 1) - np.roll(h, 1, 1); gy = np.roll(h, -1, 0) - np.roll(h, 1, 0)
    n = np.stack([-gx * k, -gy * k, np.ones_like(h)], -1); return n / np.linalg.norm(n, axis=-1, keepdims=True) * .5 + .5

def material(o, name, color, normal=None, rough=.6, rough_img=None, alpha=None, sss=0):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    def tex(im, data):
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = im
        if data: im.colorspace_settings.name = "Non-Color"
        return t
    t = tex(color, False); nt.links.new(t.outputs[0], b.inputs["Base Color"]); b.inputs["Roughness"].default_value = rough; b.inputs["Metallic"].default_value = 0
    if rough_img: nt.links.new(tex(rough_img, True).outputs[0], b.inputs["Roughness"])
    if alpha: nt.links.new(t.outputs["Alpha"], b.inputs["Alpha"])
    if normal:
        nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tex(normal, True).outputs[0], nm.inputs["Color"]); nt.links.new(nm.outputs[0], b.inputs["Normal"])
    if sss and PREVIEW: b.inputs["Subsurface Weight"].default_value = sss; b.inputs["Subsurface Radius"].default_value = (.012, .005, .003); b.inputs["Subsurface Scale"].default_value = 1
    o.data.materials.clear(); o.data.materials.append(m)
    for p in o.data.polygons: p.material_index = 0; p.use_smooth = True
    return m

def find(d, ext): return next(os.path.join(d, f) for f in sorted(os.listdir(d)) if f.endswith(ext))
def diffuse_of(mhmat):
    for l in open(mhmat, errors="ignore"):
        if l.strip().startswith("diffuseTexture"): return os.path.normpath(os.path.join(os.path.dirname(mhmat), l.split(None, 1)[1].strip()))

def face_random(body, r):
    """五官随机：每对 decr/incr 目标里随机一边，幅度不大，保证像普通人。"""
    pairs = {}
    for part in ("nose", "mouth", "cheek", "chin", "head", "forehead", "eyes", "ears", "eyebrows"):
        for f in sorted(os.listdir(os.path.join(TDIR, part))):
            if not f.endswith(".target.gz"): continue
            n = f[:-10]
            if n[:2] in ("l-", "r-"): n = n[2:]; side = True
            else: side = False
            for a, b in (("decr", "incr"), ("down", "up"), ("in", "out"), ("concave", "convex"), ("backward", "forward"), ("compress", "uncompress")):
                for s in (a, b):
                    if n.endswith("-" + s): pairs.setdefault((part, n[:-len(s) - 1], side, (a, b)), set()).add(s)
    skip = ("trans-in", "head-trans", "head-angle", "nubian", "mouth-trans", "nose-trans", "eye-trans", "head-age", "head-fat", "cleft", "jaw-drop", "ears-trans", "head-back")
    for (part, stem, side, (a, b)), have in sorted(pairs.items()):
        if any(q in stem for q in skip) or len(have) < 2: continue
        v = max(-1, min(1, r.gauss(0, .21)))
        if abs(v) < .06: continue
        for pre in (("l-", "r-") if side else ("",)):
            TS.load_target(body, os.path.join(TDIR, part, f"{pre}{stem}-{b if v > 0 else a}.target.gz"), weight=abs(v))
    shape = r.choice(["head-oval", "head-round", "head-square", "head-rectangular", "head-diamond"]); TS.load_target(body, os.path.join(TDIR, "head", shape + ".target.gz"), weight=r.uniform(.2, .6))
    for e in ("l", "r"): TS.load_target(body, os.path.join(TDIR, "eyes", e + "-eye-epicanthus-in.target.gz"), weight=r.uniform(.3, .7))

def build(name, P):
    bpy.ops.wm.read_factory_settings(use_empty=True) if False else None
    for o in list(bpy.data.objects): bpy.data.objects.remove(o, do_unlink=True)
    r = random.Random(P["seed"]); rng = np.random.default_rng(P["seed"]); tmp = os.path.join(OUT, "tex_" + name); os.makedirs(tmp, exist_ok=True)
    macro = TS.get_default_macro_info_dict(); macro.update(gender=P["g"], age=P["age"], weight=P["weight"], muscle=P["muscle"], height=P["height"], proportions=.55, race={"asian": 1.0, "caucasian": 0.0, "african": 0.0})
    body = HS.create_human(macro_detail_dict=macro); body.name = name
    face_random(body, r)
    rig = HS.add_builtin_rig(body, "default"); rig = rig or body.parent
    A = lambda kind, folder: HS.add_mhclo_asset(find(os.path.join(DATA, kind, folder), ".mhclo"), body, asset_type=kind.capitalize(), subdiv_levels=0)
    parts = {"suit": A("clothes", P["suit"]), "hair": A("hair", P["hair"]), "eyes": A("eyes", "low-poly"), "brow": A("eyebrows", P["brow"]), "lash": A("eyelashes", "eyelashes01")}
    parts["shoes"] = A("clothes", P["shoes"])
    try: parts["teeth"] = A("teeth", "teeth_base")
    except Exception as e: print("teeth", e)
    # —— 皮肤：照片级皮肤贴图 + 由贴图细节推出的毛孔法线 + 分区粗糙度
    sk = image_np(diffuse_of(os.path.join(DATA, "skins", P["skin"], P["skin"] + ".mhmat"))); rgb = sk[..., :3]; lum = rgb.mean(-1); n = lum.shape[0]
    pore = blur(rng.normal(size=(n, n)).astype(np.float32), 1); detail = lum - blur(lum, 5)
    low = blur(rgb, 40); T_ = np.array(P["tone"], np.float32)
    blotch = blur(rng.normal(size=(n, n)).astype(np.float32), 14); blotch /= blotch.std()
    rgb = low + (rgb - low) * P.get("detail", 1.22)                                         # 五官、纹理对比加强，去掉美颜感
    rgb = rgb * T_ * (1 + .020 * blotch[..., None] * np.array([.6, 1.2, 1.2], np.float32)) * (1 + pore[..., None] * .045)
    rgb = np.clip(rgb, 0, 1)
    h_ = blur(detail, 1) * 1.0 + pore * .010
    color = save_np(rgb, tmp + "/skin.png"); nrm = save_np(normal_from(h_, 7), tmp + "/skin_n.png", True, 1024)
    red = np.clip((rgb[..., 0] - rgb[..., 1]) * 2.2 - .35, 0, 1); ro = np.clip(.54 + pore * .03 - red * .10, .36, .62); ro_i = save_np(np.repeat(ro[..., None], 3, 2), tmp + "/skin_r.png", True, 1024)
    material(body, "skin", color, nrm, rough_img=ro_i, sss=.25)
    # —— 衣服：换色、去掉胸前的标志
    for key in [k for k in ("suit", "shoes") if k in parts]:
        o = parts[key]; d = os.path.join(DATA, "clothes", P[key]); a = image_np(diffuse_of(find(d, ".mhmat"))); c = a[..., :3]
        if key == "suit":
            l = c.mean(-1); nn = l.shape[0]; yy, xx = np.mgrid[0:nn, 0:nn] / nn      # yy 从图片底部算起
            if "casualsuit02" in P["suit"] or P["suit"] == "female_casualsuit01":     # T 恤：整块重染，标志和橙边一起盖掉
                m = (yy > .59) | ((xx > .715) if "female" not in P["suit"] else ((xx > .715) & (yy > .12) & (yy < .46)))
                plain = (c[..., 2] > c[..., 0] * 1.8); shade = np.where(plain, l / max(np.median(l[plain & m]), .05), 1)
            elif P["suit"] == "male_casualsuit01": m = ((xx < .355) | (xx > .715)) & (c[..., 2] > c[..., 0] * 1.18) & (c[..., 2] - c[..., 0] > .05); shade = l / max(np.median(l[m]), .05)
            elif P["suit"] in ("male_casualsuit03", "female_elegantsuit01"): m = ~((c[..., 2] > c[..., 0] * 1.05) | (l < .004)); shade = .75 + .9 * (l - l[m].mean())
            else: m = np.zeros_like(l, bool); shade = np.ones_like(l)
            if P["suit"] == "female_casualsuit01": m = m | ((blur(m.astype(np.float32), 10) > .01) & (c[..., 2] > c[..., 0] * 1.7))      # 衣摆边上漏掉的蓝边
            mf = blur(m.astype(np.float32), 1)[..., None]; knit = 1 + .10 * blur(rng.normal(size=l.shape).astype(np.float32), 1)
            c = c * (1 - mf) + np.clip(np.array(P["tint"], np.float32) * (np.clip(shade, .35, 1.8) * knit)[..., None], 0, 1) * mf; a = np.concatenate([c, a[..., 3:]], 2).astype(np.float32)
        nm = None
        nf = [f for f in os.listdir(d) if "normal" in f.lower() and f.endswith(".png")]
        l = a[..., :3].mean(-1); weave = (blur(rng.normal(size=l.shape).astype(np.float32), 1)) * .02
        nm = save_np(image_np(os.path.join(d, nf[0]))[..., :3], tmp + f"/{key}_n.png", True, 1024) if nf else save_np(normal_from(blur(l, 1) * .8 + weave, 5), tmp + f"/{key}_n.png", True, 1024)
        im = save_np(a, tmp + f"/{key}.png", size=1024); material(o, key, im, nm, rough=.82 if key == "suit" else .5, alpha=a[..., 3].min() < .5)
    # —— 头发、眉毛、睫毛（眉毛往外浮一点，免得陷进皮肤里）
    hc = rig.matrix_world @ rig.data.bones["head"].head_local + Vector((0, .02, .07))      # 头发整体往外撑一点，不和头皮穿插
    for v in parts["hair"].data.vertices: v.co = hc + (v.co - hc) * 1.014 + Vector((0, 0, .002))
    bm_ = parts["brow"].data
    for v in bm_.vertices: v.co.y -= .0022 if abs(v.normal.y) > 0 else 0
    for key, d in (("hair", os.path.join(DATA, "hair", P["hair"])), ("brow", os.path.join(DATA, "eyebrows", P["brow"])), ("lash", os.path.join(DATA, "eyelashes", "eyelashes01"))):
        a = image_np(diffuse_of(find(d, ".mhmat"))); l = a[..., :3].mean(-1); ref = l[a[..., 3] > .5].mean() if (a[..., 3] > .5).any() else .2
        v = np.clip(l / max(ref, .02), .25, 3.2)[..., None]; col = np.array(P["hairc"], np.float32) if key == "hair" else (np.array(P["hairc"], np.float32) * .55 + np.array((.095, .075, .065), np.float32)) if key == "brow" else np.array((.12, .09, .08), np.float32)
        a[..., :3] = np.clip(col * ((v ** 1.15) * 1.9 if key == "hair" else np.clip(v, .8, 1.25)), 0, 1)
        if key == "brow": a[..., 3] = np.clip(a[..., 3] * 1.25, 0, 1) ** .85 * .88
        im = save_np(a, tmp + f"/{key}.png", size=1024 if key == "hair" else 512); save_np(np.repeat(a[..., 3:], 3, 2), tmp + f"/{key}_a.png", True, 1024 if key == "hair" else 512)
        material(parts[key], key, im, rough=.42 if key == "hair" else .7, alpha=True)
    a = image_np(diffuse_of(os.path.join(DATA, "eyes", "materials", "brown.mhmat"))); im = save_np(np.concatenate([np.clip((a[..., :3] * .45 + a[..., :3].mean(-1, keepdims=True) * np.array((.60, .54, .50))) * 1.12, 0, 1), a[..., 3:]], 2), tmp + "/eyes.png", size=1024); material(parts["eyes"], "eyes", im, rough=.08, alpha=True)
    if "teeth" in parts:
        tm = find(os.path.join(DATA, "teeth", "materials"), ".mhmat"); material(parts["teeth"], "teeth", save_np(image_np(diffuse_of(tm)), tmp + "/teeth.png", size=512), rough=.3)
    print("BONES", {b.name: [round(x, 3) for x in (rig.matrix_world @ b.head_local)] for b in rig.data.bones if any(k in b.name for k in ("head", "jaw", "eye", "orbic", "oris", "risor", "lev", "ocul", "temp"))} if name == "seat0_me" else "")
    return body, rig, parts

def bone_map():
    m = {"root": "Bip01 Pelvis", "spine05": "Bip01 Spine", "spine03": "Bip01 Spine1", "spine01": "Bip01 Spine2", "neck01": "Bip01 Neck", "head": "Bip01 Head", "jaw": "Bip01 MJaw"}
    for s_ in "LR":
        e = "." + s_
        m.update({"clavicle" + e: f"Bip01 {s_} Clavicle", "upperarm01" + e: f"Bip01 {s_} UpperArm", "lowerarm01" + e: f"Bip01 {s_} Forearm", "wrist" + e: f"Bip01 {s_} Hand",
                  "upperleg01" + e: f"Bip01 {s_} Thigh", "lowerleg01" + e: f"Bip01 {s_} Calf", "foot" + e: f"Bip01 {s_} Foot", "eye" + e: f"Bip01 {s_}Eye",
                  "levator05" + e: f"Bip01 {s_}MouthCorner", "risorius03" + e: f"Bip01 {s_}Cheek", "oculi01" + e: f"Bip01 {s_}InnerEyebrow", "oculi02" + e: f"Bip01 {s_}OuterEyebrow"})
        for f in range(1, 6):
            for k in range(1, 4): m[f"finger{f}-{k}{e}"] = f"Bip01 {s_} Finger{f - 1}" + ("" if k == 1 else str(k - 1))
    return m

def export(name, body, rig, parts, groups=None):
    act = lambda o: (bpy.ops.object.select_all(action="DESELECT"), o.select_set(True), setattr(bpy.context.view_layer.objects, "active", o))
    if body.data.shape_keys: TS.bake_targets(body)
    # 眼皮骨：尾端朝上的是上眼皮
    lids = {}
    for s_ in "LR":
        a, b_ = (rig.data.bones[f"orbicularis0{k}.{s_}"] for k in (3, 4)); top = a if (rig.matrix_world @ a.tail_local).z > (rig.matrix_world @ b_.tail_local).z else b_
        lids[top.name] = f"Bip01 {s_}LidTop"; lids[(b_ if top is a else a).name] = f"Bip01 {s_}LidBottom"
    # 用不到的骨头（脚趾、舌头、胸）并到上一级
    drop = [b.name for b in rig.data.bones if b.name.startswith(("toe", "tongue", "breast"))]; par = {}
    for n in drop:
        p = rig.data.bones[n].parent
        while p.name in drop: p = p.parent
        par[n] = p.name
    ren = {**bone_map(), **lids}
    meshes = groups or {"solid": [body] + [parts[k] for k in ("suit", "shoes", "teeth", "eyes") if k in parts], "hair": [parts["hair"]], "brow": [parts["brow"]], "lash": [parts["lash"]]}
    for o in [x for v in meshes.values() for x in v]:
        act(o)
        if o.data.shape_keys: bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
        for md in list(o.modifiers):
            if md.type == "ARMATURE": continue
            try: bpy.ops.object.modifier_apply(modifier=md.name)
            except RuntimeError as e: print("MOD", o.name, md.name, e); o.modifiers.remove(md)
        for n, p in par.items():
            g = o.vertex_groups.get(n)
            if not g: continue
            t = o.vertex_groups.get(p) or o.vertex_groups.new(name=p)
            for v in o.data.vertices:
                for q in v.groups:
                    if q.group == g.index: t.add([v.index], q.weight, "ADD"); break
            o.vertex_groups.remove(g)
        bones = set(rig.data.bones.keys())
        for g in list(o.vertex_groups):
            if g.name not in bones: o.vertex_groups.remove(g)
        bpy.ops.object.vertex_group_limit_total(limit=4); bpy.ops.object.vertex_group_normalize_all(lock_active=False)
        while len(o.data.uv_layers) > 1: o.data.uv_layers.remove(o.data.uv_layers[-1])
        o.data.uv_layers[0].name = "UVMap"
    act(rig); bpy.ops.object.mode_set(mode="EDIT")
    for n in drop: rig.data.edit_bones.remove(rig.data.edit_bones[n])
    bpy.ops.object.mode_set(mode="OBJECT")
    for a, b_ in ren.items():
        if a in rig.data.bones: rig.data.bones[a].name = b_
    for o in [x for v in meshes.values() for x in v]:            # 改骨名会自动改顶点组；没挂上的手动补
        for g in o.vertex_groups:
            if g.name in ren: g.name = ren[g.name]
    out = []
    for k, v in meshes.items():
        bpy.ops.object.select_all(action="DESELECT")
        for o in v: o.select_set(True)
        bpy.context.view_layer.objects.active = v[0]
        if len(v) > 1: bpy.ops.object.join()
        o = v[0]; o.name = k; o.data.name = k; out.append(o)
        for md in list(o.modifiers):
            if md.type != "ARMATURE": o.modifiers.remove(md)
        if not any(md.type == "ARMATURE" for md in o.modifiers): o.modifiers.new("a", "ARMATURE").object = rig
        for p in o.data.polygons: p.use_smooth = True
    for o in list(bpy.data.objects):
        if o not in out and o is not rig: bpy.data.objects.remove(o, do_unlink=True)
    path = os.path.join(OUT, name + ".usdz"); props = bpy.ops.wm.usd_export.get_rna_type().properties.keys()
    opts = dict(filepath=path, export_materials=True, export_textures=True, export_armatures=True, export_animation=False, only_deform_bones=False, generate_preview_surface=True, export_uvmaps=True,
                export_normals=True, convert_scene_units="METERS", export_hair=False, export_shapekeys=False, relative_paths=True)
    bpy.ops.wm.usd_export(**{k: v for k, v in opts.items() if k in props}); print("EXPORTED", name, len(rig.data.bones), [(o.name, len(o.data.vertices)) for o in out], os.path.getsize(path) // 1024, "KB")

if __name__ == "__main__":
    names = [n for n in PEOPLE if not ONLY or n in ONLY]
    for name in names:
        body, rig, parts = build(name, PEOPLE[name]); print("BUILT", name, len(body.data.vertices), {k: len(v.data.vertices) for k, v in parts.items() if hasattr(v, "data")}, "height", round(body.dimensions.z, 2))
        if PREVIEW:
            sc = bpy.context.scene; sc.render.engine = "CYCLES"; pr = bpy.context.preferences.addons["cycles"].preferences; pr.compute_device_type = "METAL"; pr.get_devices(); sc.cycles.device = "GPU"; sc.cycles.samples = 96; sc.cycles.use_denoising = True
            w = sc.world or bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (.55, .56, .58, 1); w.node_tree.nodes["Background"].inputs[1].default_value = .55
            hz = (rig.matrix_world @ rig.data.bones["head"].head_local).z + .06
            for loc, e, sz in (((-.9, -1.4, hz + .8), 38, 1.0), ((1.2, -1.0, hz + .3), 12, 1.0)):
                l = bpy.data.lights.new("k", "AREA"); l.size = sz; l.energy = e; o = bpy.data.objects.new("k", l); sc.collection.objects.link(o); o.location = loc; o.rotation_euler = (Vector((0, 0, hz)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
            c = bpy.data.cameras.new("c"); co = bpy.data.objects.new("c", c); sc.collection.objects.link(co); sc.camera = co; c.lens = 85
            for tag, pos, tgt, res in (("face", (.22, -1.05, hz + .02), (0, 0, hz), (640, 700)), ("body", (.6, -4.2, hz - .3), (0, 0, hz - .62), (440, 700))):
                co.location = pos; co.rotation_euler = (Vector(tgt) - Vector(pos)).to_track_quat("-Z", "Y").to_euler(); sc.render.resolution_x, sc.render.resolution_y = res; sc.render.filepath = os.path.join(OUT, f"pv_{name}_{tag}.png"); bpy.ops.render.render(write_still=True)
        else: export(name, body, rig, parts)
