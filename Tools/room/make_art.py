"""画房间里的平面图案：字画、山水、福字、挂钟、告示、日历。用法：python3 make_art.py <输出目录>"""
import sys, os, math
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
rng = np.random.default_rng(4)

def font(size, names=(("Songti.ttc", "Songti SC", "Black"),)):
    for file, fam, style in names:
        for d in ("/System/Library/Fonts/Supplemental/", "/System/Library/Fonts/"):
            for i in range(20):
                try: f = ImageFont.truetype(d + file, size, index=i)
                except Exception: break
                if f.getname() == (fam, style): return f
    raise SystemExit("缺字体")
def kai(s):
    try: return font(s, (("Kaiti.ttc", "Kaiti SC", "Black"), ("Kaiti.ttc", "Kaiti SC", "Bold"), ("STKaiti.ttf", "STKaiti", "Regular")))
    except SystemExit: return font(s)
def hei(s): return font(s, (("STHeiti Medium.ttc", "Heiti SC", "Medium"),))

def noise(w, h, cells, octaves=5):
    a = np.zeros((h, w), np.float32); amp = 1; tot = 0
    for o in range(octaves):
        c = cells * 2 ** o
        g = rng.random((max(2, int(c * h / w) + 2), c + 2)).astype(np.float32)
        a += amp * np.asarray(Image.fromarray(g).resize((w, h), Image.BICUBIC)); tot += amp; amp *= .5
    return a / tot

def paper(w, h, c=(238, 229, 205)):
    n = noise(w, h, 6)[..., None] * 18 - 9 + rng.normal(0, 2.2, (h, w, 1))
    return np.clip(np.array(c, np.float32)[None, None] + n, 0, 255)

