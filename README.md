# 空壳麻将（v0.7）

iPhone 原生 3D 麻将：真实棋牌室场景 + 地方规则引擎 + 会防守的 AI。单机打 3 个 AI，也能连同一个 Wi-Fi 里的服务器，用房号跟真人同桌。

## 运行

需要 Xcode 27 和 XcodeGen（`brew install xcodegen`）。

```bash
cd ~/Desktop/空壳麻将
xcodegen generate
open KongKeMahjong.xcodeproj
```

在 Xcode 里选 iPhone 模拟器或真机，Run 即可。建议用 **Release** 配置试玩（Scheme → Edit Scheme → Run → Build Configuration），Debug 下程序贴图和 AI 计算会慢很多。真机需要在 Signing 里选你自己的开发者账号。

规则引擎单独测试（在 Mac 上直接跑，不需要模拟器）：

```bash
cd MahjongCore && swift test -c release
```

测试里有一项让 4 个 AI 每种玩法各打 40 局，检查不卡死、牌不重复、输赢总和为 0。

## 已完成

**玩法**（`MahjongCore/Sources/MahjongCore/Rules.swift`）
| 玩法 | 牌数 | 要点 |
|---|---|---|
| 四川血战到底 | 108 | 换三张、定缺、只碰杠、一家胡后继续、刮风下雨、查花猪/查大叫/退税、4 番封顶 |
| 红中麻将 | 112 | 红中癞子、只能自摸、可抢杠、四红中直接胡、抓 4 码（1/5/9/中） |
| 广东推倒胡 | 136 | 不吃、鸡胡可胡、抢杠全包、买 4 马 |
| 广东一百张 | 100 | 去掉万子，推倒胡规则 |
| 广东鸡平胡 | 144 | 带花补花、可吃碰杠、港式番数（正花、一台花、三元、门风圈风、对对糊、混/清一色…） |
| 港式麻将 | 144 | 三番起胡、十番爆棚 |
| 国标麻将 | 144 | 81 番全表与不计原则、全不靠/七星不靠/组合龙、8 番起和（花牌不计）、点和者付 8+番 |
| 台湾十六张 | 144 | 16 张手牌（5 组+1 对）、计台：庄家、门清自摸、暗刻、正花、花杠、独听等 |

通用：过水不胡、一炮多响/截胡可配、杠上开花、杠上炮、海底捞月、天胡地胡、庄家轮换（各地规则不同）。

**3D 场景**（`MahjongApp/Scene`）：RealityKit 实时渲染。自动麻将机（台呢、木框、中控骰仓、方位灯、杯架茶杯）、四把椅子、墨绿吊灯聚光+阴影、墙纸护墙板、“和气生财”字画、灯笼、茶水柜、角落另一桌。牌是象牙白牌身+翡翠绿牌背+清漆质感，牌面全部程序绘制并生成雕刻凹痕法线贴图。

**流程动画**：收牌入机 → 牌墙从桌面升起 → 骰子在骰仓里翻滚 → 按点数开门抓牌 → 出牌抛物线落河（略带随机歪斜）→ 吃碰杠归位、杠牌叠放 → 胡牌推倒亮牌 → 翻马/抓码。

**视角**：本家 / 俯视 / 侧位 / 自由（拖动旋转、双指缩放）。掷骰时镜头自动推到骰仓前，掷完收回。

**人物**（`Scene/Character.swift`）：四位牌友有骨骼层级（骨盆、脊柱、胸、肩、上臂、前臂、手、头），手的位置用两段骨 IK 实时求解：起牌时轮流伸手去牌墙抓两墩、摸牌出牌真的把牌拿在手里、够不着会探身、碰牌伸手到别人河里拿、胡牌双手推倒，头会看向正在操作的地方，还有呼吸起伏。本家视角只显示自己的手臂。

**牌河**：随手一丢，位置和角度每张都不一样，偶尔歪得厉害，落地后顺势滑一点，不会压到别的牌，之后不再整理。

**主页面**：实时 3D 棋牌室背景、四人坐好、镜头绕桌；开始游戏 → 选玩法 → 进桌；玩法说明、声音设置。

**声音**：牌碰撞、摸牌、骰子、自动机洗牌、隔壁桌环境声，全部物理合成；报牌和“碰/杠/胡”用系统语音，广东/港式玩法自动切粤语。

**AI**：按向听数+进张数选牌；判断对手听牌威胁并防守（四川里对方缺的那门绝对安全）；会做清一色；三种性格（稳健、进攻、大牌）；难决定的牌会想得更久。

