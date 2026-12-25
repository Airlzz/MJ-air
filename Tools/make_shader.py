"""人物表面的着色器（RealityKit 节点材质）→ MahjongApp/Room/People{Solid,Soft}.usda。用法：python3 Tools/make_shader.py
皮肤透光、布料毛边、窗边来的主光、褶皱里的影子。用节点拼，不需要 Metal 编译工具。"""
import os
class V:
    def __init__(s, p, t): s.p, s.t = p, t
    def __add__(a, b): return op("add", a, b)
    def __sub__(a, b): return op("subtract", a, b)
    def __mul__(a, b): return op("multiply", a, b)
    def __rsub__(a, b): return op("subtract", b, a)
    def __truediv__(a, b): return op("divide", a, b)
W = {"float": "float", "color3": "color3f", "vector3": "float3", "vector2": "float2"}
nodes, n = [], 0
def lit(v): return "(" + ", ".join(map(str, v)) + ")" if isinstance(v, tuple) else str(v)
made = {}
def node(id, out, **k):                 # 一模一样的节点只建一个
    key = id + str(out) + str([(a, t, v.p if isinstance(v, V) else v) for a, (t, v) in k.items()])
    if key not in made: made[key] = make(id, out, **k)
    return made[key]
def make(id, out, **k):
    global n; n += 1; name = f"n{n}"; L = [f'        def Shader "{name}"', "        {", f'            uniform token info:id = "{id}"']
    for a, v in k.items():
        t, v = v
        L.append(f"            {t} inputs:{a}.connect = <{v.p}>" if isinstance(v, V) else f"            {t} inputs:{a} = {v if t in ('string', 'token') else lit(v)}")
    outs = out if isinstance(out, dict) else {"out": out}
    L += [f"            {W[t]} outputs:{o}" for o, t in outs.items()] + ["        }"]; nodes.append("\n".join(L))
    r = {o: V(f"@M@/{name}.outputs:{o}", t) for o, t in outs.items()}
    return r if isinstance(out, dict) else r["out"]
def op(k, a, b):
    if not isinstance(a, V): a, b, flip = b, a, True
    else: flip = False
    if flip and k == "subtract": return node(f"ND_subtract_{a.t}", a.t, in1=(W[a.t], b if isinstance(b, tuple) or a.t == "float" else (b,) * 3), in2=(W[a.t], a))
    bt = b.t if isinstance(b, V) else a.t if isinstance(b, tuple) else "float"
    if a.t == "float" and bt != "float": return op(k, b, a)
    fa = "FA" if a.t != "float" and bt == "float" else ""
    return node(f"ND_{k}_{a.t}{fa}", a.t, in1=(W[a.t], a), in2=("float" if fa else W[a.t], b))
def f1(k, a, **e): return node(f"ND_{k}_{a.t}", a.t, **{"in": (W[a.t], a)}, **e)
def norm(a): return f1("normalize", a)
def dot(a, b): return node(f"ND_dotproduct_{a.t}", "float", in1=(W[a.t], a), in2=(W[a.t], b))
def sat(a): return node("ND_clamp_float", "float", **{"in": ("float", a)}, low=("float", 0.0), high=("float", 1.0))
def smooth(a, lo, hi): return node("ND_smoothstep_float", "float", **{"in": ("float", a)}, low=("float", lo), high=("float", hi))
def mix(a, b, k):
    t = next((x.t for x in (a, b) if isinstance(x, V)), "float"); return node(f"ND_mix_{t}", t, bg=(W[t], a), fg=(W[t], b), mix=("float", k))
def sep(a): return node(f"ND_separate3_{a.t}", {"outr" if a.t == "color3" else "outx": "float", "outg" if a.t == "color3" else "outy": "float", "outb" if a.t == "color3" else "outz": "float"}, **{"in": (W[a.t], a)})
def rgb(r, g, b): return node("ND_combine3_color3", "color3", in1=("float", r), in2=("float", g), in3=("float", b))
def vec(x, y, z): return node("ND_combine3_vector3", "vector3", in1=("float", x), in2=("float", y), in3=("float", z))
def tex(name, t="color3"): return node(f"ND_image_{t}", t, file=("asset", V(f"@M@.inputs:{name}", "asset")), texcoord=("float2", uv))
def world(k): return node(f"ND_{k}_vector3", "vector3", space=("string", '"world"'))
P = lambda k: V(f"@M@.inputs:{k}", "float")

