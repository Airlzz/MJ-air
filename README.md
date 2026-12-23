<p align="center"><img src="docs/img/banner.jpg" alt="三个敌人：坐下之前是朋友。实时 3D 麻将，16 种玩法，单机加联机，开源。没有广告，不涉及赌博"></p>

<h3 align="center"><a href="#三步跑起来">下载源码试玩</a>　·　<a href="#二次开发">二次开发</a>　·　<a href="docs/开发说明.md">开发说明</a></h3>
<p align="center">iPhone 和 iPad 都能玩，需要 iOS 18 或更新版本。目前要用 Xcode 自己安装，还没有上架。</p>

## 打开就像进了棋牌室

四个人在旁边喝茶聊天，看着都挺和气。你点“开局”，他们放下茶杯，起身，走到牌桌，拉开椅子坐下。从这一刻起，对面三个都是敌人。

<p align="center"><img src="docs/img/walk.gif" width="86%" alt="片头：四个人从茶桌起身，三个敌人依次登场，走到牌桌坐下"></p>

## 有什么不一样

| | |
|---|---|
| **像真人在打** | 摸牌、理牌、出牌、碰杠都真的伸手去拿，出牌有 10 种手法，等牌时会敲桌子、托腮、看别人。 |
| **自己洗牌** | 选手搓洗牌，手指在屏幕上搓，码好两排推出去，再上滑抛骰子。也可以用自动麻将机。 |
| **16 种玩法** | 四川血战、红中、推倒胡、鸡平胡、港式、国标、台湾十六张、日本立直、武汉、长沙等，按各地规则算分。 |
| **能和朋友同桌** | 开一桌，把 6 位房号发给朋友，不在同一个 Wi-Fi 也能玩。掉线电脑代打，回来接着打。 |
| **会说话** | 7 种普通话、2 种粤语嗓音，也能换成自己录的。 |
| **干净** | 没有广告，不用注册，没有充值。不涉及赌博。 |

<p align="center">
  <img src="docs/img/home.jpg" width="49%" alt="主页：四个人在喝茶，功能浮在画面上">
  <img src="docs/img/wash.jpg" width="49%" alt="四个人一起手搓洗牌">
</p>
<p align="center">
  <img src="docs/img/table.jpg" width="49%" alt="四川血战对局">
  <img src="docs/img/foe.jpg" width="49%" alt="片头：敌人二，李姐">
</p>

## 最近更新

**12 月 23 日 · 0.9**

- 改名“三个敌人”，换了新图标和开场
- 打开后先看见房间和人，点一下屏幕，功能再浮出来
- 主页去掉大色块，按钮换成同一种磨砂玻璃
- 进牌桌加了片头：三个敌人依次登场
- 联机默认连公网服务器

**12 月 23 日 · 0.8**

- 主页换成棋牌室休息区，四个人喝茶、倒茶、聊天
- 开局时四个人走到牌桌坐下，不想等可以点“跳过”

**12 月 23 日 · 0.7**

- 可以联机：房号、匹配、掉线代打、断线重连
- 新增 9 个声音包，也可以自己录
- 画质可选 720P 到 4K，帧率可选 30、60、120
- 修复离桌后主页没有功能、点牌位置偏移

**12 月 23 日 · 0.6**

- 新增手搓洗牌，玩法增加到 16 种

## 三步跑起来

需要一台装了 Xcode 27 的 Mac。

1. 下载源码：

   ```bash
   git clone https://github.com/Airlzz/MJ-air.git
   ```

2. 用 Xcode 打开 `KongKeMahjong.xcodeproj`，在 Signing 里换成你自己的开发者账号。免费账号也可以，但装到手机上 7 天后要重装一次。
3. 选 iPhone 或模拟器，点运行。建议用 Release 配置，Debug 会慢很多。

游戏默认连现成的公网服务器。想用自己的，在 Mac 上开一个：

```bash
cd MJ-air/MahjongServer && swift run -c release mahjong-server
```

大家连同一个 Wi-Fi，在“好友同桌”里点“换服务器”，填 Mac 的地址。

## 二次开发

代码用 [MIT 协议](LICENSE)，可以改、可以商用，保留版权声明就行。人物、字体和语音另有授权，用之前请看[素材来源](docs/素材来源.md)。

| 目录 | 内容 |
|---|---|
| `MahjongCore` | 纯 Swift 规则引擎：胡牌、算分、流程和 AI。不依赖界面，可以单独拿去用 |
| `MahjongApp` | 3D 场景、人物动作、声音和界面 |
| `MahjongServer` | 联机服务器：局域网版和公网版 |
| `Tools` | 建模、烘焙、牌面和语音的生成脚本 |

- **加一种玩法**：在 `Rules.swift` 或 `LocalRules.swift` 里加一份规则配置
- **换人物**：替换 `MahjongApp/Characters` 里的模型
- **改走路和动作**：看 `Gait.swift` 和 `Choreography.swift`
- **跑测试**：`cd MahjongCore && swift test -c release -Xswiftc -enable-testing --parallel`

更多细节在[开发说明](docs/开发说明.md)。规则算错了、想加家乡玩法，欢迎[提 Issue](https://github.com/Airlzz/MJ-air/issues) 或直接发 PR。

---

本游戏仅供娱乐，禁止用于赌博。截图来自 iOS 模拟器。[隐私政策](docs/隐私政策.md)
