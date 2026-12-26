"""仓库首页横幅：开场短片的最后一帧加一行字。python3 Tools/make_banner.py docs/img/banner.jpg"""
import sys, glob, os, subprocess, tempfile
from PIL import Image, ImageDraw, ImageFont
out = sys.argv[1]; W, H = 1920, 960
t = tempfile.mktemp(suffix=".png")
subprocess.check_call(["ffmpeg", "-y", "-v", "error", "-sseof", "-0.05", "-i", "MahjongApp/UI/opening.mp4", "-update", "1", "-frames:v", "1", t])
a = Image.open(t).convert("RGB"); w = round(a.width * H / a.height); a = a.resize((w, H), Image.LANCZOS); im = a.crop(((w - W) // 2, 0, (w - W) // 2 + W, H))
def font(px, name):
    for f in glob.glob("/System/Library/AssetsV2/*/*/AssetData/Lantinghei.ttc"):
        for i in range(6):
            x = ImageFont.truetype(f, px, index=i)
            if x.getname() == ("Lantinghei SC", name): return x
    sys.exit("需要兰亭黑字体：在“字体册”里下载")
d = ImageDraw.Draw(im)
def line(y, s, f, c): d.text((W / 2 + 2, y + 3), s, font=f, fill=(4, 30, 20), anchor="mm"); d.text((W / 2, y), s, font=f, fill=c, anchor="mm")
line(842, "人齐了，上桌！", font(50, "Heavy"), (255, 218, 132))
line(906, "实时 3D 麻将 · 17 种玩法 · 单机 + 联机 · 开源 · 没有广告，不涉及赌博", font(27, "Demibold"), (226, 242, 232))
im.save(out, quality=90, optimize=True); print(out, os.path.getsize(out) // 1024, "KB")
