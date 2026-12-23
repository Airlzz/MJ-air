"""结算标题字、开场的“三个敌人”，和主页墙上的大字。
python3 Tools/make_menu.py  → MahjongApp/UI/w_*.png、cover_title.png（透明底白字，程序里再上色）"""
import glob, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_tiles as mt
from PIL import Image, ImageDraw, ImageFont, ImageOps
mt.FONT = next(iter(glob.glob("/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/WeibeiSC-Bold.otf")))
UI = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "MahjongApp", "UI"); os.makedirs(UI, exist_ok=True)
WORDS = {"settle": "本局结算", "draw": "流局"}
F = ImageFont.truetype(mt.FONT, 180)
for k, w in WORDS.items():
    b = F.getbbox(w); m = Image.new("L", (b[2] - b[0] + 16, 210), 0); ImageDraw.Draw(m).text((8 - b[0], 105), w, font=F, fill=255, anchor="lm", stroke_width=1)
    im = Image.new("LA", m.size, 255); im.putalpha(m); im.save(f"{UI}/w_{k}.png", optimize=True)
# 主页墙上的“三个敌人”：特黑体，两行
import subprocess
H = next(l.split(":")[0] for l in subprocess.check_output(["fc-list"], text=True).splitlines() if "Lantinghei" in l)
HF = next(f for f in (ImageFont.truetype(H, 700, index=i) for i in range(6)) if f.getname() == ("Lantinghei SC", "Heavy"))
S, G, R = 700, 40, 110          # 字高、左右间隔、上下间隔（个、人叠着，太近会连成一笔）
im = Image.new("L", (S * 2 + G, S * 2 + R), 0); d = ImageDraw.Draw(im)
for i, ch in enumerate("三个敌人"):
    g = Image.new("L", (1000, 1000), 0); ImageDraw.Draw(g).text((150, 100), ch, font=HF, fill=255, stroke_width=9, stroke_fill=255)
    g = g.crop(g.getbbox()).resize((S, S), Image.LANCZOS)          # 每个字撑满一格
    im.paste(g, ((i % 2) * (S + G), (i // 2) * (S + R)))
im = ImageOps.expand(im, 12)          # 留一圈空，不然贴图边缘会渗出细线
out = Image.new("RGBA", im.size, (255, 255, 255, 0)); out.putalpha(im); out.save(f"{UI}/cover_title.png", optimize=True)
# 开场的一行大字
im = Image.new("L", (3100, 1000), 0); d = ImageDraw.Draw(im)
for i, ch in enumerate("三个敌人"): d.text((100 + i * 700, 100), ch, font=HF, fill=255, stroke_width=6, stroke_fill=255)
im = ImageOps.expand(im.crop(im.getbbox()), 8); im = im.resize((im.width // 2, im.height // 2), Image.LANCZOS)
out = Image.new("LA", im.size, 255); out.putalpha(im); out.save(f"{UI}/w_name.png", optimize=True)
