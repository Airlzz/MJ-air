"""手搓麻将用的折叠桌和圆凳（自己建模，样式参考老式港式麻将台：浅木边框、绿绒面、四边抽屉、交叉钢管腿）。
blender -b --python Tools/room/handtable.py -- <输出目录>   → handtable.usdc、ht_oak.jpg、ht_walnut.jpg（木纹可平铺）"""
import bpy, sys, os, math
import numpy as np
from mathutils import Matrix, Vector
OUT = sys.argv[sys.argv.index("--") + 1]; os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
TOP, F = .76, .43                      # 绒面高度、半宽（跟 Dim 一致）
G = {}
def add(g, verts, faces, uvs=None, bevel=0, seg=3, M=None, smooth=True):
    m = bpy.data.meshes.new(g); m.from_pydata([tuple((M @ Vector(v)) if M else v) for v in verts], [], faces); m.validate()
    o = bpy.data.objects.new(g, m); bpy.context.scene.collection.objects.link(o)
    if bevel:
        b = o.modifiers.new("b", "BEVEL"); b.width = bevel; b.segments = seg; b.limit_method = "ANGLE"; b.harden_normals = True
    bpy.context.view_layer.objects.active = o; o.select_set(True)
    for x in list(o.modifiers): bpy.ops.object.modifier_apply(modifier=x.name)
    for p in o.data.polygons: p.use_smooth = smooth
    o.select_set(False); G.setdefault(g, []).append(o); return o
# 坐标都用 Y 朝上写，最后转成 Blender 的 Z 朝上
def box(g, w, h, d, at, bevel=.002, M=None):
    x, y, z = w / 2, h / 2, d / 2; T = Matrix.Translation(at)
    return add(g, [(a, b, c) for a in (-x, x) for b in (-y, y) for c in (-z, z)], [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], bevel=bevel, M=(M @ T) if M else T)
def tube(g, pts, r, n=12, M=None):
    P = [Vector(p) for p in pts]; V, Fc = [], []; up = Vector((.3, .1, .95))
    for i, p in enumerate(P):
        t = ((P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)])).normalized(); a = t.cross(up).normalized(); b = t.cross(a)
        V += [tuple(p + (a * math.cos(k * 2 * math.pi / n) + b * math.sin(k * 2 * math.pi / n)) * r) for k in range(n)]
    for i in range(len(P) - 1): Fc += [(i * n + k, i * n + (k + 1) % n, (i + 1) * n + (k + 1) % n, (i + 1) * n + k) for k in range(n)]
    Fc += [tuple(range(n))[::-1], tuple((len(P) - 1) * n + k for k in range(n))]
    return add(g, V, Fc, M=M)
def lathe(g, prof, n=48, M=None):
    V = [(r * math.cos(k * 2 * math.pi / n), y, r * math.sin(k * 2 * math.pi / n)) for r, y in prof for k in range(n)]
    Fc = [(i * n + k, (i + 1) * n + k, (i + 1) * n + (k + 1) % n, i * n + (k + 1) % n) for i in range(len(prof) - 1) for k in range(n)]
    return add(g, V, Fc, M=M)
R = lambda q: Matrix.Rotation(q * math.pi / 2, 4, "Y")
# ── 边框：四条木边斜角对接，内沿高出绒面 11 毫米
W = .058
for q in range(4):
    a, b = F, F + W; y0, y1 = TOP - .030, TOP + .012
    v = [(-a, y0, a), (a, y0, a), (b, y0, b), (-b, y0, b), (-a, y1, a), (a, y1, a), (b, y1, b), (-b, y1, b)]
    add("oak", v, [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6), (1, 2, 6, 5), (3, 0, 4, 7)], bevel=.0035, M=R(q))
    box("oak", F * 2 - .06, .052, .016, (0, TOP - .056, F - .012), .003, R(q))                         # 裙板
    if q % 2 == 0 or True:                                                                              # 抽屉（放筹码的）
        box("oak", .20, .040, .012, (0, TOP - .056, F - .001), .003, R(q)); lathe("steel", [(0, .012), (.007, .011), (.009, .006), (.005, 0)], 20, R(q) @ Matrix.Translation((0, TOP - .056, F + .004)) @ Matrix.Rotation(math.pi / 2, 4, "X"))
    box("ink", .030, .0012, .012, (F + W / 2, TOP + .0118, F + W / 2), 0, R(q))
box("under", F * 2 + .02, .012, F * 2 + .02, (0, TOP - .034, 0), 0)
# ── 腿：两组 X 形钢管 + 横撑，脚上红胶套
for s in (-1, 1):
    for t in (-1, 1):
        p0, p1 = Vector((s * .30, TOP - .045, t * .34)), Vector((s * .30, .014, -t * .34)); d = (p1 - p0).normalized()
        off = Vector((t * .010, 0, 0)); tube("steel", [p0 + off, p1 + off], .0105); tube("rubber", [p1 + off - d * .034, p1 + off + d * .006], .0145)
    tube("steel", [(s * .30, .405, -.020), (s * .30, .405, .020)], .012)
