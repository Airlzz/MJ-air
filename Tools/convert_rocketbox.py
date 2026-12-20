# Blender 后台脚本：Rocketbox FBX → 带骨骼的 USDZ（贴图压缩到 1024）
# 用法：blender -b --python convert_rocketbox.py -- <fbx> <textures_dir> <out.usdz> <tmp_tex_dir> [size]
# 环境变量 SKIN="r,g,b"：把脸和手的平均肤色校到这个 sRGB 值（0-255）。脸部颜色贴图保留 2 倍分辨率。
import bpy, sys, os
import numpy as np

argv = sys.argv[sys.argv.index("--") + 1:]
fbx, texdir, out_usdz, tex_out = argv[:4]
size = int(argv[4]) if len(argv) > 4 else 1024
inspect_only = os.environ.get("INSPECT") == "1"

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=fbx, use_image_search=True)
os.makedirs(tex_out, exist_ok=True)

def region_mask(test, matname, n=1024):
    """把主要受 test(骨骼名) 影响的面，按 UV 画成遮罩（第 0 行 = 图片底部，和 Blender 像素一致）。"""
    mask = np.zeros((n, n), np.float32)
    for o in bpy.data.objects:
        if o.type != "MESH": continue
        me = o.data; gn = {g.index: g.name for g in o.vertex_groups}; uv = me.uv_layers.active.data
        hit = np.zeros(len(me.vertices))
        for v in me.vertices: hit[v.index] = sum(g.weight for g in v.groups if test(gn.get(g.group, "")))
        me.calc_loop_triangles()
        for t in me.loop_triangles:
            m = o.material_slots[t.material_index].material
            if m is None or matname not in m.name.lower() or sum(hit[i] for i in t.vertices) / 3 < .8: continue
            p = np.array([uv[l].uv for l in t.loops]) % 1.0001 * n
            x0, y0 = np.maximum(np.floor(p.min(0)).astype(int) - 2, 0); x1, y1 = np.minimum(np.ceil(p.max(0)).astype(int) + 3, n)
            if x1 - x0 > n * .6 or y1 - y0 > n * .6: continue
            X, Y = np.meshgrid(np.arange(x0, x1) + .5, np.arange(y0, y1) + .5)
            d = (p[1, 0] - p[0, 0]) * (p[2, 1] - p[0, 1]) - (p[2, 0] - p[0, 0]) * (p[1, 1] - p[0, 1])
            if abs(d) < 1e-9: continue
            a = ((p[1, 0] - X) * (p[2, 1] - Y) - (p[2, 0] - X) * (p[1, 1] - Y)) / d
            b = ((p[2, 0] - X) * (p[0, 1] - Y) - (p[0, 0] - X) * (p[2, 1] - Y)) / d
            e = 2.0 / max(1, abs(d) ** .5)
            mask[y0:y1, x0:x1][(a > -e) & (b > -e) & (1 - a - b > -e)] = 1
    return mask

def blur(a, r):
    k = np.ones(2 * r + 1) / (2 * r + 1)
    for ax in (0, 1): a = np.apply_along_axis(lambda v: np.convolve(np.pad(v, r, mode="edge"), k, "valid"), ax, a)
    return a

def pixels(img):
    a = np.empty(img.size[0] * img.size[1] * 4, np.float32); img.pixels.foreach_get(a); return a.reshape(img.size[1], img.size[0], 4)

