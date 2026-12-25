"""给房间模型减面（保留烘焙贴图的展开图）。blender -b --factory-startup --python Tools/room/slim.py -- <room.usdc> <输出.usdc>
棋牌室大部分东西离镜头两三米，原来 10 万个面里多半是看不出来的倒角。只改网格，名字、层级、材质都不动。"""
import bpy, sys, numpy as np
from pxr import Usd, UsdGeom, Vt
SRC, OUT = sys.argv[sys.argv.index("--") + 1:][:2]
st = Usd.Stage.Open(SRC); a = b = 0
for p in list(st.Traverse()):
    if not p.IsA(UsdGeom.Mesh): continue
    m = UsdGeom.Mesh(p); cnt = np.array(m.GetFaceVertexCountsAttr().Get()); a += len(cnt)
    path = str(p.GetPath()); r = 1 if len(cnt) < 2500 or "chairs" in path or path in ("/root/furn__r30/furn_469", "/root/furn__r60/furn_471") else .6 if "plant" in path else .40          # 椅子离镜头近、小圆几的台面是薄片，不动
    if r == 1: b += len(cnt); continue
    pts = np.array(m.GetPointsAttr().Get(), np.float32); idx = np.array(m.GetFaceVertexIndicesAttr().Get()); pv = UsdGeom.PrimvarsAPI(p).GetPrimvar("st"); uv = np.array(pv.ComputeFlattened(), np.float32); assert (cnt == 3).all(), path
    me = bpy.data.meshes.new("m"); me.from_pydata(pts.tolist(), [], idx.reshape(-1, 3).tolist()); me.uv_layers.new(name="st").data.foreach_set("uv", uv.ravel())
    # 展开图的接缝不能塌，不然贴图会扯花
    nrm = np.array(m.GetNormalsAttr().Get(), np.float32); me.normals_split_custom_set(nrm.tolist())
    o = bpy.data.objects.new("o", me); bpy.context.scene.collection.objects.link(o);  d = o.modifiers.new("d", "DECIMATE"); d.ratio = r; d.use_collapse_triangulate = True
    # 光滑感照抄原来的，不然圆的地方会露出棱面
    me2 = me.copy(); src = bpy.data.objects.new("s", me2); bpy.context.scene.collection.objects.link(src)
    w = o.modifiers.new("n", "DATA_TRANSFER"); w.object = src; w.use_loop_data = True; w.data_types_loops = {"CUSTOM_NORMAL"}; w.loop_mapping = "POLYINTERP_NEAREST"
    bpy.context.view_layer.update(); e = o.evaluated_get(bpy.context.evaluated_depsgraph_get()); q = e.to_mesh(); q.calc_loop_triangles()
    L = np.array([t.loops for t in q.loop_triangles]).ravel(); V = np.array([t.vertices for t in q.loop_triangles]).ravel()
    P = np.array([v.co for v in q.vertices], np.float32); N = np.array([c.vector for c in q.corner_normals], np.float32)[L]; U = np.array([x.uv for x in q.uv_layers[0].data], np.float32)[L]
    m.GetPointsAttr().Set(Vt.Vec3fArray.FromNumpy(P)); m.GetFaceVertexIndicesAttr().Set(Vt.IntArray.FromNumpy(V.astype(np.int32))); m.GetFaceVertexCountsAttr().Set(Vt.IntArray.FromNumpy(np.full(len(V) // 3, 3, np.int32)))
    m.GetNormalsAttr().Set(Vt.Vec3fArray.FromNumpy(N)); m.SetNormalsInterpolation("faceVarying"); pv.Set(Vt.Vec2fArray.FromNumpy(U))
    if pv.IsIndexed(): pv.BlockIndices()
    m.GetExtentAttr().Set(UsdGeom.PointBased.ComputeExtent(m.GetPointsAttr().Get())); b += len(V) // 3; print("SLIM", path, len(cnt), "→", len(V) // 3)
st.GetRootLayer().Export(OUT); print("SLIM 合计", a, "→", b)
