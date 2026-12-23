"""把房间里会动的家具从合并的大网格里拆出来：四把牌椅、四张圆凳、休息区的茶桌、椅子、茶壶、茶杯、抱枕，还有右墙的福字（主页的按钮在它前面，要收起来）。
直接改 USD 数据，不动顶点和 UV，所以烘焙好的贴图照用。拆出来的名字 = 贴图组__光泽度__标签。
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python Tools/room/split.py -- MahjongApp/Room
拆过的会跳过，重复运行没有副作用。重新烘焙房间（room.py）之后要再跑一次。"""
import sys, os
import numpy as np
from pxr import Usd, UsdGeom, Sdf, Vt
OUT = sys.argv[sys.argv.index("--") + 1]

def quarter(x, z): return "s%d" % (0 if z > abs(x) else 2 if -z > abs(x) else 1 if x > 0 else 3)

def tag(group, lo, hi):
    """lo/hi = 小块的包围盒（x 右、y 上、z 朝本家）。返回标签或 None。"""
    x, y, z = (lo + hi) / 2
    if group == "chairs": return quarter(x, z)
    if group == "ht" and max(abs(x), abs(z)) > .47 and hi[1] < .48: return quarter(x, z)
    if group == "props": return "fu" if lo[0] > 5.0 and lo[1] > 1.3 and hi[1] < 2.15 and .55 < hi[2] - lo[2] < .75 else None
    if group != "furn": return None
    if lo[1] > .775 and -1.10 < z < -.84:
        if 3.55 < x < 3.755: return "pot"
        if 3.755 <= x < 3.95: return "cups"
    if 2.60 < lo[0] and hi[0] < 4.50 and lo[2] > -1.42 and hi[2] < -.54: return "teatable"
    if hi[1] < 1.1 and lo[2] > -.75 and hi[2] < .12:
        if 2.75 < lo[0] and hi[0] < 3.50: return "chairL"
        if 3.60 < lo[0] and hi[0] < 4.40: return "chairR"
    if (x - 4.85) ** 2 + (z - 1.85) ** 2 < .45 ** 2 and hi[1] - lo[1] < 1.4 and max(hi[0] - lo[0], hi[2] - lo[2]) < .6: return "plant"      # 门边那盆绿萝，主页的机位在它那里
    if .40 < lo[1] and hi[1] < 1.0 and -2.1 < z < -1.6 and hi[1] - lo[1] > .3 and .36 < hi[0] - lo[0] < .48:
        for i, px in enumerate((2.93, 3.33)):
            if abs(x - px) < .04: return "pillow%d" % i
    return None

def islands(pts, tri):
    _, first = np.unique(np.round(pts, 4), axis=0, return_inverse=True); first = first.ravel()      # 硬边处重合的顶点并起来
    par = np.arange(first.max() + 1)
    def find(a):
        while par[a] != a: par[a] = par[par[a]]; a = par[a]
        return a
    for a, b, c in first[tri]:
        a, b, c = find(a), find(b), find(c); par[b] = a; par[find(c)] = a
    return np.array([find(first[t[0]]) for t in tri])

for f in ("room", "handtable"):
    path = os.path.join(OUT, f + ".usdc"); st = Usd.Stage.Open(path); jobs = []
    for prim in st.Traverse():
        name = prim.GetParent().GetName()
        if prim.IsA(UsdGeom.Mesh) and name.count("__") == 1 and name.split("__")[0] in ("chairs", "ht", "furn", "props"): jobs.append(prim)
    for prim in jobs:
        name = prim.GetParent().GetName(); m = UsdGeom.Mesh(prim); group = name.split("__")[0]
        pts = np.array(m.GetPointsAttr().Get()); tri = np.array(m.GetFaceVertexIndicesAttr().Get()).reshape(-1, 3)
        nrm = np.array(m.GetNormalsAttr().Get()); st_ = UsdGeom.PrimvarsAPI(prim).GetPrimvar("st"); uv = np.array(st_.ComputeFlattened())
        assert (len(nrm) == len(tri) * 3) and len(uv) == len(tri) * 3, (name, len(nrm), len(uv), len(tri))
        world = np.stack([pts[:, 0], pts[:, 2], -pts[:, 1]], 1); isl = islands(pts, tri); lab = np.empty(len(tri), object)
        for i in np.unique(isl):
            p = world[tri[isl == i].ravel()]; lab[isl == i] = tag(group, p.min(0), p.max(0)) or ""
        for t in sorted(set(lab)):
            sel = lab == t; k = np.repeat(sel, 3)
            used, idx = np.unique(tri[sel].ravel(), return_inverse=True)
            if t == "": dst = m
            else:
                x = UsdGeom.Xform.Define(st, f"/root/{name}__{t}"); dst = UsdGeom.Mesh.Define(st, x.GetPath().AppendChild(t))
                dst.CreateSubdivisionSchemeAttr("none")
            p = pts[used]
            dst.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(p.astype(np.float32))); dst.CreateFaceVertexIndicesAttr(Vt.IntArray.FromNumpy(idx.ravel().astype(np.int32)))
            dst.CreateFaceVertexCountsAttr(Vt.IntArray([3] * int(sel.sum()))); dst.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(nrm[k].astype(np.float32))); dst.SetNormalsInterpolation("faceVarying")
            dst.CreateExtentAttr(Vt.Vec3fArray.FromNumpy(np.stack([p.min(0), p.max(0)]).astype(np.float32)))
            pv = UsdGeom.PrimvarsAPI(dst).CreatePrimvar("st", Sdf.ValueTypeNames.TexCoord2fArray, "faceVarying"); pv.Set(Vt.Vec2fArray.FromNumpy(uv[k].astype(np.float32)))
            if pv.IsIndexed(): pv.BlockIndices()
            w = world[used]; print("PART", f, name, t or "（剩下的）", int(sel.sum()), np.round(w.min(0), 2), np.round(w.max(0), 2))
        if "" not in set(lab): st.RemovePrim(prim.GetParent().GetPath())
    if jobs: st.GetRootLayer().Export(path + ".tmp.usdc"); os.replace(path + ".tmp.usdc", path)
