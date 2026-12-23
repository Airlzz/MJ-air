"""右墙福字后面那块墙，烘焙时照不到光，是黑的；门边绿萝的影子也烘在墙上。主页会把这两样收起来，所以按周围的墙补平。重新烘焙后、split.py 之后跑一次。
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python Tools/room/patch_wall.py -- MahjongApp/Room"""
import sys, os, numpy as np, bpy
from pxr import Usd, UsdGeom
R = sys.argv[sys.argv.index("--") + 1]
X, AREAS = 5.2, [(1.35, 2.09, -.37, .37), (1.02, 1.72, 1.30, 2.27)]          # 福字的框略大一点；绿萝的影子
f = os.path.join(R, "room_shell.jpg"); img = bpy.data.images.load(os.path.abspath(f)); W, H = img.size
px = np.array(img.pixels[:], np.float32).reshape(H, W, 4)
st = Usd.Stage.Open(os.path.join(R, "room.usdc")); done = 0
def uv_at(P, T, y, z):          # 世界坐标 → 贴图坐标
    A = np.array([[P[0][1], P[1][1], P[2][1]], [P[0][2], P[1][2], P[2][2]], [1, 1, 1]])
    if abs(np.linalg.det(A)) < 1e-9: return None
    w = np.linalg.solve(A, np.array([y, z, 1])); return None if w.min() < -1e-4 else w @ T
for prim in st.Traverse():
    if not prim.IsA(UsdGeom.Mesh) or not prim.GetParent().GetName().startswith("shell__"): continue
    m = UsdGeom.Mesh(prim); p = np.array(m.GetPointsAttr().Get()); tri = np.array(m.GetFaceVertexIndicesAttr().Get()).reshape(-1, 3)
    uv = np.array(UsdGeom.PrimvarsAPI(prim).GetPrimvar("st").ComputeFlattened()).reshape(-1, 3, 2); w = np.stack([p[:, 0], p[:, 2], -p[:, 1]], 1)[tri]
    wall = [(a, b) for a, b in zip(w, uv) if a[:, 0].min() > X and np.ptp(a[:, 0]) < .01]
    def find(y, z):
        for a, b in wall:
            r = uv_at(a, b, y, z)
            if r is not None: return r
    for Y0, Y1, Z0, Z1 in AREAS:
        c = [find(y, z) for y, z in ((Y0, Z0), (Y0, Z1), (Y1, Z0), (Y1, Z1))]
        if any(q is None for q in c): continue
        c = np.array(c) * [W, H]; x0, y0 = np.floor(c.min(0)).astype(int); x1, y1 = np.ceil(c.max(0)).astype(int)
        print("PATCH", prim.GetPath(), (x0, y0, x1, y1), "原来的中心", px[(y0 + y1) // 2, (x0 + x1) // 2, :3])
        k = 3; L, Rr = px[y0:y1, x0-k-4:x0-4].mean(1), px[y0:y1, x1+4:x1+k+4].mean(1); B, T = px[y0-k-4:y0-4, x0:x1].mean(0), px[y1+4:y1+k+4, x0:x1].mean(0)
        v, u = np.mgrid[0:y1-y0, 0:x1-x0]; u = ((u + .5) / (x1 - x0))[..., None]; v = ((v + .5) / (y1 - y0))[..., None]
        du, dv = np.minimum(u, 1 - u), np.minimum(v, 1 - v); a = dv / (du + dv)
        fill = a * (L[:, None] * (1 - u) + Rr[:, None] * u) + (1 - a) * (B[None] * (1 - v) + T[None] * v)
        fill[..., :3] += np.random.default_rng(1).normal(0, .006, fill.shape[:2] + (1,))          # 一点细颗粒，不然太平
        px[y0:y1, x0:x1] = fill; done += 1
if done:
    img.pixels = np.clip(px, 0, 1).ravel(); S = bpy.context.scene; S.render.image_settings.file_format = "JPEG"
    img.file_format = "JPEG"; img.filepath_raw = os.path.abspath(f); img.save(quality=93)
print("PATCHED", done)
