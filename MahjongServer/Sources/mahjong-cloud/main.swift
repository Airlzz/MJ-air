import Foundation
import NIOCore
import NIOPosix
import NIOHTTP1
import NIOWebSocket
import NIOSSL
import MahjongCore
import RoomKit

// 公网版服务器。用法：mahjong-cloud <证书.pem> <私钥.pem> [端口，默认 7788]
// 只收 wss://，客户端认死这张证书（指纹写在 RoomLink.swift 里）。

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
guard args.count >= 3 else { print("用法：mahjong-cloud <证书.pem> <私钥.pem> [端口]"); exit(2) }
let port = args.count > 3 ? Int(args[3]) ?? 7788 : 7788

/// 总连接数、每个 IP 的连接数、输错房号的次数都有上限。手机流量常常很多人共用一个 IP，所以每 IP 不能卡太死。
@MainActor
enum Limits {
    static var total = 0
    static var perIP: [String: Int] = [:]
    static var misses: [String: (since: Date, n: Int)] = [:]

    static func enter(_ ip: String) -> Bool {
        guard total < 400, perIP[ip, default: 0] < 40 else { return false }
        total += 1; perIP[ip, default: 0] += 1
        return true
    }
    static func exit(_ ip: String) {
        total -= 1
        let n = perIP[ip, default: 1] - 1
        perIP[ip] = n > 0 ? n : nil
    }
    /// 只数输错的房号。同一个 IP 后面可能有很多正常玩家，所以每 IP 放得宽，单个连接卡得紧。
    static func missed(_ ip: String) {
        let now = Date()
        if misses.count > 2000 { misses = misses.filter { now.timeIntervalSince($0.value.since) < 60 } }
        if let m = misses[ip], now.timeIntervalSince(m.since) < 60 { misses[ip] = (m.since, m.n + 1) } else { misses[ip] = (now, 1) }
    }
    static func blocked(_ ip: String) -> Bool { misses[ip].map { $0.n >= 120 && Date().timeIntervalSince($0.since) < 60 } ?? false }
}

/// 一个连接在主线程这边的样子。网络线程按顺序把消息派到主队列，Hub 只在主线程上跑。
@MainActor
final class Session {
    let channel: Channel, ip: String, hub: Hub
    private var player: Player?
    private var epoch = 0
    private var closed = false, admitted = false
    private var allowance = 60.0, last = Date()
    private var wrong: [Date] = []

    nonisolated init(_ c: Channel, _ ip: String, _ hub: Hub) { channel = c; self.ip = ip; self.hub = hub }

    func open() {
        guard Limits.enter(ip) else { closed = true; channel.close(promise: nil); return }
        admitted = true
        Task { try? await Task.sleep(for: .seconds(10)); if self.player == nil { self.channel.close(promise: nil) } }      // 连上不说话的踢掉
    }
    func gone() {
        if admitted { admitted = false; Limits.exit(ip) }
        closed = true
        if let p = player { player = nil; hub.gone(p, epoch: epoch) }
    }
    func take(_ d: Data) {
        guard !closed else { return }
        // 平均每秒 20 条，攒满 60 条
        let now = Date()
        allowance = min(60, allowance + now.timeIntervalSince(last) * 20) - 1
        last = now
        guard allowance > 0 else { channel.close(promise: nil); return }
        guard let m = NetCoder.decode(ClientMessage.self, d) else { return }
        if case .hello(let n, let v, let t, let ver) = m {
            guard player == nil else { return }
            player = hub.hello(name: n, voice: String(v.prefix(16)), token: t, version: ver) { [weak self] in self?.send($0) }
            epoch = player?.epoch ?? 0
            if player == nil { Task { try? await Task.sleep(for: .seconds(0.5)); self.channel.close(promise: nil) } }
        } else if let p = player {
            if case .join(let code) = m {
                wrong.removeAll { now.timeIntervalSince($0) > 60 }
                guard wrong.count < 10, !Limits.blocked(ip) else { send(.error("输错太多次了，等一分钟再试")); return }
                if hub.rooms[code] == nil { wrong.append(now); Limits.missed(ip) }
            }
            hub.receive(m, from: p)
        }
    }
    private func send(_ m: ServerMessage) {
        guard !closed else { return }
        guard channel.isWritable else { channel.close(promise: nil); return }       // 对方收不动了，断开让它重连拿快照
        let d = NetCoder.encode(m)
        channel.writeAndFlush(WebSocketFrame(fin: true, opcode: .text, data: ByteBuffer(bytes: d)), promise: nil)
    }
}