def up(m, n): return np.kron(m, np.ones((n // m.shape[0],) * 2, np.float32)) if n >= m.shape[0] else m[::m.shape[0] // n, ::m.shape[0] // n]

is_hand = lambda n: " Hand" in n or "Finger" in n
is_eye = lambda n: n.endswith("REye") or n.endswith("LEye")
MASK = {"hand": region_mask(is_hand, "body"), "eye": region_mask(is_eye, "head")}
print("MASKS", {k: round(float(v.mean()), 4) for k, v in MASK.items()})
skin = os.environ.get("SKIN"); skin = np.array([float(x) / 255 for x in skin.split(",")]) if skin else None

def skin_weight(rgb):
    """皮肤像素：偏橙红、有一定亮度。"""
    mx, mn = rgb.max(-1), rgb.min(-1); sat = (mx - mn) / np.maximum(mx, 1e-4)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    return np.clip((mx - .34) / .18, 0, 1) * np.clip((sat - .14) / .08, 0, 1) * ((r >= g) & (g >= b - .02))

def fix_skin(img, part):
    a = pixels(img); n = a.shape[0]; rgb = a[..., :3]; w = skin_weight(rgb)
    if part == "body": w = np.clip(up(MASK["hand"], n), 0, 1) * np.maximum(w, .45)
    else:
        w = w.copy(); w[: int(n * .41), : int(n * .20)] = 0; w[: int(n * .20), : int(n * .37)] = 0            # 口腔、眼球那一角不动
    w = blur(w, max(1, n // 512)).astype(np.float32)
    sel = w > .6; mean = rgb[sel].mean(0); gain = skin / mean
    lum = rgb @ np.array([.3, .6, .1], np.float32); ml = lum[sel].mean()
    out = rgb * gain
    out = out + (out - skin * (lum / ml)[..., None]) * (-.6 if part == 'body' else -.25)          # 斑驳的红黄色差收一收
    a[..., :3] = np.clip(rgb + (out - rgb) * w[..., None], 0, 1)
    if part == "head":                                                  # 虹膜改成深棕色
        ys, xs = np.nonzero(MASK["eye"]); k = n / MASK["eye"].shape[0]; R = (xs.max() - xs.min()) / 2 * k
        # 瞳孔 = 眼球区域里最暗的那块的中心
        e = up(MASK["eye"], n) > .5; Y, X = np.mgrid[0:n, 0:n]; c0 = np.hypot(X - xs.mean() * k, Y - ys.mean() * k)
        dark = e & (c0 < R * .5) & (lum < .12); cx, cy = X[dark].mean(), Y[dark].mean()
        iw = np.clip((R * .30 - np.hypot(X - cx, Y - cy)) / (R * .04), 0, 1) * e
        brown = lum[..., None] * np.array([1.05, .68, .46], np.float32) * .85
        a[..., :3] = a[..., :3] * (1 - iw[..., None]) + brown * iw[..., None]
        print("EYE", round(float(cx)), round(float(cy)), "R", round(float(R)), "dark px", int(dark.sum()))
    img.pixels.foreach_set(a.ravel()); img.update(); print("SKIN", part, (mean * 255).round(), "->", (skin * 255).round())

def rough_map(spec, part, n):
    a = pixels(spec)[..., :3].mean(-1); m = a.shape[0]
    if part == "head":
        r = np.clip(.66 - a * 1.15, .40, .66); e = up(MASK["eye"], m); r = np.where(e > .5, .12, r)
    elif part == "body":
        r = np.where(up(MASK["hand"], m) > .5, np.clip(.68 - a * .35, .52, .68), np.clip(.86 - a * .9, .3, .86))
    img = bpy.data.images.new("rough_" + part, m, m, alpha=False); img.colorspace_settings.name = "Non-Color"
    o = np.ones((m, m, 4), np.float32); o[..., :3] = r[..., None]; img.pixels.foreach_set(o.ravel())
    if m > n: img.scale(n, n)
    img.filepath_raw = os.path.join(tex_out, f"rough_{part}.png"); img.file_format = "PNG"; img.save(); return img
ROUGH = {}

# 1) 贴图：按文件名在 Textures 目录里重新找，缩小后另存为 PNG
for img in list(bpy.data.images):
    raw = img.filepath.replace("\\", "/")
    name = os.path.basename(raw)
    if not name:
        continue
    cand = os.path.join(texdir, name)
    if not os.path.exists(cand):
        # 有些名字大小写或扩展名不同
        low = {f.lower(): f for f in os.listdir(texdir)}
        base = os.path.splitext(name)[0].lower()
        hit = next((low[k] for k in low if os.path.splitext(k)[0] == base), None)
        if hit:
            cand = os.path.join(texdir, hit)
    if os.path.exists(cand):
        img.filepath = cand
        img.reload()
    if img.size[0] == 0:
        print("MISSING_IMAGE", name)
        continue
    low = name.lower(); part = "head" if "head" in low else "body" if "body" in low else None
    if part and "specular" in low:
        ROUGH[part] = rough_map(img, part, size)
        continue
    if part and "color" in low and skin is not None:
        fix_skin(img, part)
    if "opacity" in low:                                     # RealityKit 读不到这张透明贴图，另存一份灰度图由 App 接上
        a = pixels(img).copy(); a[..., :3] = a[..., 3:]; a[..., 3] = 1
        h_ = bpy.data.images.new("hair", img.size[0], img.size[1], alpha=False); h_.colorspace_settings.name = "Non-Color"
        h_.pixels.foreach_set(a.ravel()); h_.scale(size, size); h_.filepath_raw = os.path.join(tex_out, "hair.png"); h_.file_format = "PNG"; h_.save()
    w, h = img.size
    lim = size * 2 if part == "head" and "color" in low else size
    if w > lim:
        img.scale(lim, int(h * lim / w))
    stem = os.path.splitext(os.path.basename(cand))[0].replace(" ", "_")
    newp = os.path.join(tex_out, stem + ".png")
    img.filepath_raw = newp
    img.file_format = "PNG"
    img.save()
    print("IMAGE", stem, img.size[0], img.size[1])

# 2) 材质：保证颜色贴图、法线贴图、透明贴图都接到 Principled BSDF 上
for m in bpy.data.materials:
    if not m.use_nodes:
        continue
    nt = m.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        continue
    texs = [n for n in nt.nodes if n.type == "TEX_IMAGE" and n.image]
    for t in texs:
        nm = os.path.basename(t.image.filepath_raw).lower()
        if "normal" in nm:
            t.image.colorspace_settings.name = "Non-Color"
            if not bsdf.inputs["Normal"].is_linked:
                nm_node = nt.nodes.new("ShaderNodeNormalMap")
                nt.links.new(t.outputs["Color"], nm_node.inputs["Color"])
                nt.links.new(nm_node.outputs["Normal"], bsdf.inputs["Normal"])
        elif "specular" in nm:
            for l in list(nt.links):
                if l.from_node == t:
                    nt.links.remove(l)
        elif "opacity" in nm:
            # 头发、睫毛：透明度在贴图的 alpha 通道
            for l in list(nt.links):
                if l.to_socket == bsdf.inputs["Alpha"]:
                    nt.links.remove(l)
            nt.links.new(t.outputs["Alpha"], bsdf.inputs["Alpha"])
            m.blend_method = "HASHED" if hasattr(m, "blend_method") else None
    bsdf.inputs["Roughness"].default_value = 0.55
    for l in list(bsdf.inputs["Metallic"].links): nt.links.remove(l)
    bsdf.inputs["Metallic"].default_value = 0          # FBX 导入会带进 1.0，皮肤会发黑发亮
    part = "head" if "head" in m.name.lower() else "body" if "body" in m.name.lower() else None
    if part in ROUGH:
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = ROUGH[part]; nt.links.new(t.outputs["Color"], bsdf.inputs["Roughness"])
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.35
    links = [(l.from_node.type, getattr(l.from_node, "image", None) and l.from_node.image.name, l.to_socket.name) for l in nt.links]
    print("MAT", m.name, links)

for o in bpy.data.objects:
    info = o.type
    if o.type == "MESH":
        info += f" verts={len(o.data.vertices)} mats={[s.material.name for s in o.material_slots if s.material]}"
    if o.type == "ARMATURE":
        info += f" bones={len(o.data.bones)} first={[b.name for b in o.data.bones][:6]}"
    print("OBJ", o.name, info, "dims", tuple(round(d, 3) for d in o.dimensions))

if inspect_only:
    sys.exit(0)

# 3) 导出（只导出变形骨骼，不带动画；场景单位转米）
opts = dict(filepath=out_usdz, export_materials=True, export_textures=True, export_armatures=True,
            export_animation=False, selected_objects_only=False)
props = bpy.ops.wm.usd_export.get_rna_type().properties.keys()
for k, v in [("only_deform_bones", True), ("generate_preview_surface", True), ("export_uvmaps", True),
             ("export_normals", True), ("convert_scene_units", "METERS"), ("export_hair", False),
             ("export_shapekeys", False), ("relative_paths", True)]:
    if k in props:
        opts[k] = v
opts = {k: v for k, v in opts.items() if k in props or k == "filepath"}
print("USD_OPTS", opts)
bpy.ops.wm.usd_export(**opts)
print("EXPORTED", out_usdz, os.path.getsize(out_usdz))
