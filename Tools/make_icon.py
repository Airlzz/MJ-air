"""图标和开场用的三张牌：中、發、白，三个敌人。要装 Blender。
blender -b --factory-startup -P Tools/make_icon.py -- icon 输出.png [边长] [采样]      图标
blender -b --factory-startup -P Tools/make_icon.py -- faces 输出文件夹 [宽] [采样]    透明底单张：foe_0/1/2.png（敌人脸）、friend_0/1/2.png（笑脸）"""
import bpy, glob, math, sys
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]
MODE, OUT = a[0], a[1]
RES = int(a[2]) if len(a) > 2 else (1024 if MODE == "icon" else 480)
SPP = int(a[3]) if len(a) > 3 else 28
bpy.ops.wm.read_factory_settings(use_empty=True)
S = bpy.context.scene
S.render.engine = "CYCLES"; S.cycles.samples = SPP; S.cycles.use_denoising = True
try:
    p = bpy.context.preferences.addons["cycles"].preferences; p.compute_device_type = "METAL"; p.get_devices()
    for d in p.devices: d.use = True
    S.cycles.device = "GPU"
except Exception as e: print("用 CPU 渲染：", e)
S.view_settings.view_transform = "Standard"

def lin(h): return tuple((lambda x: x / 12.92 if x < .04045 else ((x + .055) / 1.055) ** 2.4)(int(h[i:i+2], 16) / 255) for i in (0, 2, 4)) + (1,)
def mat(col, rough=.35, sss=0, emit=0, coat=.3):
    m = bpy.data.materials.new("m"); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"].inputs
    b["Base Color"].default_value = lin(col); b["Roughness"].default_value = rough; b["Coat Weight"].default_value = coat; b["Coat Roughness"].default_value = .15
    if sss: b["Subsurface Weight"].default_value = sss; b["Subsurface Radius"].default_value = (.12, .09, .06)
    if emit: b["Emission Color"].default_value = lin(col); b["Emission Strength"].default_value = emit
    return m
IV = "FBF6E9"
def tilemat(back, split=-.1):          # 牌身白，牌背另一种颜色
    m = mat(IV, .28, .15); t = m.node_tree; N, L = t.nodes, t.links
    o = N.new("ShaderNodeTexCoord"); x = N.new("ShaderNodeSeparateXYZ"); g = N.new("ShaderNodeMath"); g.operation = "LESS_THAN"; g.inputs[1].default_value = split
    mx = N.new("ShaderNodeMix"); mx.data_type = "RGBA"; mx.inputs[6].default_value = lin(IV); mx.inputs[7].default_value = lin(back)
    L.new(o.outputs["Object"], x.inputs[0]); L.new(x.outputs[2], g.inputs[0]); L.new(g.outputs[0], mx.inputs[0]); L.new(mx.outputs[2], N["Principled BSDF"].inputs["Base Color"])
    return m
def tile(loc, turn=0, tilt=0, back="F2A516"):
    bpy.ops.mesh.primitive_cube_add(size=1); o = bpy.context.object; o.scale = (1.62, 2.3, 1.1); bpy.ops.object.transform_apply(scale=True)
    v = o.modifiers.new("b", "BEVEL"); v.width = .24; v.segments = 12; v.limit_method = "NONE"
    bpy.ops.object.shade_smooth(); o.data.materials.append(tilemat(back)); o.location = loc; o.rotation_euler = (math.pi / 2, math.radians(tilt), math.radians(turn)); return o
def ball(r, m, loc, sc, parent):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, segments=64, ring_count=32); o = bpy.context.object; o.scale = sc; o.location = loc; bpy.ops.object.shade_smooth(); o.data.materials.append(m); o.parent = parent
def poly(pts, z, m, parent, depth=.07):
    n = len(pts); me = bpy.data.meshes.new("p")
    me.from_pydata([(x, y, z) for x, y in pts] + [(x, y, z + depth) for x, y in pts], [], [list(range(n))[::-1], list(range(n, 2 * n))] + [[k, (k + 1) % n, (k + 1) % n + n, k + n] for k in range(n)])
    o = bpy.data.objects.new("p", me); S.collection.objects.link(o); me.materials.append(m); o.parent = parent
    v = o.modifiers.new("b", "BEVEL"); v.width = .018; v.segments = 4; v.limit_method = "ANGLE"
def disc(cx, cy, r, m, z, p): poly([(cx + r * math.cos(k * math.pi / 48), cy + r * math.sin(k * math.pi / 48)) for k in range(96)], z, m, p)
def half(cx, cy, r, tilt, cut, m, z, p):          # 上边被眼皮压平的眼睛
    pts = []
    for k in range(97):
        t = k * 2 * math.pi / 97; x, y = r * math.cos(t), r * 1.15 * math.sin(t)
        pts.append((cx + x, cy + min(y, cut + math.tan(tilt) * x)))
    poly(pts, z, m, p)
def stroke(pts, r, m, z, p):
    c = bpy.data.curves.new("c", "CURVE"); c.dimensions = "3D"; c.bevel_depth = r; c.bevel_resolution = 8; c.use_fill_caps = True
    s = c.splines.new("POLY"); s.points.add(len(pts) - 1)
    for q, (x, y) in zip(s.points, pts): q.co = (x, y, z, 1)
    o = bpy.data.objects.new("c", c); S.collection.objects.link(o); c.materials.append(m); o.parent = p
    for x, y in (pts[0], pts[-1]): ball(r, m, (x, y, z), (1, 1, 1), p)
