"""麻将牌面：照实物照片画——白玉底、魏碑刻字、三色漆（红、蓝、绿）、深刻凹槽。
python3 Tools/make_tiles.py   → MahjongApp/Tiles/t_<花色><点数>.jpg 和 _n.png（法线）"""
import os, math, glob
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "MahjongApp", "Tiles"); os.makedirs(OUT, exist_ok=True)
W, H, K = 384, 512, 4                      # 牌面 30×40mm，4 倍超采样
BASE = (243, 243, 237)
RED, INK, GRN = (200, 30, 34), (34, 42, 148), (20, 112, 58)      # 传统三色：红、蓝、绿
FONT = next(iter(glob.glob("/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/WeibeiTC-Bold.otf")), None)
assert FONT, "需要魏碑字体：打开“字体册”下载 魏碑-繁"

class Face:
    def __init__(s): s.layers = []
    def new(s, col): m = Image.new("L", (W * K, H * K), 0); s.layers.append((m, col)); return ImageDraw.Draw(m)
    def glyph(s, ch, cx, cy, w, h, col):     # 把字拉成指定宽高
        f = ImageFont.truetype(FONT, 1400); t = Image.new("L", (2200, 2200), 0); ImageDraw.Draw(t).text((1100, 1100), ch, font=f, fill=255, anchor="mm", stroke_width=10)
        t = t.crop(t.getbbox()).resize((int(w * K), int(h * K)), Image.LANCZOS)
        m = Image.new("L", (W * K, H * K), 0); m.paste(t, (int((cx - w / 2) * K), int((cy - h / 2) * K))); s.layers.append((m, col))
def E(d, cx, cy, r, v=255): d.ellipse([(cx - r) * K, (cy - r) * K, (cx + r) * K, (cy + r) * K], fill=v)

def dot(f, cx, cy, r, col):                  # 一圈粗环 + 细环 + 圆心，和照片一致
    d = f.new(col); E(d, cx, cy, r); E(d, cx, cy, r * .80, 0); E(d, cx, cy, r * .69); E(d, cx, cy, r * .44, 0); E(d, cx, cy, r * .33); E(d, cx, cy, r * .11, 0)

def stick(f, cx, cy, L, col, ang=0, wd=30):  # 竹节：上下两截鼓肚，中间束腰，一道白芯
    d = f.new(col); ca, sa = math.cos(ang), math.sin(ang)
    def poly(pts, v): d.polygon([((cx + x * ca - y * sa) * K, (cy + x * sa + y * ca) * K) for x, y in pts], fill=v)
    h = L / 2; a = wd / 2
    prof = [(0, .42), (.05, .80), (.13, 1), (.22, .74), (.34, .70), (.42, .95), (.465, .95), (.5, .58)]
    full = prof + [(1 - t, w_) for t, w_ in reversed(prof[:-1])]
    poly([(a * w_, -h + t * L) for t, w_ in full] + [(-a * w_, -h + t * L) for t, w_ in reversed(full)], 255)
    c = a * .17
    for s0, s1 in ((.09, .42), (.58, .91)): poly([(-c, -h + s0 * L), (c, -h + s0 * L), (c * 1.1, -h + s1 * L), (-c * 1.1, -h + s1 * L)], 0)

def zhong(f):                                # 中：枪尖一竖 + 两翼扁口，照片里的写法
    d = f.new(RED); P = lambda pts, v=255: d.polygon([(x * K, y * K) for x, y in pts], fill=v)
    P([(192, 52), (206, 92), (236, 106), (212, 122), (209, 250), (205, 400), (192, 462), (180, 400), (175, 250), (172, 122), (150, 106), (178, 92)])
    P([(60, 176), (104, 190), (150, 172), (192, 166), (240, 172), (284, 186), (330, 172), (298, 204), (286, 246), (258, 284), (222, 292), (192, 296), (140, 296), (116, 280), (100, 240), (90, 206)])
    P([(132, 208), (174, 198), (174, 262), (150, 266), (138, 250)], 0); P([(212, 196), (256, 208), (250, 244), (236, 262), (210, 262)], 0)

def curve(p0, p1, p2, n=24): return [((1 - t) ** 2 * p0[0] + 2 * t * (1 - t) * p1[0] + t * t * p2[0], (1 - t) ** 2 * p0[1] + 2 * t * (1 - t) * p1[1] + t * t * p2[1]) for t in np.linspace(0, 1, n)]
def stroke(d, pts, w0, w1, v=255):           # 由粗到细的刻线
    n = len(pts)
    for i, (x, y) in enumerate(pts):
        t = i / (n - 1); r = (w0 + (w1 - w0) * t) / 2
        if i: d.line([pts[i - 1][0] * K, pts[i - 1][1] * K, x * K, y * K], fill=v, width=max(1, int(r * 2 * K)))
        E(d, x, y, r, v)