final class SocketHandler: ChannelInboundHandler {
    typealias InboundIn = WebSocketFrame
    typealias OutboundOut = WebSocketFrame
    private let session: Session
    private var heard = NIODeadline.now()
    private var beat: RepeatedTask?
    init(_ s: Session) { session = s }

    private func main(_ f: @escaping @MainActor (Session) -> Void) {
        let s = session
        DispatchQueue.main.async { MainActor.assumeIsolated { f(s) } }
    }
    func handlerAdded(context: ChannelHandlerContext) {
        main { $0.open() }
        let ch = context.channel
        // 每 8 秒 ping 一次，20 秒没动静就当断了
        beat = context.eventLoop.scheduleRepeatedTask(initialDelay: .seconds(8), delay: .seconds(8)) { [weak self] _ in
            guard let self else { return }
            if NIODeadline.now() - self.heard > .seconds(20) { ch.close(promise: nil); return }
            ch.writeAndFlush(WebSocketFrame(fin: true, opcode: .ping, data: ByteBuffer()), promise: nil)
        }
    }
    func channelInactive(context: ChannelHandlerContext) {
        beat?.cancel(); beat = nil
        main { $0.gone() }
        context.fireChannelInactive()
    }
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let f = unwrapInboundIn(data)
        heard = .now()
        switch f.opcode {
        case .text, .binary:
            let d = Data(f.unmaskedData.readableBytesView)
            main { $0.take(d) }
        case .ping: context.writeAndFlush(wrapOutboundOut(WebSocketFrame(fin: true, opcode: .pong, data: f.unmaskedData)), promise: nil)
        case .connectionClose: context.close(promise: nil)
        default: break
        }
    }
    func errorCaught(context: ChannelHandlerContext, error: Error) { context.close(promise: nil) }
}

/// 握手阶段出错（扫端口的、不是 TLS 的）直接断开。
final class DropOnError: ChannelInboundHandler {
    typealias InboundIn = NIOAny
    func errorCaught(context: ChannelHandlerContext, error: Error) { context.close(promise: nil) }
}

let stamp: DateFormatter = { let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss"; return f }()
let hub: Hub = MainActor.assumeIsolated {
    let h = Hub()
    h.log = { print("[\(stamp.string(from: Date()))] \($0)") }
    return h
}

do {
    var conf = TLSConfiguration.makeServerConfiguration(
        certificateChain: try NIOSSLCertificate.fromPEMFile(args[1]).map { .certificate($0) },
        privateKey: .privateKey(try NIOSSLPrivateKey(file: args[2], format: .pem)))
    conf.minimumTLSVersion = .tlsv12
    let tls = try NIOSSLContext(configuration: conf)
    let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
    let server = try ServerBootstrap(group: group)
        .serverChannelOption(.backlog, value: 128)
        .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
        .childChannelOption(.tcpOption(.tcp_nodelay), value: 1)
        .childChannelOption(.writeBufferWaterMark, value: .init(low: 256 * 1024, high: 1024 * 1024))
        .childChannelInitializer { ch in
            let ip = ch.remoteAddress?.ipAddress ?? "?"
            let upgraded = NIOLoopBound(Flag(), eventLoop: ch.eventLoop)
            ch.eventLoop.scheduleTask(in: .seconds(10)) { if !upgraded.value.on { ch.close(promise: nil) } }
            let up = NIOWebSocketServerUpgrader(maxFrameSize: 64 * 1024, shouldUpgrade: { c, _ in c.eventLoop.makeSucceededFuture(HTTPHeaders()) }) { c, _ in
                c.eventLoop.makeCompletedFuture {
                    upgraded.value.on = true
                    try c.pipeline.syncOperations.addHandlers([
                        NIOWebSocketFrameAggregator(minNonFinalFragmentSize: 1, maxAccumulatedFrameCount: 64, maxAccumulatedFrameSize: 64 * 1024),
                        SocketHandler(Session(c, ip, hub)),
                    ])
                }
            }
            return ch.eventLoop.makeCompletedFuture {
                try ch.pipeline.syncOperations.addHandler(NIOSSLServerHandler(context: tls))
            }.flatMap {
                ch.pipeline.configureHTTPServerPipeline(withServerUpgrade: (upgraders: [up], completionHandler: { _ in }))
            }.flatMap { ch.pipeline.addHandler(DropOnError()) }
        }
        .bind(host: "0.0.0.0", port: port).wait()
    print("上桌麻将公网服务器已启动，端口 \(port)")
    withExtendedLifetime(server) { dispatchMain() }
} catch {
    print("启动失败：\(error)")
    exit(1)
}

final class Flag { var on = false }