def build(cut):                         # Solid 实心；Soft 半透明发丝；Cut 硬边镂空（现在没用到）
    global nodes, uv; nodes = []; made.clear()
    uv = node("ND_texcoord_vector2", "vector2")
    base = tex("color"); m = sep(tex("mask")); skin, ao, eye = m["outr"], mix(0.32, 1.0, m["outg"]), m["outb"]          # 缝里再黑也留三成
    nm = sep(tex("bump", "vector3") * 2.0 - (1.0, 1.0, 1.0)); nt = norm(vec(nm["outx"] * P("relief"), nm["outy"] * P("relief"), nm["outz"]))
    rough = sep(tex("rough"))["outr"]
    t = sep(nt); N = norm(world("tangent") * t["outx"] + world("bitangent") * t["outy"] + world("normal") * t["outz"])
    eyeAt = node("ND_realitykit_cameraposition_vector3", "vector3", space=("string", '"world"')); v = norm(eyeAt - node("ND_position_vector3", "vector3", space=("string", '"world"')))
    L = (-0.6204, 0.6204, 0.4803)                                  # 窗边来的主光
    d = dot(N, L); hard = sat(d); wide = smooth(d, -0.38, 1.0)
    # 皮肤透光：明暗交界处泛红，影子里不发灰
    flesh = rgb(mix(hard, wide, 0.75), mix(hard, wide, 0.34), mix(hard, wide, 0.22)); c = mix(hard, wide, 0.15); cloth = rgb(c, c, c)
    k = P("key"); shade = mix(1.0, ao, 0.85)
    out = base * mix(cloth, flesh, skin) * (1.0, 0.95, 0.88) * (k * shade)
    # 边缘的细绒毛、布料的毛边
    rim = node("ND_power_float", "float", in1=("float", sat(1.0 - dot(N, v))), in2=("float", 3.5))
    out = out + base * (rim * (0.08 if cut else mix(0.30, 0.16, skin)) * k * ao)
    # 主光留下的油光和眼神光
    r = mix(rough, 0.10, eye); a2 = node("ND_max_float", "float", in1=("float", r * r * r * r), in2=("float", 0.0016))
    nh = sat(dot(N, norm(v + L))); q = nh * nh * (a2 - 1.0) + 1.0
    spec = node("ND_min_float", "float", in1=("float", a2 / (q * q * 4.0) * 0.035), in2=("float", 1.2)) * hard * k * ao
    if cut: spec = spec * 0.6                           # 头发一层叠一层，反光太强会发灰
    out = out + rgb(spec, spec, spec)
    # 贴图接缝上个别点的切线是空的，会算出无效值，画面上就是一颗白点；夹一下
    out = node("ND_clamp_color3FA", "color3", **{"in": ("color3f", out)}, low=("float", 0.0), high=("float", 3.0))
    surf = dict(baseColor=("color3f", base), emissiveColor=("color3f", out), normal=("float3", nt), roughness=("float", r), metallic=("float", 0.0),
                ambientOcclusion=("float", ao), specular=("float", 0.12 if cut else mix(0.14, 0.42, skin)), clearcoat=("float", eye), clearcoatRoughness=("float", 0.03))
    if cut == "Cut": surf |= dict(opacity=("float", sep(tex("alpha"))["outr"]), opacityThreshold=("float", P("cutoff")))
    if cut == "Soft": surf |= dict(opacity=("float", smooth(sep(tex("alpha"))["outr"], 0.0, 0.80)))
    L_ = [f'        def Shader "Surface"', "        {", '            uniform token info:id = "ND_realitykit_pbr_surfaceshader"']
    for a, (ty, x) in surf.items(): L_.append(f"            {ty} inputs:{a}.connect = <{x.p}>" if isinstance(x, V) else f"            {ty} inputs:{a} = {lit(x)}")
    nodes.append("\n".join(L_ + ["            token outputs:out", "        }"]))
    name = cut or "Solid"; tx = ["color", "bump", "rough", "mask"] + (["alpha"] if cut else [])
    head = [f'    def Material "{name}"', "    {"] + [f"        asset inputs:{x}" for x in tx] + ["        float inputs:key = 0.55", "        float inputs:relief = 1.2"] + (["        float inputs:cutoff = 0.16"] if cut == "Cut" else [])
    head.append(f"        token outputs:mtlx:surface.connect = <@M@/Surface.outputs:out>")
    return "\n".join(head + nodes + ["    }"]).replace("@M@", "/People/" + name)
# 一种材质一个文件：RealityKit 每载入一种都会把整个文件读一遍，放一起会慢好几倍
for k in (None, "Soft"):
    n = 0; s = '#usda 1.0\n(\n    defaultPrim = "People"\n    metersPerUnit = 1\n    upAxis = "Y"\n)\n\ndef Xform "People"\n{\n' + build(k) + "\n}\n"
    f = "People" + (k or "Solid") + ".usda"; open(os.path.join(os.path.dirname(__file__), "../MahjongApp/Room", f), "w").write(s); print(f, len(nodes), "个节点")