def ink_text(img, text, xy, f, col=(22, 20, 19)):
    """毛笔字：边缘微毛、墨色有浓淡、偶有飞白。"""
    h, w = img.shape[:2]
    m = Image.new("L", (w, h), 0); ImageDraw.Draw(m).text(xy, text, font=f, fill=255, anchor="mm")
    m = np.asarray(m.filter(ImageFilter.GaussianBlur(2.2)), np.float32) / 255
    e = noise(w, h, 60, 3)
    a = np.clip((m - .5 + (e - .5) * .35) * 7 + .5, 0, 1) * (0.84 + .16 * noise(w, h, 10))
    streak = np.asarray(Image.fromarray(rng.random((h // 3, w // 60)).astype(np.float32)).resize((w, h), Image.BICUBIC))
    a *= np.where(streak > .93, .62, 1)
    return img * (1 - a[..., None]) + np.array(col, np.float32) * a[..., None]

def seal(img, text, x, y, s):
    im = Image.fromarray(img.astype(np.uint8)); d = ImageDraw.Draw(im)
    d.rounded_rectangle((x, y, x + s, y + s), s // 10, fill=(176, 34, 26))
    d.text((x + s / 2, y + s / 2), text, font=font(int(s * .68)), fill=(240, 226, 205), anchor="mm")
    return np.asarray(im, np.float32)

def brocade(w, h, c):
    y, x = np.mgrid[0:h, 0:w]
    p = np.sin((x + y) / 9.) * np.sin((x - y) / 9.)
    return np.clip(np.array(c, np.float32)[None, None] * (1 + .10 * p[..., None]) + rng.normal(0, 2, (h, w, 1)), 0, 255)

# 1 竖幅书法
W, H = 700, 2000
a = brocade(W, H, (112, 84, 58)); p = paper(W - 120, H - 420)
for i, c in enumerate("和气生财"):
    p = ink_text(p, c, (p.shape[1] // 2, 210 + i * 350), kai(340))
p = seal(p, "财", p.shape[1] - 130, p.shape[0] - 130, 74)
a[230:230 + p.shape[0], 60:60 + p.shape[1]] = p
Image.fromarray(a.astype(np.uint8)).save(f"{out}/scroll.png")

# 2 山水横幅
W, H = 2200, 900
p = paper(W, H, (231, 222, 198)); yy = np.arange(H)[:, None]
for k in range(6):
    base = 300 + k * 85
    line = np.zeros(W)
    for o in range(1, 8):
        line += np.sin(np.linspace(0, 2 * math.pi * o * 1.3, W) + rng.random() * 7) * (95 / o ** 1.15)
    line = base - np.abs(line) * (1.15 - k * .09) + (noise(W, 4, 160, 3)[0] - .5) * 46
    d = yy - line[None]
    body = np.clip(d / 3, 0, 1) * np.exp(-np.clip(d, 0, None) / (95 + k * 18)) * (.20 + k * .10)
    tex = .55 + .9 * noise(W, H, 46, 4)
    al = np.clip(body * tex, 0, .93)[..., None]
    p = p * (1 - al) + np.array((34, 44, 46), np.float32) * al
p = ink_text(p, "山水清音", (W - 330, 130), kai(92)); p = seal(p, "印", W - 130, 100, 56)
Image.fromarray(np.clip(p, 0, 255).astype(np.uint8)).save(f"{out}/landscape.png")

# 3 福字（斗方）
S = 900
p = brocade(S, S, (188, 26, 22)); p = ink_text(p, "福", (S // 2, S // 2), kai(640), (226, 178, 74))
im = Image.fromarray(p.astype(np.uint8)); d = ImageDraw.Draw(im)
for i, w in ((26, 8), (46, 3)): d.rectangle((i, i, S - i, S - i), outline=(222, 172, 70), width=w)
im.save(f"{out}/fu.png")

# 4 挂钟
S = 900; im = Image.new("RGB", (S, S), (245, 243, 236)); d = ImageDraw.Draw(im); c = S / 2
for m in range(60):
    t = math.radians(m * 6); r0 = 400 if m % 5 else 382
    d.line([(c + r0 * math.sin(t), c - r0 * math.cos(t)), (c + 418 * math.sin(t), c - 418 * math.cos(t))], fill=(25, 25, 25), width=4 if m % 5 else 11)
for n in range(1, 13):
    t = math.radians(n * 30); d.text((c + 322 * math.sin(t), c - 322 * math.cos(t)), str(n), font=hei(88), fill=(20, 20, 20), anchor="mm")
d.text((c, c - 160), "石英", font=hei(34), fill=(90, 90, 90), anchor="mm")
def hand(deg, l, w, col):
    t = math.radians(deg); d.line([(c - 40 * math.sin(t), c + 40 * math.cos(t)), (c + l * math.sin(t), c - l * math.cos(t))], fill=col, width=w)
hand(248, 215, 24, (20, 20, 20)); hand(98, 320, 15, (20, 20, 20)); hand(200, 345, 5, (190, 30, 25)); d.ellipse((c - 20, c - 20, c + 20, c + 20), fill=(30, 30, 30))
im.save(f"{out}/clock.png")

# 5 告示牌
im = Image.new("RGB", (1500, 560), (176, 28, 24)); d = ImageDraw.Draw(im)
d.rectangle((26, 26, 1474, 534), outline=(236, 198, 104), width=7)
d.text((750, 190), "文明娱乐  禁止赌博", font=hei(138), fill=(246, 214, 122), anchor="mm")
d.text((750, 400), "请勿大声喧哗 · 贵重物品自行保管", font=hei(70), fill=(246, 226, 170), anchor="mm")
im.save(f"{out}/notice.png")

# 6 挂历
W, H = 800, 1150; im = Image.fromarray(np.asarray(Image.open(f"{out}/landscape.png").crop((300, 60, 1300, 660)).resize((800, 480))))
full = Image.new("RGB", (W, H), (250, 249, 245)); full.paste(im, (0, 0)); d = ImageDraw.Draw(full)
d.text((400, 555), "12月", font=hei(84), fill=(186, 30, 26), anchor="mm")
for i, w in enumerate("日一二三四五六"): d.text((85 + i * 105, 650), w, font=hei(40), fill=(186, 30, 26) if i in (0, 6) else (60, 60, 60), anchor="mm")
for k in range(31):
    g = k + 2; d.text((85 + g % 7 * 105, 725 + g // 7 * 76), str(k + 1), font=hei(46), fill=(186, 30, 26) if g % 7 in (0, 6) else (35, 35, 35), anchor="mm")
full.save(f"{out}/calendar.png")

# 7 背景墙：水墨竹子 + 淡月（照参考照片）
W, H = 2200, 2000
g = np.linspace(0, 1, H)[:, None, None]
p = np.array((226, 222, 220), np.float32)[None, None] * (1 - .05 * g) + (noise(W, H, 5)[..., None] - .5) * 10
yy, xx = np.mgrid[0:H, 0:W]; d = np.hypot(xx - 1480, yy - 430)
m = np.clip((265 - d) / 5, 0, 1)[..., None] * (.75 + .25 * noise(W, H, 8)[..., None]); p = p * (1 - m * .8) + np.array((232, 214, 168), np.float32) * m * .8
ink = Image.new("L", (W, H), 0); D = ImageDraw.Draw(ink)
def leafp(x, y, a, L, w, v):
    pts = []; n = 12
    for i in range(n + 1): t = i / n; pts.append((t, math.sin(math.pi * min(1, t ** .75)) * w))
    poly = [(x + math.cos(a) * t * L - math.sin(a) * s, y + math.sin(a) * t * L + math.cos(a) * s) for t, s in pts] + [(x + math.cos(a) * t * L + math.sin(a) * s, y + math.sin(a) * t * L - math.cos(a) * s) for t, s in reversed(pts)]
    D.polygon(poly, fill=v)
def spray(x, y, v, s=1.0):
    for _ in range(int(rng.integers(5, 9))):
        a = math.pi / 2 + rng.normal(0, .72); leafp(x, y, a, rng.uniform(80, 165) * s, rng.uniform(7, 12) * s, int(v * rng.uniform(.75, 1)))
for k, (x0, top, lean, v, wd) in enumerate(((930, 260, 190, 225, 15), (1040, 120, 330, 240, 18), (850, 640, 60, 150, 11), (1150, 520, 300, 170, 11))):
    y, x = 1830.0, float(x0); seg = 0
    while y > top:
        L = 120 + 26 * math.sin(seg * .7); t = (1830 - y) / (1830 - top); nx = x0 + lean * t ** 1.7; ny = y - L
        w2 = wd * (1 - .6 * t)
        D.line([(x, y - 5), (nx, ny + 5)], fill=int(v * (.8 + .2 * rng.random())), width=max(2, int(w2)))
        D.ellipse((nx - w2 * .7, ny - 3, nx + w2 * .7, ny + 5), fill=v)
        if t > .22:
            for sd in (-1, 1):
                if rng.random() < .80:
                    bl = rng.uniform(90, 260) * (1 - .3 * t); a = -math.pi / 2 + sd * rng.uniform(.5, 1.15); bx, by = nx + math.cos(a) * bl, ny + math.sin(a) * bl * .7
                    D.line([(nx, ny), (bx, by)], fill=int(v * .85), width=3)
                    for q in (.45, .75, 1): spray(nx + (bx - nx) * q, ny + (by - ny) * q, v)
        x, y = nx, ny; seg += 1
for i in range(60): leafp(700 + rng.random() * 620, 1850, -math.pi / 2 + rng.normal(0, .5), rng.uniform(40, 120), 3.5, int(rng.uniform(80, 170)))
a = np.asarray(ink.filter(ImageFilter.GaussianBlur(1.1)), np.float32)[..., None] / 255
hill = np.clip((yy - (1800 + 40 * np.sin(xx / 210.) + 26 * np.sin(xx / 77.))) / 130., 0, 1)[..., None] * .22
p = p * (1 - hill) + np.array((120, 124, 126), np.float32) * hill
p = p * (1 - a * .92) + np.array((40, 43, 46), np.float32) * a * .92
Image.fromarray(np.clip(p, 0, 255).astype(np.uint8)).save(f"{out}/bamboo.png")

# 8 窗外：对面居民楼（过曝、略虚）
W, H = 1600, 900; im = Image.new("RGB", (W, H), (214, 202, 206)); d = ImageDraw.Draw(im)
for r in range(6):
    y = r * 160 - 30
    d.rectangle((0, y + 138, W, y + 160), fill=(198, 180, 186))
    for c in range(9):
        x = c * 185 + 18; q = int(rng.integers(-14, 14))
        d.rectangle((x, y + 22, x + 120, y + 124), fill=(124 + q, 136 + q, 150 + q)); d.rectangle((x + 57, y + 22, x + 63, y + 124), fill=(226, 224, 224)); d.rectangle((x, y + 60, x + 120, y + 65), fill=(226, 224, 224))
        if rng.random() < .5:
            for b in range(11): d.line((x - 8 + b * 13.6, y + 14, x - 8 + b * 13.6, y + 130), fill=(236, 236, 238), width=2)
            for b in range(3): d.line((x - 8, y + 24 + b * 46, x + 128, y + 24 + b * 46), fill=(236, 236, 238), width=2)
        elif rng.random() < .5: d.rectangle((x + 126, y + 74, x + 168, y + 112), fill=(236, 236, 234)); d.ellipse((x + 132, y + 79, x + 160, y + 107), fill=(180, 180, 182))
a = np.asarray(im.filter(ImageFilter.GaussianBlur(4)), np.float32) * 1.10 + 12
Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).save(f"{out}/outside.png")

# 9 墙上的 WiFi / 文明娱乐小牌
im = Image.new("RGB", (1200, 480), (250, 250, 248)); d = ImageDraw.Draw(im)
for i in range(21):
    for j in range(21):
        if rng.random() < .5 or (i < 7 and j < 7) or (i > 13 and j < 7) or (i < 7 and j > 13): d.rectangle((70 + i * 11, 150 + j * 11, 80 + i * 11, 160 + j * 11), fill=(20, 20, 20))
for bx, by in ((0, 0), (14, 0), (0, 14)):
    d.rectangle((70 + bx * 11, 150 + by * 11, 70 + (bx + 7) * 11 - 1, 150 + (by + 7) * 11 - 1), fill=(20, 20, 20)); d.rectangle((81 + bx * 11, 161 + by * 11, 69 + (bx + 6) * 11, 149 + (by + 6) * 11), fill=(250, 250, 248)); d.rectangle((92 + bx * 11, 172 + by * 11, 58 + (bx + 6) * 11, 138 + (by + 6) * 11), fill=(20, 20, 20))
d.text((185, 90), "扫码续时", font=hei(54), fill=(30, 30, 30), anchor="mm"); d.text((590, 240), "WiFi", font=hei(130), fill=(25, 25, 25), anchor="mm"); d.text((590, 360), "密码 88888888", font=hei(40), fill=(60, 60, 60), anchor="mm")
d.ellipse((900, 90, 1080, 270), outline=(200, 30, 30), width=16); d.line((928, 118, 1052, 242), fill=(200, 30, 30), width=16); d.text((990, 180), "赌", font=hei(96), fill=(30, 30, 30), anchor="mm")
d.text((990, 350), "文明娱乐 禁止赌博", font=hei(40), fill=(30, 30, 30), anchor="mm"); im.save(f"{out}/wifi.png")
