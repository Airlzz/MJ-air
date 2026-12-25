"""给早先的四位（MakeHuman / Sketchfab 来的）补上遮蔽图。blender -b --factory-startup --python Tools/bake_ao.py -- <usdz> <输出前缀>
每块材质一张 <前缀>_<材质名前四个字母>_mask.jpg：红 = 皮肤，绿 = 褶皱里有多暗，蓝 = 眼珠。"""
import bpy, sys, numpy as np
SRC, OUT = sys.argv[sys.argv.index("--") + 1:][:2]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.wm.usd_import(filepath=SRC)
sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.world = bpy.data.worlds.new("w")
ms = [o for o in bpy.data.objects if o.type == "MESH"]
size = max(max(o.dimensions) for o in ms); sc.world.light_settings.distance = .16 * size / 1.75
part = lambda m: "".join(c for c in m.name.split(".")[0])[:4]
sheer = ("hair", "lash", "brow", "glas", "bear")
ims = {}
for o in ms:
    for x in [m for m in o.modifiers]: o.modifiers.remove(x)
    if o.data.shape_keys: o.shape_key_clear()
    for i, m in enumerate(list(o.data.materials)):
        k = part(m); print("PART", o.name, m.name, k)
        if k in sheer and all(part(q) in sheer for q in o.data.materials): o.hide_render = True
        n = bpy.data.materials.new("ao_" + k); n.use_nodes = True; o.data.materials[i] = n
        im = ims.setdefault(k, bpy.data.images.new(k, 1024, 1024, float_buffer=True)); im.colorspace_settings.name = "Non-Color"
        t = n.node_tree.nodes.new("ShaderNodeTexImage"); t.image = im; n.node_tree.nodes.active = t
first = True
for o in ms:
    if o.hide_render: continue
    for x in bpy.context.selected_objects: x.select_set(False)
    o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.bake(type="AO", margin=12, use_clear=first); first = False
for k, im in ims.items():
    if k in (*sheer, "eyes", "teet", "cili", "chok"): continue          # 眼珠外面罩着角膜，烘出来全黑，不用
    a = np.empty(1024 * 1024 * 4, np.float32); im.pixels.foreach_get(a); a = a.reshape(1024, 1024, 4); ao = np.clip(a[..., 0], 0, 1) ** 1.25
    s = 1. if k in ("skin", "gfac", "Avat", "face") else 0.; b = np.ones_like(a); b[..., 0] = s; b[..., 1] = ao; b[..., 2] = 1. if k == "eyes" else 0.
    j = bpy.data.images.new("m" + k, 1024, 1024, alpha=False); j.colorspace_settings.name = "Non-Color"; j.pixels.foreach_set(b.ravel()); j.file_format = "JPEG"; j.filepath_raw = f"{OUT}_{k}_mask.jpg"; j.save(quality=88); print("SAVED", k, round(float(ao.mean()), 2))
