import Foundation
import Network
import MahjongCore
import RoomKit

// 用法：swift run -c release mahjong-server [端口，默认 7788]
// 同一个 Wi-Fi 下的手机会自动发现它（Bonjour：_kongke-mj._tcp）。

setvbuf(stdout, nil, _IOLBF, 0)
let port = CommandLine.arguments.dropFirst().first.flatMap(UInt16.init) ?? 7788
let stamp: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()

@MainActor
final class Connection {
    let c: NWConnection
    let hub: Hub
    var player: Player?
    private var epoch = 0
    var closed = false
    var onClose: (() -> Void)?
    init(_ c: NWConnection, _ hub: Hub) { self.c = c; self.hub = hub }

    func start() {
        c.stateUpdateHandler = { [weak self] s in
            MainActor.assumeIsolated {
                switch s { case .failed, .cancelled: self?.close(); default: break }
            }
        }
        c.start(queue: .main)
        read()
        Task { try? await Task.sleep(for: .seconds(10)); if self.player == nil { self.close() } }       // 连上不说话的踢掉
        heartbeat()
    }
    /// 每 8 秒 ping 一次；对方悄悄断网时靠它发现。
    private func heartbeat() {
        Task {
            while !closed {
                try? await Task.sleep(for: .seconds(8))
                guard !closed else { return }
                var alive = false
                let m = NWProtocolWebSocket.Metadata(opcode: .ping)
                m.setPongHandler(.main) { e in if e == nil { alive = true } }
                c.send(content: Data(), contentContext: .init(identifier: "ping", metadata: [m]), completion: .idempotent)
                try? await Task.sleep(for: .seconds(6))
                if !alive { close() }
            }
        }
    }
    func close() {
        guard !closed else { return }
        closed = true
        c.cancel()
        if let p = player { hub.gone(p, epoch: epoch) }
        player = nil
        onClose?()
    }
    func send(_ m: ServerMessage) {
        guard !closed else { return }
        c.send(content: NetCoder.encode(m), contentContext: .init(identifier: "t", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)]), completion: .contentProcessed { _ in })
    }
    private func read() {
        c.receiveMessage { [weak self] data, ctx, _, err in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                if err != nil { self.close(); return }
                let op = (ctx?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata)?.opcode
                if op == .close { self.close(); return }
                if op == .text || op == .binary, let d = data, let m = NetCoder.decode(ClientMessage.self, d) { self.take(m) }
                self.read()
            }
        }
    }
    private func take(_ m: ClientMessage) {
        if case .hello(let n, let v, let t, let ver) = m {
            guard player == nil else { return }
            player = hub.hello(name: n, voice: v, token: t, version: ver) { [weak self] in self?.send($0) }
            epoch = player?.epoch ?? 0
            if player == nil { Task { try? await Task.sleep(for: .seconds(0.5)); self.close() } }
        } else if let p = player { hub.receive(m, from: p) }
    }
}

/// 这台电脑在局域网里的 IPv4 地址。
func addresses() -> [String] {
    var out: [String] = [], p: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&p) == 0 else { return [] }
    defer { freeifaddrs(p) }
    var i = p
    while let x = i {
        i = x.pointee.ifa_next
        guard let a = x.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), String(cString: x.pointee.ifa_name).hasPrefix("en") else { continue }
        var h = [CChar](repeating: 0, count: 64)
        if getnameinfo(a, socklen_t(a.pointee.sa_len), &h, 64, nil, 0, NI_NUMERICHOST) == 0 { out.append(String(cString: h)) }
    }
    return out
}

@MainActor
func serve() throws -> NWListener {
    let hub = Hub()
    hub.log = { print("[\(stamp.string(from: Date()))] \($0)") }
    let p = NWParameters.tcp
    p.allowLocalEndpointReuse = true
    let ws = NWProtocolWebSocket.Options()
    ws.autoReplyPing = true
    ws.maximumMessageSize = 64 * 1024
    p.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
    let l = try NWListener(using: p, on: NWEndpoint.Port(rawValue: port)!)
    // 广播里带上主机名和端口，手机直接用 ws://主机名:端口 连
    var hostName = ProcessInfo.processInfo.hostName
    if !hostName.hasSuffix(".local") { hostName = (hostName.split(separator: ".").first.map(String.init) ?? hostName) + ".local" }
    l.service = .init(name: "三个敌人", type: "_kongke-mj._tcp", txtRecord: NWTXTRecord(["host": hostName, "ip": addresses().first ?? "", "port": String(port)]))
    var all: [ObjectIdentifier: Connection] = [:]
    l.newConnectionHandler = { c in
        MainActor.assumeIsolated {
            guard all.count < 400 else { c.cancel(); return }
            let k = Connection(c, hub)
            all[ObjectIdentifier(k)] = k
            k.onClose = { [weak k] in if let k { all[ObjectIdentifier(k)] = nil } }
            k.start()
        }
    }
    l.stateUpdateHandler = { s in
        switch s {
        case .ready: print("三个敌人服务器已启动。手机手动连的话填：\(addresses().map { "\($0):\(port)" }.joined(separator: " 或 "))\n同一个 Wi-Fi 下的手机打开“好友同桌”就能找到。按 Ctrl-C 停止。")
        case .failed(let e): print("启动失败：\(e)"); exit(1)
        default: break
        }
    }
    l.start(queue: .main)
    return l
}
let listener = try MainActor.assumeIsolated { try serve() }
withExtendedLifetime(listener) { dispatchMain() }
