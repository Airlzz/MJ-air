"""生成 App 图标和主页 logo。用法：python3 Tools/make_icon.py"""
import json, os
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageChops

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "MahjongApp", "Assets.xcassets")
S = 2048  # 2 倍超采样

def vgrad(size, top, bottom):
    g = Image.new("RGB", (1, size[1]))
    for y in range(size[1]):
        t = y / (size[1] - 1)
        g.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return g.resize(size)

def rr(box, r):
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).rounded_rectangle(box, r, fill=255)
    return m

def paste(dst, top, bottom, mask):
    dst.paste(vgrad((S, S), top, bottom).convert("RGBA"), (0, 0), mask)

def song(size):
    for i in range(12):
        f = ImageFont.truetype("/System/Library/Fonts/Supplemental/Songti.ttc", size, index=i)
        if f.getname() == ("Songti SC", "Black"):
            return f
    raise SystemExit("找不到 Songti SC Black")

def tile():
    """透明底的一张牌：绿背、象牙白牌身、刻着红色「空」。"""
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    x0, x1, y0, y1, r, depth = 474, 1574, 260, 1660, 150, 170
    back = ImageChops.lighter(rr((x0, y0 + depth, x1, y1 + depth), r), rr((x0, y0 + 60, x1, y1 + 60), r))
    paste(im, (20, 120, 78), (6, 74, 46), back)                       # 绿色牌背
    side = ImageChops.lighter(rr((x0, y0 + 95, x1, y1 + 95), r), rr((x0, y0, x1, y1), r))
    paste(im, (214, 203, 176), (176, 160, 128), side)                 # 牌身侧面
    face = rr((x0, y0, x1, y1), r)
    paste(im, (255, 253, 246), (240, 232, 212), face)                 # 牌面
    hi = ImageChops.subtract(face, ImageChops.offset(face, 0, 12)).filter(ImageFilter.GaussianBlur(5))
    im.paste((255, 255, 255, 255), (0, 0), ImageChops.multiply(hi, face))
    # 刻字：上沿内阴影 + 下沿高光，做出凹进去的感觉
    f = song(900)
    g = Image.new("L", (S, S), 0)
    ImageDraw.Draw(g).text(((x0 + x1) // 2, (y0 + y1) // 2), "空", font=f, fill=255, anchor="mm", stroke_width=10)
    bb = g.getbbox()
    g = ImageChops.offset(g, (x0 + x1) // 2 - (bb[0] + bb[2]) // 2, (y0 + y1) // 2 - (bb[1] + bb[3]) // 2)
    im.paste((255, 255, 255, 255), (0, 0), ImageChops.subtract(ImageChops.offset(g, 0, 10), g))
    paste(im, (206, 32, 28), (168, 16, 18), g)
    inner = ImageChops.subtract(g, ImageChops.offset(g, 8, 16)).filter(ImageFilter.GaussianBlur(5))
    im.paste((84, 0, 4, 255), (0, 0), ImageChops.multiply(inner, g).point(lambda v: int(v * .75)))
    return im

def icon(t):
    bg = vgrad((S, S), (20, 112, 78), (5, 50, 36)).convert("RGBA")
    noise = Image.effect_noise((S, S), 26).convert("L")               # 绒布颗粒
    bg = Image.blend(bg, ImageChops.overlay(bg.convert("RGB"), Image.merge("RGB", [noise] * 3)).convert("RGBA"), .5)
    glow = Image.new("L", (S, S), 0)
    ImageDraw.Draw(glow).ellipse((150, -350, 1900, 1400), fill=95)
    bg.paste((255, 214, 130, 255), (0, 0), glow.filter(ImageFilter.GaussianBlur(260)))
    a = t.getchannel("A")
    for dy, blur, k in ((110, 90, .6), (36, 22, .5)):
        sh = ImageChops.offset(a, 0, dy).filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * k))
        bg.paste((0, 14, 9, 255), (0, 0), sh)
    bg.alpha_composite(t)
    return bg.convert("RGB").resize((1024, 1024), Image.LANCZOS)

def save(folder, image, name, entry):
    d = os.path.join(ROOT, folder)
    os.makedirs(d, exist_ok=True)
    image.save(os.path.join(d, name))
    json.dump({"images": [dict(entry, filename=name)], "info": {"author": "xcode", "version": 1}},
              open(os.path.join(d, "Contents.json"), "w"), indent=2)

t = tile()
save("AppIcon.appiconset", icon(t), "icon.png", {"idiom": "universal", "platform": "ios", "size": "1024x1024"})
logo = t.crop(t.getbbox())
save("Logo.imageset", logo.resize((logo.width * 480 // logo.height, 480), Image.LANCZOS), "logo.png", {"idiom": "universal", "scale": "3x"})
json.dump({"info": {"author": "xcode", "version": 1}}, open(os.path.join(ROOT, "Contents.json"), "w"), indent=2)
