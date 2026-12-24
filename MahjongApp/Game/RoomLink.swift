import Foundation
import Network
import CryptoKit
import Observation
import UIKit
import MahjongCore

/// 聊天里的一句。seat 0 = 我。
struct ChatLine: Identifiable, Equatable { let id = UUID(); let seat: Int; let name: String; let text: String }

/// 跟服务器的连接：找服务器、连、断了自动重连。牌局消息排队交给 GameController。
@MainActor
@Observable
final class RoomLink {
    enum State: Equatable { case off, searching, connecting, online, lost, failed(String) }
    private(set) var state: State = .off
    private(set) var room: RoomInfo?
    private(set) var matching: (waiting: Int, seconds: Int)?
    var notice: String?
    /// 开房、加入、匹配已经发出去，还没等到回音。
    private(set) var asking: ClientMessage?
    private(set) var ballot: Ballot?
    /// 往返一趟多少毫秒。
    private(set) var delay: Int?
    /// 这次上桌用谁。跟同桌撞了会自动换一个，不改你平时的选择。
    private(set) var look = Cast.look(0)
    func choose(_ p: Persona) {
        guard p.id != look.who else { return }
        var g = Guise(who: p.id); g.rest = look.rest
        g.selfie = FaceSwap.has(p)
        look = g
        Cast.save(g, seat: 0)
        SoundEngine.shared.applySettings()
        send(.look(g.wire))
        send(.rename(name: name, voice: VoicePack.choice()[0]))
    }
    /// 没起昵称就用这次上桌的人物的名字。
    private var name: String { Pref.nickname == "我" ? look.persona.name : Pref.nickname }
    /// 后来的人让先来的人。
    private func avoidTwin(_ r: RoomInfo) {
        guard !r.playing, let me = r.mySeat else { return }
        let order = [0, 2, 1, 3]                                   // 服务器按这个顺序安排座位
        let mine = order.firstIndex(of: me)!
        var used = Set<String>(), clash = false
        for i in 1..<4 where !r.seats[i].empty {
            guard let w = r.seats[i].look.flatMap(Guise.init(wire:))?.who else { continue }
            used.insert(w)
            if w == look.who, order.firstIndex(of: (me + i) % 4)! < mine { clash = true }
        }
        guard clash, let p = Persona.all.filter({ !used.contains($0.id) }).randomElement() else { return }
        look = Guise(who: p.id)
        send(.look(look.wire))
        send(.rename(name: name, voice: VoicePack.choice()[0]))
    }
    @ObservationIgnored var onChat: ((Int, String) -> Void)?
    @ObservationIgnored private var sentPing: [Int: Date] = [:]
    @ObservationIgnored private var pingID = 0
    @ObservationIgnored private var lastHeard = Date()
    @ObservationIgnored private var beat: Task<Void, Never>?
    @ObservationIgnored private var askID = 0
    @ObservationIgnored private var farewell: Task<Void, Never>?
    /// 房间解散、被移出时的原因。
    private(set) var closedReason: String?

    @ObservationIgnored private var c: NWConnection?
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var endpoint: NWEndpoint?
    /// 身份存在本机：App 被杀掉重开，也能回到原来的桌子。
    /// 跟这台手机绑在一起：换机、从备份恢复会把设置也带过去，两台手机用同一个身份会互相顶下线。
    private static var device: String { UIDevice.current.identifierForVendor?.uuidString ?? "?" }
    @ObservationIgnored private var token: String? = {
        let d = UserDefaults.standard
        guard let o = d.string(forKey: "netDevice") else { return nil }
        return o == RoomLink.device ? d.string(forKey: "netToken") : nil
    }() { didSet { UserDefaults.standard.set(token, forKey: "netToken"); UserDefaults.standard.set(Self.device, forKey: "netDevice") } }
    /// 上次退出时还在桌上。
    static var unfinished: Bool { get { UserDefaults.standard.bool(forKey: "netPlaying") } set { UserDefaults.standard.set(newValue, forKey: "netPlaying") } }
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var queue: [ServerMessage] = []
    @ObservationIgnored private var reader: CheckedContinuation<ServerMessage?, Never>?
    @ObservationIgnored var onSaid: ((Int, String) -> Void)?
    static let typeName = "_kongke-mj._tcp"

