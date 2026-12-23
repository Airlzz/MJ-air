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
im = Image.new("RGB", (W * k, H * k)); a = Image.open(src).convert("RGB")
h = H * k; w = round(a.width * h / a.height); a = a.resize((w, h), Image.LANCZOS); im.paste(a, (-round(w * .015), 0))
d = ImageDraw.Draw(im); x0 = 1180
d.rounded_rectangle([x0 * k, -200, W * k + 400, H * k + 200], 70 * k, fill=(227, 46, 38))
icon = Image.open("MahjongApp/Assets.xcassets/AppIcon.appiconset/" + sorted(f for f in os.listdir("MahjongApp/Assets.xcassets/AppIcon.appiconset") if f.endswith(".png"))[0]).convert("RGB").resize((104 * k, 104 * k), Image.LANCZOS)
m = Image.new("L", icon.size, 0); ImageDraw.Draw(m).rounded_rectangle([0, 0, *icon.size], 24 * k, fill=255)
x = x0 + 84; im.paste(icon, (x * k, 112 * k), m)
d.text(((x + 128) * k, 164 * k), "空壳麻将", font=font(44), fill="white", anchor="lm")
for i, t in enumerate(("坐下来，", "真的打一桌麻将")): d.text((x * k, (330 + i * 104) * k), t, font=font(78), fill="white", anchor="lm")
d.text((x * k, 552 * k), "四个人喝茶、走过来、拉椅子、洗牌、", font=font(29, False), fill=(255, 226, 220), anchor="lm")
d.text((x * k, 598 * k), "摸牌、出牌，全是实时 3D。", font=font(29, False), fill=(255, 226, 220), anchor="lm")
px = x
for t in ("16 种玩法", "单机 + 联机", "开源"):
    f = font(27); tw = d.textlength(t, font=f) / k + 48
    d.rounded_rectangle([px * k, 662 * k, (px + tw) * k, 718 * k], 28 * k, fill="white"); d.text(((px + tw / 2) * k, 690 * k), t, font=f, fill=(20, 22, 26), anchor="mm"); px += tw + 14
d.text((x * k, 812 * k), "没有广告 · 不涉及赌博", font=font(25, False), fill=(255, 210, 203), anchor="lm")
im.resize((W, H), Image.LANCZOS).save(out, quality=90, optimize=True); print(out, os.path.getsize(out) // 1024, "KB")
