"""仓库首页横幅。先用 MJ_PANEL=home + MJ_NOUI=1 截一张主页，再：python3 Tools/make_banner.py <截图.png> docs/img/banner.jpg"""
import sys, glob, os
from PIL import Image, ImageDraw, ImageFont
src, out = sys.argv[1:3]
W, H, k = 1920, 960, 2
def font(px, heavy=True):
    for pat in ("/System/Library/AssetsV2/*/*/AssetData/Lantinghei.ttc", "/System/Library/Fonts/PingFang.ttc", "/System/Library/AssetsV2/*/*/AssetData/PingFang.ttc", "/System/Library/Fonts/Hiragino Sans GB.ttc", "/System/Library/Fonts/STHeiti Medium.ttc"):
        for f in glob.glob(pat):
            best = None
            for i in range(20):
                try: t = ImageFont.truetype(f, px * k, index=i)
                except OSError: break
                n = " ".join(t.getname())
                if "SC" not in n and "GB" not in n and "Heiti" not in n: continue
                score = [("Heavy", 4), ("Semibold", 3), ("W6", 3), ("Demibold", 2), ("Medium", 2)] if heavy else [("Regular", 3), ("Medium", 4), ("W3", 3), ("Extralight", -3)]
                s = sum(v for w, v in score if w in n)
                if best is None or s > best[0]: best = (s, t)
            if best: return best[1]
GREEN = (19, 107, 76)
im = Image.new("RGB", (W * k, H * k), GREEN); a = Image.open(src).convert("RGB")
h = H * k; w = round(a.width * h / a.height); a = a.resize((w, h), Image.LANCZOS)
x0 = 1080; shift = round(w * .12)          # 左边是游戏画面，往右融进图标的绿色
fade = Image.new("L", (W, 1), 0)
for x in range(W): t = max(0, min(1, (x - 820) / 420)); fade.putpixel((x, 0), round(255 * (1 - t * t * (3 - 2 * t))))
im.paste(a.crop((shift, 0, shift + W * k, h)), (0, 0), fade.resize((W * k, H * k)))
d = ImageDraw.Draw(im)
UI = "MahjongApp/UI/"
for i in (0, 2, 1):
    dx, dy, r, s = ((0, 30, 9, 218), (172, 0, 0, 262), (386, 30, -9, 218))[i]
    f = Image.open(f"{UI}foe_{i}.png").convert("RGBA").resize((s * k, s * k * 4 // 3), Image.LANCZOS).rotate(r, Image.BICUBIC, expand=True)
    im.paste(f, ((x0 + 90 + dx) * k, (70 + dy) * k), f)
n = Image.open(UI + "w_name.png").convert("RGBA"); n = n.resize((640 * k, 640 * k * n.height // n.width), Image.LANCZOS); im.paste(n, ((x0 + 84) * k, 462 * k), n)
x = x0 + 90
d.text((x * k, 668 * k), "坐下之前是朋友", font=font(42), fill="white", anchor="lm")
d.text((x * k, 728 * k), "喝茶、入座、洗牌、出牌，全是实时 3D 的麻将", font=font(27, False), fill=(214, 238, 226), anchor="lm")
px = x
for t in ("16 种玩法", "单机 + 联机", "开源"):
    f = font(27); tw = d.textlength(t, font=f) / k + 48
    d.rounded_rectangle([px * k, 776 * k, (px + tw) * k, 832 * k], 28 * k, fill="white"); d.text(((px + tw / 2) * k, 804 * k), t, font=f, fill=(20, 22, 26), anchor="mm"); px += tw + 14
d.text((x * k, 884 * k), "没有广告 · 不涉及赌博", font=font(24, False), fill=(190, 224, 208), anchor="lm")
im.resize((W, H), Image.LANCZOS).save(out, quality=90, optimize=True); print(out, os.path.getsize(out) // 1024, "KB")
