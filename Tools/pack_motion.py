"""把 bake_motion.py 的结果合成 motion.bin：4 字节头长 + JSON + 数据。四元数存 xyz（int16，w 取正反推）。
python3 Tools/pack_motion.py <npz 目录> <输出文件>"""
import json, sys, glob, os, struct
import numpy as np
D, OUT = sys.argv[1:3]; head = {"clips": {}}; blob = bytearray()
for g in "mf":
    r = np.load(f"{D}/_ref_{g}.npz"); head[g] = dict(dirs=[[round(float(x), 5) for x in v] for v in r["dirs"]], leg=float(r["leg"]), ankle=float(r["ankle"])); head["bones"] = [b[6:].lower().replace(" ", "") for b in r["bones"]]
for f in sorted(glob.glob(f"{D}/[mf]_*.npz")):
    z = np.load(f); n = os.path.basename(f)[:-4]; q, p, a = z["q"], z["p"], z["a"]
    # 脚踩没踩住：脚踝低、移动慢
    v = np.linalg.norm(np.diff(a[:, :2], axis=0, append=a[-1:, :2]), axis=2) * 30; low = a[:, :2, 1] - a[:, :2, 1].min()
    plant = (v < .28) & (low < .055)
    # 转身坐下、转身站起：把整个人的朝向抽出来单独存，换下一段动作时才接得上
    yaw = np.zeros(len(q), np.float32)
    if n.endswith(("_left", "_right")):
        x, y, zz, w = q[:, 0].T; h = np.unwrap(np.arctan2(2 * (x * zz + w * y), 1 - 2 * (x * x + y * y))); h -= h[0]; end = np.sign(h[-1]) * np.pi / 2
        k = np.hanning(17); k /= k.sum(); h = np.convolve(np.pad(h, 8, mode="edge"), k, "valid"); yaw = (h * end / h[-1]).astype(np.float32); yaw -= yaw[0]
        c, s_ = np.cos(-yaw / 2), np.sin(-yaw / 2); r = np.stack([0 * s_, s_, 0 * s_, c], 1)[:, None]          # Ry(-yaw) * q
        ax, ay, az, aw = np.moveaxis(np.broadcast_to(r, q.shape), -1, 0); bx, by, bz, bw = np.moveaxis(q, -1, 0)
        q = np.stack([aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx, aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz], -1); q = q * np.where(q[..., 3:] < 0, -1, 1)
        d = a - p[:, None]; C, S = np.cos(-yaw)[:, None], np.sin(-yaw)[:, None]; a = p[:, None] + np.stack([d[..., 0] * C + d[..., 2] * S, d[..., 1], -d[..., 0] * S + d[..., 2] * C], -1)
    head["clips"][n] = dict(at=len(blob), n=len(q))
    blob += p.astype("<f4").tobytes() + a[:, :2].astype("<f4").tobytes() + yaw.astype("<f4").tobytes() + plant.astype("<u1").tobytes()
    if len(blob) % 2: blob += b"\0"
    head["clips"][n]["q"] = len(blob); blob += np.round(q[..., :3] * 32767).astype("<i2").tobytes()
    while len(blob) % 4: blob += b"\0"
j = json.dumps(head, separators=(",", ":")).encode(); j += b" " * (-len(j) % 4)
open(OUT, "wb").write(struct.pack("<I", len(j)) + j + blob); print(len(head["clips"]), "段", round(sum(c["n"] for c in head["clips"].values()) / 30), "秒", round(len(blob) / 1e6, 1), "MB")