for t in (-1, 1): tube("steel", [(-.30, TOP - .05, t * .335), (.30, TOP - .05, t * .335)], .0095); tube("steel", [(-.30, .12, t * .245), (.30, .12, t * .245)], .0085)
# ── 圆凳 ×4
for q in range(4):
    M = R(q) @ Matrix.Translation((0, 0, .70)) @ Matrix.Rotation(.3 + q * .7, 4, "Y"); H = .455
    lathe("walnut", [(0, H), (.155, H), (.168, H - .003), (.172, H - .010), (.172, H - .020), (.166, H - .027), (0, H - .027)], 64, M)
    lathe("black", [(.120, H - .027), (.120, H - .040), (.105, H - .040), (0, H - .034)], 40, M)
    for s in (-1, 1):
        for t in (-1, 1):
            x = s * (.105 if t > 0 else .088); tube("black", [(x, H - .034, t * .115), (x * 1.12, .012, -t * .165)], .0088, 12, M); tube("rubberk", [(x * 1.11, .036, -t * .156), (x * 1.12, .004, -t * .168)], .0118, 12, M)
    for t in (-1, 1): tube("black", [(-.115, .13, t * .118), (.115, .13, t * .118)], .0075, 12, M)
# ── UV：木纹顺着长边，1 米 = 1 重复；导出
objs = []
for g, os_ in G.items():
    bpy.ops.object.select_all(action="DESELECT"); [o.select_set(True) for o in os_]; bpy.context.view_layer.objects.active = os_[0]
    if len(os_) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; o.name = "ht__" + g; me = o.data; uv = me.uv_layers.new(name="UVMap").data
    for p in me.polygons:
        c, n = p.center, p.normal; along_x = abs(c.z) >= abs(c.x)
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            if g == "walnut": uv[li].uv = (v.x + .13 * round(c.x) + c.z // .6 * .31, v.z + .27 * (c.x // .6))
            else:
                u, w = (v.x, v.z) if along_x else (v.z, v.x); uv[li].uv = (u + (.37 if along_x else 0), w + v.y * .9)
    me.transform(Matrix.Rotation(math.pi / 2, 4, "X")); me.update(); bpy.ops.object.shade_auto_smooth(angle=.7) if hasattr(bpy.ops.object, "shade_auto_smooth") else None; objs.append(o)
bpy.ops.object.select_all(action="DESELECT"); [o.select_set(True) for o in objs]
bpy.ops.wm.usd_export(filepath=os.path.join(OUT, "handtable.usdc"), selected_objects_only=True, export_materials=False, export_animation=False, export_uvmaps=True, export_normals=True, convert_orientation=True, export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y", triangulate_meshes=True)
# ── 木纹
def wood(name, light, dark, rings, seed):
    n = 1024; rg = np.random.default_rng(seed); y, x = np.mgrid[0:n, 0:n] / n
    def per(fx, fy, k):                                    # 可平铺的低频噪声
        s = np.zeros((n, n))
        for _ in range(k): a, b = rg.integers(0, fx + 1), rg.integers(1, fy + 1); s += np.sin(2 * np.pi * (a * x + b * y) + rg.uniform(0, 6.28)) * rg.uniform(.4, 1) / (1 + .3 * b)
        return s / k ** .5
    warp = per(2, 4, 9) * .55; v = np.sin(2 * np.pi * (rings * y) + warp * 5) * .5 + .5; v = v ** 2.2
    noise = rg.normal(size=(n, n)); f = np.fft.fft2(noise); kx, ky = np.fft.fftfreq(n) * n, np.fft.fftfreq(n) * n
    fib = np.real(np.fft.ifft2(f * np.exp(-(kx[None, :] / 7) ** 2 - (ky[:, None] / 230) ** 2))); fib /= fib.std()
    pore = np.real(np.fft.ifft2(np.fft.fft2(rg.normal(size=(n, n))) * np.exp(-(kx[None, :] / 16) ** 2))); pore /= pore.std(); pore = np.clip(pore - 1.5, 0, 2) * .22
    t = np.clip(.30 * v + .10 * fib + .12 * per(2, 6, 8) + .28 + pore, 0, 1)[..., None]; c = np.array(light) * (1 - t) + np.array(dark) * t
    im = bpy.data.images.new(name, n, n); px = np.ones((n, n, 4), np.float32); px[..., :3] = np.clip(c, 0, 1); im.pixels.foreach_set(px.ravel()); im.filepath_raw = os.path.join(OUT, name + ".jpg"); im.file_format = "JPEG"; im.save()
wood("ht_oak", (.86, .68, .46), (.60, .40, .22), 9, 3); wood("ht_walnut", (.50, .31, .18), (.20, .11, .06), 7, 5)
print("OK", {o.name: len(o.data.polygons) for o in objs})