    /// 公网服务器。证书是自己签的，所以只认这一个指纹（证书 DER 的 SHA-256）；换证书要同时改这里。
    static let cloud = "wss://8.148.233.5:7788"
    static let cloudPin = "df1a5d8729eeb65b5d2a335c9f1ad3e032e328de3caa74086a92b374c59352a2"
    /// 地址填这个就在同一个 Wi-Fi 里找。
    static let lan = "lan"

    /// 手填的地址（host 或 host:port），空着就连公网服务器。
    static var savedHost: String {
        get { ProcessInfo.processInfo.environment["MJ_SERVER"] ?? UserDefaults.standard.string(forKey: "serverHost") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "serverHost") }
    }

    static func address(_ h: String) -> NWEndpoint? {
        var t = h.trimmingCharacters(in: .whitespaces)
        if !t.hasPrefix("ws://"), !t.hasPrefix("wss://") { t = "ws://" + (t.contains(":") ? t : t + ":7788") }
        guard let u = URL(string: t), u.host() != nil else { return nil }
        return .url(u)
    }

    // MARK: 连接

    func connect() {
        farewell?.cancel(); farewell = nil
        guard !wanted || state == .off || state == .lost || isFailed else { return }
        wanted = true
        tries = 0
        notice = nil
        find()
    }
    private var isFailed: Bool { if case .failed = state { return true }; return false }

    private func find() {
        browser?.cancel(); browser = nil
        let h = Self.savedHost.isEmpty ? Self.cloud : Self.savedHost
        if h != Self.lan {
            guard let u = Self.address(h) else { wanted = false; state = .failed("这个地址不对，检查一下。"); return }
            dial(u)
            return
        }
        state = .searching
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: Self.typeName, domain: nil), using: .tcp)
        browser = b
        b.browseResultsChangedHandler = { [weak self] r, _ in
            MainActor.assumeIsolated {
                guard let self, self.state == .searching, let first = r.first else { return }
                var e = first.endpoint
                if case .bonjour(let t) = first.metadata, let port = t["port"] {
                    let host = self.tries % 2 == 0 ? t["ip"].flatMap { $0.isEmpty ? nil : $0 } ?? t["host"] : t["host"]
                    if let host, let u = Self.address("\(host):\(port)") { e = u }
                }
                self.browser?.cancel(); self.browser = nil
                self.dial(e)
            }
        }
        b.start(queue: .main)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, self.state == .searching, self.browser === b else { return }
            b.cancel()
            self.browser = nil
            self.wanted = false
            self.state = .failed("没找到服务器。确认电脑上的服务器开着、手机和电脑连的是同一个 Wi-Fi，或者手动填电脑的地址。")
        }
    }

    private func dial(_ e: NWEndpoint) {
        endpoint = e
        state = tries == 0 ? .connecting : .lost
        c?.stateUpdateHandler = nil
        c?.cancel()
        var secure = false
        if case .url(let u) = e { secure = u.scheme == "wss" }
        // 小消息立刻发，不攒包；半死不活的连接早点发现
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true; tcp.connectionTimeout = 5; tcp.enableKeepalive = true; tcp.keepaliveIdle = 10; tcp.keepaliveInterval = 5; tcp.keepaliveCount = 2
        let p = NWParameters(tls: secure ? Self.pinned() : nil, tcp: tcp), ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = 1 << 20
        p.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        let n = NWConnection(to: e, using: p)
        c = n
        n.stateUpdateHandler = { [weak self, weak n] s in
            MainActor.assumeIsolated {
                guard let self, let n, self.c === n else { return }
                switch s {
                case .ready:
                    self.lastHeard = Date()
                    if self.room == nil { self.look = Cast.look(0) }
                    self.send(.hello(name: self.name, voice: VoicePack.choice()[0], token: self.token, version: netVersion))
                    self.send(.look(self.look.wire))
                    self.read(n)
                case .failed, .waiting: self.drop(n)
                default: break
                }
            }
        }
        n.start(queue: .main)
        Task { [weak self, weak n] in
            try? await Task.sleep(for: .seconds(6))
            guard let self, let n, self.c === n, self.state != .online else { return }
            self.drop(n)
        }
    }
    /// 只信任指纹对得上的那张证书，别人冒充不了服务器。
    private static func pinned() -> NWProtocolTLS.Options {
        let o = NWProtocolTLS.Options(), pin = cloudPin
        sec_protocol_options_set_min_tls_protocol_version(o.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_verify_block(o.securityProtocolOptions, { _, trust, done in
            let t = sec_trust_copy_ref(trust).takeRetainedValue()
            guard let leaf = (SecTrustCopyCertificateChain(t) as? [SecCertificate])?.first else { done(false); return }
            done(SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined() == pin)
        }, .global())
        return o
    }
    private func read(_ n: NWConnection) {
        n.receiveMessage { [weak self, weak n] d, ctx, _, err in
            MainActor.assumeIsolated {
                guard let self, let n, self.c === n else { return }
                let op = (ctx?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata)?.opcode
                if err != nil || op == .close { self.drop(n); return }
                self.lastHeard = Date()
                if let d, op == .text, let m = NetCoder.decode(ServerMessage.self, d) { self.take(m) }
                self.read(n)
            }
        }
    }
    /// 断了：每 2 秒重试一次，最多一分钟。
    private func drop(_ n: NWConnection) {
        guard c === n else { return }
        n.stateUpdateHandler = nil
        n.cancel()
        c = nil
        guard wanted, let e = endpoint else { return }
        tries += 1
        if tries > (token == nil ? 3 : 40) {
            wanted = false
            state = .failed(token == nil ? "连不上服务器。检查一下网络，稍后再试。" : "和服务器断开了")
            if room != nil { closedReason = "和服务器断开太久" ; room = nil }
            push(.left(reason: "和服务器断开了"))
            return
        }
        state = .lost
        let wait = [0.15, 0.6, 1.2][min(2, tries - 1)]          // 头一次马上重连，之后再慢下来
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, self.wanted, self.c == nil else { return }
            self.dial(e)
        }
    }
    /// 漏了消息、桌面对不上：马上重连一次，服务器会把整桌现状重发一遍。
    func resync() {
        guard wanted, state == .online, let e = endpoint, Date().timeIntervalSince(lastSync) > 3 else { return }
        lastSync = Date()
        queue = []
        dial(e)
    }
    @ObservationIgnored private var lastSync = Date.distantPast
    @ObservationIgnored private var loseAt = ProcessInfo.processInfo.environment["MJ_NETLOSE"].flatMap(Int.init) ?? -1       // 调试：故意丢掉第几条牌局消息

    /// 关掉面板先不断开，两分钟内再打开就是秒连。
    func rest() {
        guard room == nil else { return }
        if matching != nil { send(.leave); matching = nil }
        asking = nil; notice = nil
        farewell?.cancel()
        farewell = Task { [weak self] in try? await Task.sleep(for: .seconds(120)); if !Task.isCancelled, self?.room == nil { self?.disconnect() } }
    }
    /// 开房、加入、匹配。没连上也收下，连上马上发；断线重连后自动补发；一直没回音就说清楚。
    func ask(_ m: ClientMessage) {
        notice = nil; closedReason = nil
        asking = m
        askID += 1
        let id = askID
        if state == .online { send(m) } else { connect() }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, self.askID == id, self.asking != nil else { return }
            self.probe(force: true)                                 // 五秒没动静：多半是连接死了，换一条
            try? await Task.sleep(for: .seconds(7))
            guard self.askID == id, self.asking != nil else { return }
            self.asking = nil
            self.notice = "服务器没回应，检查一下网络再试"
        }
    }
    /// 回到前台、久没动静时：看看连接还活着没有，死了立刻换一条。
    func probe(force: Bool = false) {
        guard wanted, let e = endpoint else { return }
        if force || state != .online { tries = max(tries, 1); dial(e); return }
        let asked = Date()
        ping()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard let self, self.wanted, self.state == .online, self.lastHeard < asked else { return }
            self.dial(e)
        }
    }
    private func ping() {
        pingID += 1
        sentPing = sentPing.filter { Date().timeIntervalSince($0.value) < 30 }
        sentPing[pingID] = Date()
        send(.ping(pingID))
    }
    private func startBeat() {
        beat?.cancel()
        beat = Task { [weak self] in
            while !Task.isCancelled {
                self?.ping()
                try? await Task.sleep(for: .seconds(6))
                guard let self, !Task.isCancelled, self.wanted else { return }
                if self.state == .online, Date().timeIntervalSince(self.lastHeard) > 9 { self.probe(force: true); return }
            }
        }
    }

    func disconnect() {
        wanted = false
        asking = nil; ballot = nil; delay = nil
        beat?.cancel(); beat = nil
        farewell?.cancel(); farewell = nil
        browser?.cancel(); browser = nil
        c?.stateUpdateHandler = nil
        c?.cancel(); c = nil
        room = nil; matching = nil; queue = []
        Self.unfinished = false
        state = .off
        reader?.resume(returning: nil); reader = nil
    }

    func send(_ m: ClientMessage) {
        c?.send(content: NetCoder.encode(m), contentContext: .init(identifier: "t", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)]), completion: .contentProcessed { _ in })
    }

    // MARK: 收

    private func take(_ m: ServerMessage) {
        switch m {
        case .welcome(let t, _):
            let again = token != nil && t != token               // 服务器重启过，旧房间没了
            token = t; tries = 0; state = .online
            startBeat()
            if let a = asking { send(a) }
            if again, room != nil { room = nil; closedReason = "服务器重启了，房间没了"; push(.left(reason: "服务器重启了")) }
        case .room(let r): room = r; matching = nil; asking = nil; if !r.playing { ballot = nil }; avoidTwin(r); closedReason = nil; Self.unfinished = r.playing; push(m)
        case .matching(let w, let s): matching = (w, s); asking = nil
        case .pong(let n): if let t = sentPing.removeValue(forKey: n) { delay = Int(Date().timeIntervalSince(t) * 1000) }
        case .chat(let s, let t): onChat?(s, t)
        case .ballot(let b): ballot = b
        case .ballotOver: ballot = nil; push(m)
        case .matchOver: ballot = nil; Self.unfinished = false; push(m)
        case .left(let why):
            guard !why.isEmpty else { break }                      // 自己要走的，本机早就清掉了；别把刚开的新房间也清了
            closedReason = why
            Self.unfinished = false
            room = nil; matching = nil; ballot = nil
            push(m)
        case .error(let e): asking = nil; notice = e; push(m)
        case .said(let s, let k): onSaid?(s, k)
        default: push(m)
        }
    }
    private func push(_ m: ServerMessage) {
        if loseAt >= 0, case .batch = m { loseAt -= 1; if loseAt < 0 { debugLog("MJ NET 故意丢了一条"); return } }
        if let r = reader { reader = nil; r.resume(returning: m) } else if room?.playing == true || seated || !queue.isEmpty { queue.append(m) }
        if queue.count > 400 { resync() }
    }
    /// 牌局那边一条条取。返回 nil = 连接没了。
    func next() async -> ServerMessage? {
        if !queue.isEmpty { return queue.removeFirst() }
        return await withCheckedContinuation { reader = $0 }
    }
    /// 牌局还在读消息（散场的总账到的时候，房间已经不是“正在打”了）。
    @ObservationIgnored var seated = false
    /// 手机还没演完的消息有几条，多了就加快动作追上去。
    var backlog: Int { queue.count }
    func stopReading() { reader?.resume(returning: nil); reader = nil }

    func leaveRoom() {
        send(.leave)
        room = nil; matching = nil; queue = []; closedReason = nil; asking = nil; ballot = nil; notice = nil
        Self.unfinished = false
        stopReading()
    }
}
