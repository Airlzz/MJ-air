"""表情形变只留真正会动的点。blender -b --factory-startup --python Tools/sparse_face.py -- <一个或多个 .usdz>（原地改）
Blender 导出时每种表情都给全身每个点存一份位移，绝大多数是 0；运行时系统照样逐点去加，白费处理器和显卡，文件也大三四倍。"""
import sys, os, shutil, tempfile, zipfile, numpy as np
from pxr import Usd, UsdSkel, UsdGeom, Sdf, Vt
for path in sys.argv[sys.argv.index("--") + 1:]:
    d = tempfile.mkdtemp(); z = zipfile.ZipFile(path); names = z.namelist(); z.extractall(d); usdc = next(n for n in names if n.endswith(".usdc")); before = os.path.getsize(path)
    st = Usd.Stage.Open(os.path.join(d, usdc)); tall = 0
    for p in st.Traverse():
        if p.IsA(UsdGeom.Mesh): P = np.array(UsdGeom.Mesh(p).GetPointsAttr().Get()); tall = max(tall, float(np.ptp(P, 0).max())); p.RemoveProperty("primvars:colorSet0"); p.RemoveProperty("primvars:colorSet0:indices")
    eps = tall / 1.8 * 6e-5; kept = []                       # 0.06 毫米以下的挪动看不见
    for p in st.Traverse():
        if not p.IsA(UsdSkel.BlendShape): continue
        b = UsdSkel.BlendShape(p); o = np.array(b.GetOffsetsAttr().Get(), np.float32); i = b.GetPointIndicesAttr().Get(); i = np.array(i, np.int32) if i else np.arange(len(o), dtype=np.int32)
        k = np.linalg.norm(o, axis=1) > eps
        if not k.any(): k[0] = True
        b.GetOffsetsAttr().Set(Vt.Vec3fArray.FromNumpy(o[k])); b.CreatePointIndicesAttr().Set(Vt.IntArray.FromNumpy(i[k])); kept.append(int(k.sum()))
        if p.HasAttribute("normalOffsets"): p.RemoveProperty("normalOffsets")
    st.GetRootLayer().Export(os.path.join(d, "new.usdc")); os.replace(os.path.join(d, "new.usdc"), os.path.join(d, usdc))
    # 重新打包：不压缩、每个文件按 64 字节对齐（usdz 的规定），第一个是主文件；换脸时要直接从里面取贴图
    with zipfile.ZipFile(os.path.join(d, "out.usdz"), "w", zipfile.ZIP_STORED) as w:
        for n in [usdc] + [n for n in names if n != usdc and not n.endswith("/")]:
            i = zipfile.ZipInfo(n, (2026, 1, 1, 0, 0, 0)); i.external_attr = 0o644 << 16; at = w.fp.tell() + 30 + len(n.encode()); pad = (-at) % 64; pad += 64 if 0 < pad < 4 else 0
            if pad: i.extra = b"\x86\x19" + (pad - 4).to_bytes(2, "little") + bytes(pad - 4)
            w.writestr(i, open(os.path.join(d, n), "rb").read())
    shutil.move(os.path.join(d, "out.usdz"), path); shutil.rmtree(d)
    print("SPARSE", os.path.basename(path), f"{before >> 10} → {os.path.getsize(path) >> 10} KB", "每种表情平均", sum(kept) // max(1, len(kept)), "点")