def bird(f):                                 # 幺鸡：线刻的雀，尾羽披下来
    g = f.new(GRN)
    stroke(g, curve((250, 112), (205, 92), (190, 150)), 9, 9); stroke(g, curve((190, 150), (120, 205), (118, 300)), 9, 10)
    stroke(g, curve((250, 112), (290, 130), (262, 176)), 9, 8); stroke(g, curve((262, 176), (286, 262), (214, 326)), 9, 10); stroke(g, curve((214, 326), (160, 350), (118, 300)), 10, 9)
    for i in range(5):                        # 翅羽
        y = 206 + i * 24; stroke(g, curve((146 + i * 2, y + 30), (190, y + 26), (236 - i * 8, y - 8)), 8, 4)
    for i in range(5):                        # 胸羽
        stroke(g, curve((206 + i * 9, 160 + i * 17), (222 + i * 7, 166 + i * 17), (232 + i * 5, 158 + i * 19)), 6, 3)
    for i, (dx, dy) in enumerate(((-62, 128), (-40, 148), (-14, 156), (14, 148), (40, 132))):   # 尾羽
        x0, y0 = 140 + i * 12, 318 + i * 4; stroke(g, curve((x0, y0), (x0 + dx * .2, y0 + dy * .5), (x0 + dx, y0 + dy * .92)), 11, 6); E(g, x0 + dx, y0 + dy * .92, 10)
    r = f.new(RED); E(r, 236, 136, 9); r.polygon([(x * K, y * K) for x, y in ((274, 122), (322, 142), (272, 152))], fill=255)
    for i in range(3): stroke(r, curve((214 + i * 14, 98), (206 + i * 16, 74), (214 + i * 22, 56)), 8, 5)
    for x in (196, 226): stroke(r, [(x, 330), (x + 12, 372), (x + 34, 384)], 8, 6)
    stroke(r, curve((152, 250), (190, 236), (222, 262)), 7, 4)

def dots(f, n):
    if n == 1:
        c = (192, 256)
        for r, v, col in ((150, 1, GRN),):
            d = f.new(GRN); E(d, *c, 150); E(d, *c, 137, 0)
            for i in range(20): a = i * math.pi / 10; E(d, c[0] + 116 * math.cos(a), c[1] + 116 * math.sin(a), 13)
            E(d, *c, 92); E(d, *c, 82, 0)
        d = f.new(RED)
        for i in range(10): a = i * math.pi / 5; E(d, c[0] + 56 * math.cos(a), c[1] + 56 * math.sin(a), 17)
        E(d, *c, 30); E(d, *c, 12, 0); return
    P = {2: [(192, 140, 76, GRN), (192, 372, 76, INK)], 3: [(94, 106, 62, INK), (192, 256, 62, RED), (290, 406, 62, GRN)],
         4: [(108, 140, 70, INK), (276, 140, 70, GRN), (108, 372, 70, GRN), (276, 372, 70, INK)],
         5: [(98, 112, 60, INK), (286, 112, 60, GRN), (192, 256, 60, RED), (98, 400, 60, GRN), (286, 400, 60, INK)],
         6: [(116, 106, 58, GRN), (268, 106, 58, GRN)] + [(x, y, 58, RED) for y in (278, 404) for x in (116, 268)],
         7: [(82, 76, 46, GRN), (192, 124, 46, GRN), (302, 172, 46, GRN)] + [(x, y, 53, RED) for y in (300, 418) for x in (122, 262)],
         8: [(x, y, 51, INK) for y in (80, 197, 315, 432) for x in (126, 258)],
         9: [(x, y, 52, c) for y, c in ((98, GRN), (256, RED), (414, INK)) for x in (78, 192, 306)]}[n]
    for x, y, r, c in P: dot(f, x, y, r, c)

def bams(f, n):
    if n == 1: return bird(f)
    L = 184
    if n == 2: S = [(192, 144, GRN), (192, 368, GRN)]
    elif n == 3: S = [(192, 144, GRN), (112, 368, GRN), (272, 368, GRN)]
    elif n == 4: S = [(x, y, GRN if (x < 192) == (y < 256) else INK) for y in (144, 368) for x in (112, 272)]
    elif n == 5: S = [(84, 144, GRN), (300, 144, INK), (84, 368, INK), (300, 368, GRN), (192, 256, RED)]
    elif n == 6: S = [(x, y, GRN if y < 256 else INK) for y in (144, 368) for x in (84, 192, 300)]
    elif n == 7:
        for x, y, c in [(192, 98, RED)] + [(x, y, GRN) for y in (262, 418) for x in (84, 192, 300)]: stick(f, x, y, 138, c, 0, 32)
        return
    elif n == 8:
        for x in (54, 330): stick(f, x, 144, 190, GRN, 0, 30); stick(f, x, 368, 190, INK, 0, 30)
        for s in (-1, 1): stick(f, 192 + s * 45, 142, 178, GRN, s * -.42, 30); stick(f, 192 + s * 45, 370, 178, INK, s * .42, 30)
        return
    else:
        for x, c in ((80, GRN), (192, RED), (304, INK)):
            for y in (96, 256, 416): stick(f, x, y, 138, c, 0, 33)
        return
    for x, y, c in S: stick(f, x, y, L, c, 0, 38)

