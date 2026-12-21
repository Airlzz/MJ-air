"""主页的菜单牌（跟打牌用的牌同一套刻法）和界面标题字。
python3 Tools/make_menu.py  → MahjongApp/Tiles/t_menu_*.jpg/_n.png、MahjongApp/UI/w_*.png（透明底白字，程序里再上色）"""
import glob, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_tiles as mt
from PIL import Image, ImageDraw, ImageFont
mt.FONT = next(iter(glob.glob("/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/WeibeiSC-Bold.otf")))
UI = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "MahjongApp", "UI"); os.makedirs(UI, exist_ok=True)
RED, INK, GRN = mt.RED, mt.INK, mt.GRN
def bar(f, col, y, w=64, h=7): d = f.new(col); d.rounded_rectangle([(192 - w / 2) * mt.K, (y - h / 2) * mt.K, (192 + w / 2) * mt.K, (y + h / 2) * mt.K], 3 * mt.K, fill=255)
def pair(a, b, c1, c2): f = mt.Face(); f.glyph(a, 192, 148, 226, 188, c1); f.glyph(b, 192, 364, 226, 188, c2); return f
MENU = {"sit": ("入", "座", RED, RED), "play": ("玩", "法", GRN, GRN), "friends": ("牌", "友", INK, GRN), "online": ("联", "机", INK, RED),
        "record": ("战", "绩", INK, RED), "rules": ("规", "则", GRN, INK), "settings": ("设", "置", INK, INK)}
for k, v in MENU.items(): mt.render("menu_" + k, "", pair(*v))
for k, ch, c in (("kong", "空", RED), ("ke", "壳", INK), ("ma", "麻", GRN), ("jiang", "将", RED), ("chu", "出", INK), ("pin", "品", GRN)):
    f = mt.Face(); f.glyph(ch, 192, 256, 276, 330, c); mt.render("title_" + k, "", f)
WORDS = {"app": "空壳麻将", "maker": "空壳出品", "motto": "绝对精品", "lobby": "玩法大厅", "friends": "牌友", "online": "好友同桌", "record": "战绩", "rules": "规则", "settings": "设置", "options": "开桌",
         "settle": "本局结算", "draw": "流局",
         "sichuanBloodBattle": "四川血战", "hongzhong112": "红中麻将", "guangdongTuidao136": "推倒胡", "guangdong100": "一百张", "cantoneseJiPing": "鸡平胡", "hongKongOldStyle": "港式麻将", "guobiao": "国标麻将", "taiwan16": "台湾十六张"}
F = ImageFont.truetype(mt.FONT, 180)
for k, w in WORDS.items():
    b = F.getbbox(w); m = Image.new("L", (b[2] - b[0] + 16, 210), 0); ImageDraw.Draw(m).text((8 - b[0], 105), w, font=F, fill=255, anchor="lm", stroke_width=1)
    im = Image.new("LA", m.size, 255); im.putalpha(m); im.save(f"{UI}/w_{k}.png", optimize=True)
