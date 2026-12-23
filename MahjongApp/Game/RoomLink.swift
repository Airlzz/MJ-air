import Foundation
import Network
import CryptoKit
import Observation
import MahjongCore

/// 跟服务器的连接：找服务器、连、断了自动重连。牌局消息排队交给 GameController。
@MainActor
@Observable
final class RoomLink {
    enum State: Equatable { case off, searching, connecting, online, lost, failed(String) }
    private(set) var state: State = .off
    private(set) var room: RoomInfo?
    private(set) var matching: (waiting: Int, seconds: Int)?
    var notice: String?
    /// 房间解散、被移出时的原因。
    private(set) var closedReason: String?

    @ObservationIgnored private var c: NWConnection?
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var endpoint: NWEndpoint?
    /// 身份存在本机：App 被杀掉重开，也能回到原来的桌子。
    @ObservationIgnored private var token: String? = UserDefaults.standard.string(forKey: "netToken") { didSet { UserDefaults.standard.set(token, forKey: "netToken") } }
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
        let p = secure ? NWParameters(tls: Self.pinned(), tcp: .init()) : NWParameters.tcp, ws = NWProtocolWebSocket.Options()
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
                    self.send(.hello(name: Pref.nickname, voice: VoicePack.choice()[0], token: self.token, version: netVersion))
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
        if tries > (token == nil ? 1 : 30) {
            wanted = false
            state = .failed(token == nil ? "连不上服务器。检查一下网络，稍后再试。" : "和服务器断开了")
            if room != nil { closedReason = "和服务器断开太久" ; room = nil }
            push(.left(reason: "和服务器断开了"))
            return
        }
        state = .lost
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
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

    func disconnect() {
        wanted = false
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
            if again, room != nil { room = nil; closedReason = "服务器重启了，房间没了"; push(.left(reason: "服务器重启了")) }
        case .room(let r): room = r; matching = nil; closedReason = nil; Self.unfinished = r.playing; push(m)
        case .matching(let w, let s): matching = (w, s)
        case .left(let why):
            if !why.isEmpty { closedReason = why }
            Self.unfinished = false
            room = nil; matching = nil
            push(m)
        case .error(let e): notice = e; push(m)
        case .said(let s, let k): onSaid?(s, k)
        default: push(m)
        }
    }
    private func push(_ m: ServerMessage) {
        if loseAt >= 0, case .batch = m { loseAt -= 1; if loseAt < 0 { debugLog("MJ NET 故意丢了一条"); return } }
        if let r = reader { reader = nil; r.resume(returning: m) } else if room?.playing == true || !queue.isEmpty { queue.append(m) }
        if queue.count > 400 { resync() }
    }
    /// 牌局那边一条条取。返回 nil = 连接没了。
    func next() async -> ServerMessage? {
        if !queue.isEmpty { return queue.removeFirst() }
        return await withCheckedContinuation { reader = $0 }
    }
    func stopReading() { reader?.resume(returning: nil); reader = nil }

    func leaveRoom() {
        send(.leave)
        room = nil; matching = nil; queue = []; closedReason = nil
        Self.unfinished = false
        stopReading()
    }
}