def build(s, n):
    f = Face()
    if s == "wan": f.glyph("一二三四五六七八九"[n - 1], 192, 140, 196 if n != 1 else 210, [46, 92, 128, 118, 136, 138, 132, 112, 138][n - 1], INK); f.glyph("萬", 192, 346, 244, 232, RED)
    elif s == "tong": dots(f, n)
    elif s == "tiao": bams(f, n)
    elif s == "wind": f.glyph("東南西北"[n - 1], 192, 256, 258, 318, INK)
    elif s == "dragon":
        if n == 1: zhong(f)
        elif n == 2: f.glyph("發", 192, 256, 270, 330, GRN)
        else:
            d = f.new(INK); R = lambda a, v: d.rounded_rectangle([a * K, (a + 18) * K, (W - a) * K, (H - a - 18) * K], 14 * K, fill=v)
            R(62, 255); R(80, 0); R(94, 255); R(101, 0)
    else:
        c = GRN if n <= 4 else RED; f.glyph("春夏秋冬梅蘭竹菊"[n - 1], 192, 296, 238, 262, c); f.glyph("一二三四"[(n - 1) % 4], 78, 92, 74, [20, 44, 60, 54][(n - 1) % 4], RED if n <= 4 else INK)
        d = f.new(GRN if n > 4 else RED); stroke(d, curve((160, 112), (240, 60), (322, 96)), 9, 4)
        for i, (x, y) in enumerate(((210, 74), (256, 66), (300, 78))):
            for k in range(5): a = k * 1.2566 + i; E(d, x + 10 * math.cos(a), y + 10 * math.sin(a), 7.5)
    return f

def render(s, n, f=None):
    f = f or build(s, n); size = (W, H)
    img = np.ones((H, W, 3), np.float32) * np.array(BASE, np.float32); cov = np.zeros((H, W), np.float32)
    for m, c in f.layers:
        a = np.asarray(m.resize(size, Image.LANCZOS), np.float32)[..., None] / 255; img = img * (1 - a) + np.array(c, np.float32) * a; cov = np.maximum(cov, a[..., 0])
    M = Image.fromarray((cov * 255).astype(np.uint8)); b1 = np.asarray(M.filter(ImageFilter.GaussianBlur(1.6)), np.float32) / 255; b2 = np.asarray(M.filter(ImageFilter.GaussianBlur(5)), np.float32) / 255
    h = -(b1 * .65 + b2 * .35)                # 刻槽：边陡底圆
    up = np.roll(b1, 2, 0)                    # 槽壁上沿暗、下沿亮，凹进去的感觉
    img *= (1 - .42 * np.clip(cov - up, 0, 1) * cov)[..., None]; img += (34 * np.clip(np.roll(b1, -2, 0) * 0 + up - cov, 0, 1) * (1 - cov))[..., None] * 0
    img += (26 * cov * np.clip(b1 - b2, 0, 1))[..., None]
    # 漆面积色：槽心略浅，边缘略深
    img *= (1 - .10 * (cov > .5) * (1 - b2))[..., None]
    gx = np.roll(h, -1, 1) - np.roll(h, 1, 1); gy = np.roll(h, -1, 0) - np.roll(h, 1, 0)
    k = 3.2; N = np.stack([-gx * k, gy * k, np.ones_like(h)], -1); N /= np.linalg.norm(N, axis=-1, keepdims=True)
    Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).save(f"{OUT}/t_{s}{n}.jpg", quality=94, subsampling=0)
    Image.fromarray(((N * .5 + .5) * 255 + .5).astype(np.uint8)).save(f"{OUT}/t_{s}{n}_n.png", optimize=True)

if __name__ == "__main__":
    ALL = [("wan", 9), ("tong", 9), ("tiao", 9), ("wind", 4), ("dragon", 3), ("flower", 8)]
    for s, c in ALL:
        for n in range(1, c + 1): render(s, n)
    sheet = Image.new("RGB", (9 * 200, 6 * 265), (60, 60, 62))
    for r, (s, c) in enumerate(ALL):
        for n in range(1, c + 1): sheet.paste(Image.open(f"{OUT}/t_{s}{n}.jpg").resize((190, 253), Image.LANCZOS), ((n - 1) * 200 + 5, r * 265 + 6))
    sheet.save(os.environ.get("SHEET", "/tmp/tiles_sheet.png"))
