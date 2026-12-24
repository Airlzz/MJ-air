"""Rocketbox 动作捕捉（MIT）→ MahjongApp/Characters/motion.bin。
blender -b --factory-startup --python Tools/bake_motion.py -- <动作目录> <男参考 fbx> <女参考 fbx> <输出目录> <片段名…>
每段 30 帧/秒。存的是每根骨头相对参考站姿转了多少（人物坐标系：右 x、上 y、后 z），换到别的人物身上只要对齐参考站姿。
每段先单独存成 <名字>.npz，最后 pack_motion.py 合成一个文件。"""
import bpy, sys, os, re
import numpy as np
SRC, RM, RF, OUT, *NAMES = sys.argv[sys.argv.index("--") + 1:]
os.makedirs(OUT, exist_ok=True)
BODY = "Pelvis,Spine,Spine1,Spine2,Neck,Head".split(",") + [f"{s} {b}" for s in "LR" for b in ("Clavicle", "UpperArm", "Forearm", "Hand", "Thigh", "Calf", "Foot", "Toe0")]
FING = [f"{s} Finger{a}{b}" for s in "LR" for a in range(5) for b in ("", "1", "2")]
BONES = ["Bip01 " + b for b in BODY + FING]
CHILD = {"Pelvis": "Spine", "Spine": "Spine1", "Spine1": "Spine2", "Spine2": "Neck", "Neck": "Head"}
for s in "LR":
    CHILD |= {f"{s} Clavicle": f"{s} UpperArm", f"{s} UpperArm": f"{s} Forearm", f"{s} Forearm": f"{s} Hand", f"{s} Hand": f"{s} Finger2", f"{s} Thigh": f"{s} Calf", f"{s} Calf": f"{s} Foot", f"{s} Foot": f"{s} Toe0"}
    for a in range(5): CHILD |= {f"{s} Finger{a}": f"{s} Finger{a}1", f"{s} Finger{a}1": f"{s} Finger{a}2"}
C = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]], float)          # Blender（面朝 -y、上 z）→ 人物坐标系
def load(p):
    bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.fbx(filepath=p, use_image_search=False)
    return next(o for o in bpy.data.objects if o.type == "ARMATURE")
def rotm(m): u, _, v = np.linalg.svd(np.array(m)[:3, :3]); return u @ v
def quat(m):                                                     # (n,3,3) → xyzw
    q = np.empty((len(m), 4)); K = np.empty((len(m), 4, 4)); a = m
    K[:, 0] = np.stack([a[:, 0, 0] - a[:, 1, 1] - a[:, 2, 2], a[:, 1, 0] + a[:, 0, 1], a[:, 2, 0] + a[:, 0, 2], a[:, 2, 1] - a[:, 1, 2]], 1)
    K[:, 1] = np.stack([a[:, 1, 0] + a[:, 0, 1], a[:, 1, 1] - a[:, 0, 0] - a[:, 2, 2], a[:, 2, 1] + a[:, 1, 2], a[:, 0, 2] - a[:, 2, 0]], 1)
    K[:, 2] = np.stack([a[:, 2, 0] + a[:, 0, 2], a[:, 2, 1] + a[:, 1, 2], a[:, 2, 2] - a[:, 0, 0] - a[:, 1, 1], a[:, 1, 0] - a[:, 0, 1]], 1)
    K[:, 3] = np.stack([a[:, 2, 1] - a[:, 1, 2], a[:, 0, 2] - a[:, 2, 0], a[:, 1, 0] - a[:, 0, 1], a[:, 0, 0] + a[:, 1, 1] + a[:, 2, 2]], 1)
    w, v = np.linalg.eigh(K / 3); q = v[:, :, 3]; return q * np.where(q[:, 3:] < 0, -1, 1)
ref = {}
for g, p in (("m", RM), ("f", RF)):
    r = load(p); W = np.array(r.matrix_world); R = {}; H = {}
    for b in r.data.bones:
        m = W @ np.array(b.matrix_local); R[b.name] = rotm(m); H[b.name] = C @ m[:3, 3]
    ref[g] = (np.stack([C @ R[b] for b in BONES]), H)
    d = np.stack([(lambda k: (H["Bip01 " + CHILD[k]] - H["Bip01 " + k]) if k in CHILD else np.zeros(3))(b[6:]) for b in BONES]); n = np.linalg.norm(d, axis=1, keepdims=True); d = np.where(n > 1e-6, d / np.maximum(n, 1e-9), 0)
    leg = np.linalg.norm(H["Bip01 L Calf"] - H["Bip01 L Thigh"]) + np.linalg.norm(H["Bip01 L Foot"] - H["Bip01 L Calf"])
    np.savez(f"{OUT}/_ref_{g}.npz", dirs=d, leg=leg, ankle=H["Bip01 L Foot"][1], bones=np.array(BONES)); print("REF", g, "leg", round(leg, 3), "ankle", round(H["Bip01 L Foot"][1], 3))
for n in NAMES:
    g = n[0]; r = load(os.path.join(SRC, n + ".max.fbx")); a = r.animation_data.action; f0, f1 = map(int, a.frame_range); sc = bpy.context.scene
    f1 = min(f1, f0 + 30 * 26)                                   # 最长 26 秒
    Gi = np.transpose(ref[g][0], (0, 2, 1)); Q = []; P = []; A = []; err = []
    pb = [r.pose.bones[b] for b in BONES]; H = ref[g][1]
    for f in range(f0, f1 + 1):
        sc.frame_set(f); W = np.array(r.matrix_world); M = [W @ np.array(b.matrix) for b in pb]
        G = np.stack([C @ rotm(m) for m in M]); D = G @ Gi; Q.append(D); X = np.stack([C @ m[:3, 3] for m in M]); P.append(X[0]); A.append(X[[BONES.index("Bip01 L Foot"), BONES.index("Bip01 R Foot"), BONES.index("Bip01 L Hand"), BONES.index("Bip01 R Hand")]])
        if (f - f0) % 40 == 0:                                   # 自检：拿参考人物的骨头长度顺着算一遍，看手落在哪
            for s in "LR":
                p = X[BONES.index(f"Bip01 {s} UpperArm")].copy()
                for k in ("UpperArm", "Forearm"): p += D[BONES.index(f"Bip01 {s} {k}")] @ (H[f"Bip01 {s} {CHILD[s + ' ' + k][2:]}"] - H[f"Bip01 {s} {k}"])
                err.append(np.linalg.norm(p - X[BONES.index(f"Bip01 {s} Hand")]))
    Q = np.stack(Q); q = np.stack([quat(Q[:, j]) for j in range(Q.shape[1])], 1)
    np.savez_compressed(f"{OUT}/{n}.npz", q=q.astype(np.float32), p=np.stack(P).astype(np.float32), a=np.stack(A).astype(np.float32)); print("CLIP", n, len(q), "帧 手误差", round(float(np.max(err)) * 100, 1), "cm")
