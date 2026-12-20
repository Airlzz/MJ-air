"""烘焙结果 → App 贴图：光照去噪后乘回颜色，高光软压缩，存 JPEG。
python3 post.py <bake 目录> <输出目录>"""
import sys, os, glob, shutil
import numpy as np
from PIL import Image, ImageFilter
src, out = sys.argv[1:3]; EXPO = float(os.environ.get("EXPO", "1.0")); os.makedirs(out, exist_ok=True)
LIMIT = {"furn": 2048}

def med(a):   # 3×3 中值去噪点 + 轻微平滑
    p = np.pad(a, ((1, 1), (1, 1), (0, 0)), mode="edge")
    st = np.stack([p[1 + y:p.shape[0] - 1 + y, 1 + x:p.shape[1] - 1 + x] for y in (-1, 0, 1) for x in (-1, 0, 1)])
    return np.median(st, 0)
def smooth(a):
    p = np.pad(a, ((1, 1), (1, 1), (0, 0)), mode="edge")
    return (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:] + 2 * p[1:-1, 1:-1]) / 6
def upsample(a, n):
    return np.stack([np.asarray(Image.fromarray(a[..., c]).resize((n, n), Image.BILINEAR)) for c in range(3)], -1)

for f in sorted(glob.glob(src + "/*.npz")):
    g = os.path.basename(f)[:-4]; z = np.load(f); col = z["color"].astype(np.float32); n = col.shape[0]
    light = smooth(med(z["light"].astype(np.float32)))
    c = (col * upsample(light, n) + z["emit"].astype(np.float32)) * EXPO
    c = c.mean(-1, keepdims=True) * .14 + c * .86      # 线性光下颜色偏艳，收一点
    k = .7; c = np.where(c > k, k + (1 - k) * (1 - np.exp(-(c - k) / (1 - k))), c)      # 高光软肩
    s = np.where(c <= .0031308, c * 12.92, 1.055 * np.clip(c, 1e-6, None) ** (1 / 2.4) - .055)
    im = Image.fromarray((np.clip(s, 0, 1) * 255 + .5).astype(np.uint8)[::-1])
    if g in LIMIT: im = im.resize((LIMIT[g],) * 2, Image.LANCZOS)
    im.save(f"{out}/room_{g}.jpg", quality=90, subsampling=0); print(g, im.size, "mean", c.mean().round(3), os.path.getsize(f"{out}/room_{g}.jpg") // 1024, "KB")
shutil.copy(src + "/room.usdc", out); 
# 环境图：台呢的绿光映到脸上会发青，把下半球（桌面部分）去色并压暗一点；再写回 RGBE
import subprocess
raw = subprocess.run(["ffmpeg", "-v", "error", "-i", src + "/env.hdr", "-f", "rawvideo", "-pix_fmt", "gbrpf32le", "-"], capture_output=True, check=True).stdout
a = np.frombuffer(raw, np.float32).reshape(3, 512, 1024)[[2, 0, 1]].transpose(1, 2, 0).copy()
lum = a @ np.array([.3, .6, .1], np.float32); w = np.clip((np.arange(512) - 320) / 50, 0, 1)[:, None, None]
g_ = np.array([.94, 1.0, 1.10], np.float32); a = a * g_      # 室内灯偏黄，环境光往中性收一点
a = a * (1 - w) + (a * .12 + lum[..., None] * np.array([1.12, .98, .84], np.float32) * .88) * .75 * w
m = a.max(-1); e = np.ceil(np.log2(np.maximum(m, 1e-9))); sc = 256 / 2.0 ** e
px = np.concatenate([np.clip(a * sc[..., None], 0, 255), np.where(m > 1e-9, e + 128, 0)[..., None]], -1).astype(np.uint8)
with open(out + "/room_env.hdr", "wb") as f: f.write(b"#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y 512 +X 1024\n" + px.tobytes())
