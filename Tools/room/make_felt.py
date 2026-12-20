"""台呢：颜色 + 法线（可无缝平铺）。python3 make_felt.py <输出目录>"""
import sys, numpy as np
from PIL import Image
out = sys.argv[1]; N = 1024; rng = np.random.default_rng(2)
def band(lo, hi, aniso=1):          # 频域噪声，天然无缝
    f = np.fft.fft2(rng.normal(size=(N, N))); k = np.hypot(np.fft.fftfreq(N)[:, None] * N * aniso, np.fft.fftfreq(N)[None] * N)
    a = np.fft.ifft2(f * np.exp(-(k / hi) ** 2) * (1 - np.exp(-(k / lo) ** 2))).real; return a / a.std()
def fibers(n, L):                   # 一根根短绒毛
    a = np.zeros((N, N)); x, y = rng.random((2, n)) * N; t = rng.normal(0, .9, n); b = rng.normal(0, .02, n); s = rng.normal(1, .4, n)
    for i in range(L): a[(y.astype(int)) % N, (x.astype(int)) % N] += s * np.sin(np.pi * i / L); x += np.cos(t); y += np.sin(t); t += b
    return (a - a.mean()) / a.std()
fib = fibers(90000, 26); h = .55 * fib + .35 * band(60, 220) + .25 * band(6, 30)
v = 1 + .050 * fib + .035 * band(50, 200) + .022 * band(2, 7)
c = np.array([.070, .315, .225])[None, None] * v[..., None]; c += .012 * np.clip(fib, 0, 3)[..., None]
Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8)).save(out + "/felt.jpg", quality=92)
gx = np.roll(h, -1, 1) - np.roll(h, 1, 1); gy = np.roll(h, -1, 0) - np.roll(h, 1, 0)
n = np.stack([-gx * .16, gy * .16, np.ones_like(h)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
Image.fromarray(((n * .5 + .5) * 255).astype(np.uint8)).save(out + "/felt_n.png")