FONT = glob.glob("/System/Library/AssetsV2/*/*/AssetData/WeibeiSC-Bold.otf")[0]
def text(t, cx, cy, size, m, z, p):
    c = bpy.data.curves.new("t", "FONT"); c.body = t; c.font = bpy.data.fonts.load(FONT); c.size = size; c.align_x = c.align_y = "CENTER"; c.extrude = .03; c.bevel_depth = .008; c.materials.append(m)
    o = bpy.data.objects.new("t", c); S.collection.objects.link(o); o.location = (cx, cy, z); o.parent = p
def light(loc, size, power):
    l = bpy.data.lights.new("l", "AREA"); l.size = size; l.energy = power; o = bpy.data.objects.new("l", l); S.collection.objects.link(o); o.location = loc
    o.rotation_euler = (Vector((0, 0, 1)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
def camera(loc, at, lens):
    c = bpy.data.cameras.new("c"); o = bpy.data.objects.new("c", c); S.collection.objects.link(o); o.location = loc; c.lens = lens
    o.rotation_euler = (Vector(at) - Vector(loc)).to_track_quat("-Z", "Y").to_euler(); S.camera = o

F = .55
K, Y, WH = mat("15161B", .15), mat("FFB21E", .3), mat("FFFFFF", .3, 0, .6)
RED, GRN, BLU = mat("E0301E", .3), mat("0B8560", .3), mat("2457C5", .3)
def smile(p):
    for q in (-1, 1): stroke([(q * .36 + .19 * math.cos(t), .42 + .17 * math.sin(t)) for t in [k * math.pi / 20 for k in range(21)]], .055, K, F + .01, p)
def zhong(p, foe=True):          # 中：凶
    if foe:
        for q in (-1, 1):
            half(q * .36, .42, .21, q * math.radians(24), .05, K, F - .02, p); stroke([(q * .12, .52), (q * .62, .76)], .06, K, F + .02, p); disc(q * .36 - .05, .36, .05, WH, F + .055, p)
    else: smile(p)
    ball(.28, Y, (0, .08, F), (1.05, .62, 1.1), p); text("中", 0, -.56, .95, RED, F, p)
def fa(p, foe=True, x=0):          # 發：偷笑
    if foe: smile(p)
    else:
        for q in (-1, 1): disc(q * .36, .42, .2, K, F - .02, p); disc(q * .36 - .06, .5, .07, WH, F + .055, p)
    ball(.26, Y, (.02, .12, F), (1.1, .6, 1.1), p); text("發", x, -.55, .85, GRN, F, p)
def bai(p, foe=True, x=0):          # 白：假装没事，眼睛瞟向别处
    if foe:
        for q in (-1, 1): disc(q * .36, .42, .22, K, F - .02, p); disc(q * .36 + .09, .51, .085, WH, F + .055, p)
        stroke([(.2, .8), (.36, .86), (.52, .82)], .045, K, F + .01, p)
    else: smile(p)
    ball(.2, Y, (0, .1, F), (1, .8, 1.1), p)
    l, r, b, t = -.45 + x, .45 + x, -.95, -.2
    for s in ([(l, b), (r, b)], [(r, b), (r, t)], [(r, t), (l, t)], [(l, t), (l, b)]): stroke(s, .035, BLU, F, p)

w = bpy.data.worlds.new("w"); S.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1); w.node_tree.nodes["Background"].inputs[1].default_value = .55
light((-5, -7, 8), 4, 950); light((6, -6, 4), 6, 300)
if MODE == "icon":
    pts = [(-30, 0)] + [(6 + 4 * math.sin(t), 4 - 4 * math.cos(t)) for t in [i * math.pi / 48 for i in range(25)]] + [(10, 40)]          # 地面连着背景的弧面
    me = bpy.data.meshes.new("s"); me.from_pydata([(x, y, z) for y, z in pts for x in (-40, 40)], [], [(2*i, 2*i+1, 2*i+3, 2*i+2) for i in range(len(pts) - 1)])
    o = bpy.data.objects.new("s", me); S.collection.objects.link(o); me.materials.append(mat("1B9A72", .8, coat=0))
    for q in me.polygons: q.use_smooth = True
    fa(tile((-1.42, .5, 1.2), 12, -5), x=-.12); bai(tile((1.42, .5, 1.2), -12, 5), x=.15); zhong(tile((0, -.55, 1.15)))
    camera((0, -12, 4.6), (0, 0, 1.13), 90)
    S.render.resolution_x = S.render.resolution_y = RES; S.render.image_settings.color_mode = "RGB"; S.render.filepath = OUT
    bpy.ops.render.render(write_still=True)
else:
    S.render.film_transparent = True; S.render.image_settings.color_mode = "RGBA"; S.render.resolution_x = RES; S.render.resolution_y = RES * 4 // 3
    camera((0, -12, 2.6), (0, 0, 1.15), 158)
    shots = [(n, i) for n in ("foe", "friend") for i in range(3)]
    made = {}
    for n, i in shots:
        t = tile((0, 0, 1.15), (10, 0, -10)[i] * .8); (fa, zhong, bai)[i](t, n == "foe"); made[n, i] = t          # 从左到右：發、中、白
    for k in shots:
        for q, t in made.items():
            for o in [t] + list(t.children_recursive): o.hide_render = q != k
        S.render.filepath = f"{OUT}/{k[0]}_{k[1]}.png"; bpy.ops.render.render(write_still=True)
