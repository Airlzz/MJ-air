"""开场的四张字牌（跟打牌用的牌同一套刻法）、结算标题字，和主页墙上的大字。
python3 Tools/make_menu.py  → MahjongApp/Tiles/t_title_*、MahjongApp/UI/w_*.png、cover_title.png（透明底白字，程序里再上色）"""
import glob, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_tiles as mt
from PIL import Image, ImageDraw, ImageFont, ImageOps
mt.FONT = next(iter(glob.glob("/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/WeibeiSC-Bold.otf")))
UI = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "MahjongApp", "UI"); os.makedirs(UI, exist_ok=True)
RED, INK, GRN = mt.RED, mt.INK, mt.GRN
for k, ch, c in (("kong", "空", RED), ("ke", "壳", INK), ("chu", "出", INK), ("pin", "品", GRN)):
    f = mt.Face(); f.glyph(ch, 192, 256, 276, 330, c); mt.render("title_" + k, "", f)
WORDS = {"motto": "绝对精品", "settle": "本局结算", "draw": "流局"}
F = ImageFont.truetype(mt.FONT, 180)
for k, w in WORDS.items():
    b = F.getbbox(w); m = Image.new("L", (b[2] - b[0] + 16, 210), 0); ImageDraw.Draw(m).text((8 - b[0], 105), w, font=F, fill=255, anchor="lm", stroke_width=1)
    im = Image.new("LA", m.size, 255); im.putalpha(m); im.save(f"{UI}/w_{k}.png", optimize=True)
# 主页墙上的“空壳麻将”：特黑体，两行，字挨得很紧
import subprocess
H = next(l.split(":")[0] for l in subprocess.check_output(["fc-list"], text=True).splitlines() if "Lantinghei" in l)
HF = next(f for f in (ImageFont.truetype(H, 700, index=i) for i in range(6)) if f.getname() == ("Lantinghei SC", "Heavy"))
S, G = 700, 14
im = Image.new("L", (S * 2 + G, S * 2 + G), 0); d = ImageDraw.Draw(im)
for i, ch in enumerate("空壳麻将"):
    g = Image.new("L", (1000, 1000), 0); ImageDraw.Draw(g).text((150, 100), ch, font=HF, fill=255, stroke_width=9, stroke_fill=255)
    g = g.crop(g.getbbox()).resize((S, S), Image.LANCZOS)          # 每个字撑满一格
    im.paste(g, ((i % 2) * (S + G), (i // 2) * (S + G)))
im = ImageOps.expand(im, 12)          # 留一圈空，不然贴图边缘会渗出细线
out = Image.new("RGBA", im.size, (255, 255, 255, 0)); out.putalpha(im); out.save(f"{UI}/cover_title.png", optimize=True)