## 代码结构

```
MahjongCore/        纯 Swift 规则引擎（无 UI，确定性，服务器可直接复用）
  Tile.swift          牌、花色、报牌名（普通话/粤语）
  Rules.swift         每种玩法的规则配置
  HandAnalysis.swift  胡牌判定（含癞子）、拆牌、向听数、听牌
  Scoring.swift       各地番型与计分
  Wall.swift          牌墙、可复现的洗牌随机数
  Game.swift          对局状态机：发牌→换三张→定缺→摸打→吃碰杠胡→结算
  AI.swift            AI 牌手
MahjongApp/
  Scene/              3D 棋牌室、牌、动画、相机
  Audio/              音效合成与语音
  Game/               GameController：引擎事件 → 动画/声音 → 问玩家或 AI
  Views/              大厅、牌桌界面、结算
```

## 替换成更真实的素材

- **实录音效**：把录音放进 App 的 `Sounds/` 文件夹，命名 `clack_1.wav … clack_8.wav`、`tileSlide_1.wav`、`dice_1.wav`、`machine_1.wav`、`pushTiles_1.wav`、`pushDown_1.wav`，会自动优先使用。
- **写实人物**：四位牌友用的是 [Microsoft Rocketbox](https://github.com/microsoft/Microsoft-Rocketbox)（MIT 协议，版权声明在 App 设置页和 `MahjongApp/Characters/ROCKETBOX_LICENSE.md`）：本家 Male_Adult_02、王叔 Male_Adult_14、李姐 Female_Adult_05、阿强 Male_Adult_10。`Scene/RealCharacter.swift` 每帧改写骨骼做坐姿、前倾、手臂 IK、转头；模型加载失败会自动退回程序人偶。
  换人：从 Rocketbox 下载对应文件夹的 `Export/*.fbx` 和 `Textures/`，然后
  `/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python Tools/convert_rocketbox.py -- <fbx> <Textures目录> <输出.usdz> <临时目录> 1024`
  把输出改名成 `seat0_me / seat1_wang / seat2_li / seat3_qiang.usdz` 放进 `MahjongApp/Characters/`。

## 路线图

1. 规则补全：日本立直、上海、武汉、长沙、杭州、东北、福州、贵阳……
2. 每种玩法的细则开关（封顶、点炮/自摸、马数、鬼牌等）做成设置页。
3. 服务器：引擎搬到服务端做权威判定，客户端只收事件；房间、断线重连、托管。
4. 四人真人对战、语音、表情。

## 图标

App 图标和主页 logo 由 `python3 Tools/make_icon.py` 生成（需要 Pillow），输出到 `MahjongApp/Assets.xcassets`。

## 棋牌室（Blender 建模 + 光影烘焙）

房间由 `Tools/room/room.py` 用代码建模，光线追踪后把光影烘进贴图；牌、手、牌桌、杯子实时打光。重新生成（M2 上约 20 分钟）：

```
BL=/Applications/Blender.app/Contents/MacOS/Blender; T=/tmp/room
python3 Tools/room/make_art.py $T/art                                         # 字画、挂钟等图案
$BL -b --python Tools/room/room.py -- preview $T/art $T/p.png home            # 先看预览（home/front/left/right/back）
$BL -b --python Tools/room/room.py -- table $T/art $T/table                   # 牌桌和杯子 → table.usdc、wood.png
SPP=256 $BL -b --python Tools/room/room.py -- bake $T/art $T/bake             # 烘焙；ONLY=props,furn 只重烤部分
python3 Tools/room/post.py $T/bake MahjongApp/Room                            # 去噪、调色、导出（需要 ffmpeg）
python3 Tools/room/make_felt.py MahjongApp/Room                               # 台呢
```

人物重新转换：`Tools/convert_all.sh`（含肤色校正、粗糙度、虹膜、头发透明贴图）。
模拟器调试：环境变量 `MJ_CAM="眼x,眼y,眼z,看x,看y,看z,视角"` 固定主页镜头，`MJ_FACE=smile|sad|blink|talk` 固定表情。

## 人物（v0.3 起）

四位牌友由 `Tools/make_people.py` 用 MakeHuman / MPFB 随机生成（亚洲人种参数 + 随机五官），不对应任何真实人物。
- 换人：改 `PEOPLE` 里的 `seed`、`age`、`weight`、`hair`、`suit`、`tint`，跑 `Tools/convert_all.sh`；加 `preview` 参数可先出照片。
- 需要 Blender 里装 MPFB 扩展；素材在 `ThirdParty/MakeHuman/raw`（Debian 归档的 makehuman-data 1.1.1，SHA256 已校验）。
- 授权：MakeHuman 官网声明核心素材为 CC0。这个旧包内附的文本还是当年的 AGPL 字样，正式上架前可改用官网新版 `makehuman_system_assets_cc0.zip`（同一套素材）。

上文关于 Rocketbox 人物的说明是旧版本，已不再使用。

## 牌面

`Tools/make_tiles.py` 生成（魏碑刻字，需要系统装有“魏碑-繁”字体），输出到 `MahjongApp/Tiles`。
别家暗牌、牌墙在程序里没有牌面（`TableScene.refreshFaces`），换任何视角都看不到。

## 王叔换成下载的模型

`seat1_suit.usdz` 来自 Sketchfab “Indian Man in suit”（Nodeaxis Interactive，CC BY 4.0，**必须署名**，已写在设置页）。
转换：`blender -b --python Tools/import_avatar.py -- <fbx> <textures> <输出.usdz>`，适用于 Mixamo 骨骼 + ARKit 表情的模型。
换回原来的王叔：把 `ThirdParty/backup/seat1_wang*` 拷回 `MahjongApp/Characters`，`TableScene.characterResources` 里改回 `seat1_wang`。

## 阿强换成大胡子

`seat3_beard.usdz`：头来自 Sketchfab “Man base mesh”（BlakkMato，CC BY 4.0，必须署名），身体是 MakeHuman 生成的。原模型没有骨骼和衣服，所以用 `Tools/fuse_head.py` 只取头接上去。
**公开仓库里没有 `seat3_beard*`**（授权来源不确定，已在 `.gitignore` 排除）；缺这个文件时程序自动用自己生成的 `seat3_qiang`。
上架前注意：模型自带的 .mtl 里写着 `_CM_PRO_Man_John_MAX2014` 路径，可能源自别人的商业模型，上传者不一定有权授权。

## 本家、李姐换成两位女牌友（男女相错坐）

`seat0_pink.usdz`（本家，粉发）头来自 Sketchfab “Lolipop women”，`seat2_yuki.usdz`（李姐，彩发）头来自 “Japan Women in swimwear”，作者都是 YØD，CC BY 4.0，**必须署名**（已写在设置页）。
原模型是 AI 生成的整块网格：没有骨骼、穿泳装，所以只取头，接到 MakeHuman 的 T 恤牛仔裤身体上；粉发那位的棒棒糖和手已去掉，右下半脸用左半脸镜像补齐。
重做：先 `blender -b --python Tools/align_girl.py -- <glb> <输出前缀>` 转正（五官像素坐标写在脚本里，只适用于这两个模型；粉发那位靠路径里含 lolipop 识别），再 `blender -b --python Tools/fuse_girl.py -- <data> <输出目录> <seat0_pink|seat2_yuki> <npz> <glb>`。合眼角度在 `RealCharacter.load` 里按人物设。
换回：把 `ThirdParty/backup/seat0_me*`、`seat2_li*` 拷回 `MahjongApp/Characters`，并改 `TableScene.characterResources`。

## 主页、个人主页和面板（v0.5）

- 开场 `Views/SplashView.swift`：空壳出品、绝对精品、禁赌提示；后台同时搭场景。
- 主页是一间 3D 摄影棚（`Scene/Lobby.swift`）：纯色背景 + 墙上大字 + 一位牌友，中红、發绿、白板三种封面，左右滑换人，背景跟着变色。界面在 `Views/HomeView.swift`。主页和牌局共用一个 `TableScene`，入座时收起摄影棚、换回棋牌室，中间用同色幕布盖住。
- 个人主页 `Views/ProfileView.swift`：筒子蓝封面，自己坐在桌前，昵称实时做成墙上的大字；右边是胡牌率、最近 20 局、常打的玩法、对局记录。
- 样式在 `Views/Theme.swift`：桌上的东西（开场、出牌按钮、结算）用牌和台呢，桌外的页面用 `Flat` / `Sheet` / `Choice`。
- 面板 `Views/Panels.swift`、`Views/SettingsView.swift`；设置项在 `Game/Preferences.swift`。
- 墙上大字和开场字牌：`python3 Tools/make_menu.py`（需要系统字体“魏碑-简”“兰亭黑-简 特黑”）。头像 `UI/face_me.jpg` 是模拟器里用 `MJ_NOSIGN` + `MJ_CAM` 拍的。
- 调试：`MJ_PANEL=home|play|online|friend|profile|rules|settings` 跳过开场直接打开，`MJ_COVER=1|2|3` 指定封面，`MJ_TAB=声音` 指定设置页签，`MJ_DEMO=1` 用假战绩看排版（只在模拟器），`MJ_FPS=1` 打印帧率。
- 免费签名 7 天到期；到期前把 `~/Library/Developer/Xcode/UserData/Provisioning Profiles` 里本游戏那份移走再编译，才会换新的。

## 手搓洗牌、动作和 16 种玩法（v0.6）

- **玩法**：新增日本立直、上海敲麻、武汉红中杠、长沙、杭州、东北、福州、贵阳捉鸡。预设、番型、付分和特有流程在 `MahjongCore/Sources/MahjongCore/LocalRules.swift`，日麻的役和符在 `Riichi.swift`。各地打法不统一，本游戏用的口径写在预设注释和规则页里。已知没做：福州抢金、上海荒庄翻倍、武汉起胡番、日麻赤宝牌和中途流局。
- **手搓洗牌** `Scene/HandWash.swift`：木桌、八只手搓牌（你的手跟着手指）、码两排叠起来推出去、庄家抛骰子（上滑）。开局设置或“设置 → 牌局”里切换。牌都是扣着的，码牌前把实体就近调换，所以画面连贯，牌序仍由引擎的随机数决定。
- **木桌** `Tools/room/handtable.py` 自己建模：`blender -b --python Tools/room/handtable.py -- MahjongApp/Room`。Sketchfab 上看中的两个模型作者没有开放下载，没有使用。
- **牌**：白面绿背双色，牌面传统蓝红绿三色（`Tools/make_tiles.py`）。
- **动作** `Scene/Choreography.swift`：出牌 10 种、摸牌 7 种，按“抽牌堆”轮换，抽完才重洗；所有人真的一张张理牌。`RealCharacter.setAim` 让身子提前探过去，手没碰到牌之前牌不会动。
- **隐私**：没亮出来的牌，牌面材质是空白的，不是“转过去看不见”；镜头也限制在绕不到别人牌前面的范围；没胡的人把牌扣着推倒。
- 调试：`MJ_WASH=1`、`MJ_DISCARD=0…9`、`MJ_DRAW=0…6` 固定手法，`MJ_REACH=1` 打印手和牌的差距，`MJ_STOPREADY=1` 托管到能报听就停。

## 联机、画质和真人感语音（v0.7）

**开服务器**（Mac 上，手机和 Mac 在同一个 Wi-Fi）：

```bash
cd MahjongServer && swift run -c release mahjong-server
```

游戏里点“好友同桌”会自动找到它；找不到就按终端打印的地址手动填。开一桌拿 6 位房号，朋友输房号入座，人不够电脑补。

- 服务器说了算：`MahjongServer/Sources/RoomKit/Room.swift` 跑规则引擎，客户端只收自己该看见的。`MahjongCore/Net.swift` 的 `SeatLens` 把没亮的牌换成“未知牌”，编号每局打乱，抓包也看不出别人的牌。
- 掉线电脑代打，回来接着打；App 被杀掉重开也会回到原桌。超时自动出牌。
- 测试：`cd MahjongServer && swift test`。目前只有局域网，没有账号，也没有加密，不要直接放到公网。
- **画面** `Scene/Stage.swift`：自己用 `RealityRenderer` + `CADisplayLink` 驱动，分辨率 720P/1080P/原生/4K，帧率 30/60/120（以屏幕上限为准）。ARView 的帧率开关实测无效，不要换回去。发热时自动降档。
- **声音包** `MahjongApp/Voice/`：7 种普通话 + 2 种粤语，每包 67 句，也能自己录。台词在 `lines.json`。重新生成用 `Tools/voice/`（普通话 Kokoro-82M-v1.1-zh，粤语 CosyVoice-300M-SFT，模型放 `ThirdParty/Voice/`，不进仓库）。都是 AI 合成的声音，不是真人录音。
- 调试：`MJ_ONLINE=create:玩法|join:房号文件`、`MJ_CODE`、`MJ_NEED`、`MJ_NETBOT=1`、`MJ_NETLOSE=第几条`（故意丢消息）、`MJ_SERVER=地址`、`MJ_SOAK=秒`（反复离桌）、`MJ_LOG=文件`、`MJ_FPS=1`。
