import SwiftUI
import AVFoundation

/// 换人、换表情、捏脸、换成自己的脸。人就坐在左边，改什么马上看到。
struct WardrobeView: View {
    let scene: TableScene
    @Binding var seat: Int
    var onClose: () -> Void

    private enum Tab: Hashable { case who, emote, face }
    @State private var tab: Tab = ProcessInfo.processInfo.environment["MJ_TAB"] == "face" ? .face : ProcessInfo.processInfo.environment["MJ_TAB"] == "emote" ? .emote : .who
    @State private var look = Cast.look(0)
    @State private var side = 0                      // 0 全部、1 女、2 男
    @State private var busy = false
    @State private var camera = false
    @State private var trouble: String?

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { s in chair(s) }
                    Spacer(minLength: 0)
                    Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 14, weight: .heavy)).frame(width: 44, height: 44) }
                        .buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.07), radius: 22)).accessibilityLabel("关闭")
                }
                .padding(.horizontal, 16).padding(.top, 12)
                HStack {
                    Choice(options: [(.who, "人物"), (.emote, "表情"), (.face, "捏脸")], pick: $tab)
                    Spacer()
                    if tab == .who { Choice(options: [(0, "全部"), (1, "女"), (2, "男")], pick: $side) }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                ScrollView(.vertical, showsIndicators: false) {
                    Group {
                        switch tab {
                        case .who: people
                        case .emote: emotes
                        case .face: face
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 18)
                }
            }
            .foregroundStyle(Flat.ink)
            .frame(width: 440)
            .background(Flat.paper)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.28), radius: 30, y: 10)
            .environment(\.colorScheme, .light)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.vertical, 12)
        }
        .onAppear { sit(seat) }
        .onChange(of: tab) { aim() }
        .fullScreenCover(isPresented: $camera) { SelfieView { shot in camera = false; if let shot { paste(shot) } } }
        .alert("没贴上", isPresented: .init(get: { trouble != nil }, set: { if !$0 { trouble = nil } })) { Button("好", role: .cancel) {} } message: { Text(trouble ?? "") }
        #if targetEnvironment(simulator)
        .task {                                    // 模拟器没有相机：用文件代替自拍
            if let p = ProcessInfo.processInfo.environment["MJ_SELFIE"], let i = UIImage(contentsOfFile: p)?.cgImage { try? await Task.sleep(for: .seconds(3)); paste(i) }
            if ProcessInfo.processInfo.environment["MJ_EMOTE"] != nil {           // 调试：每 2 秒换一个表情
                try? await Task.sleep(for: .seconds(4))
                for e in Emote.all { debugLog("MJ EMOTE \(e.id)"); scene.characters[seat].play(e, seconds: 1.8); try? await Task.sleep(for: .seconds(2)) }
            }
            if ProcessInfo.processInfo.environment["MJ_SWAP"] != nil {            // 调试：所有人轮流换到四个座位，记耗时和内存
                try? await Task.sleep(for: .seconds(4))
                for (i, p) in (Persona.all + Persona.all).enumerated() {
                    let s = i % 4, t0 = Date()
                    await scene.recast(s, Guise(who: p.id))
                    var m = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
                    _ = withUnsafeMutablePointer(to: &m) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
                    debugLog(String(format: "MJ SWAP %d %@ %.2f 秒 内存 %d MB %@", i, p.id, Date().timeIntervalSince(t0), Int(m.phys_footprint >> 20), scene.characters[s] is RealCharacter && scene.looks[s].who == p.id ? "好" : "没换上"))
                    try? await Task.sleep(for: .seconds(0.25))
                }
            }
            if ProcessInfo.processInfo.environment["MJ_SHAPE"] != nil {           // 调试：每 1.5 秒把一根滑杆推到两头
                try? await Task.sleep(for: .seconds(4))
                for f in FaceShape.allCases { for v in [Float(-1), 1] { var l = look; l.shape = l.shape.map { _ in 0 }; l.shape[f.rawValue] = v; scene.characters[seat].apply(l); debugLog("MJ SHAPE \(f.name) \(v)"); try? await Task.sleep(for: .seconds(1.5)) } }
            }
        }
        #endif
    }

    private func chair(_ s: Int) -> some View {
        let on = s == seat
        return Button { sit(s) } label: {
            VStack(spacing: 2) {
                Portrait(size: 42, seat: s).overlay(Circle().strokeBorder(Flat.ink, lineWidth: on ? 3 : 0))
                Text(s == 0 ? "我" : (on ? look : Cast.look(s)).persona.name).font(.system(size: 12, weight: on ? .heavy : .semibold)).lineLimit(1)
            }
            .frame(width: 62).opacity(on ? 1 : 0.62).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(s == 0 ? "给我自己换" : "给\(Cast.name(s))换").accessibilityAddTraits(on ? .isSelected : [])
        .id("\(s)-\(on ? look.who : Cast.look(s).who)")
    }

    // MARK: 人物

    private var people: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach(Persona.all.filter { side == 0 || $0.woman == (side == 1) }) { p in
                let on = p.id == look.who
                Button { choose(p) } label: {
                    VStack(spacing: 0) {
                        PersonaFace(persona: p).frame(height: 92).frame(maxWidth: .infinity)
                            .background(LinearGradient(colors: [Color(red: 0.80, green: 0.85, blue: 0.84), Color(red: 0.90, green: 0.92, blue: 0.90)], startPoint: .top, endPoint: .bottom)).clipped()
                        VStack(spacing: 0) {
                            Text(p.name).font(.system(size: 14, weight: .heavy))
                            Text(p.note).font(.system(size: 10, weight: .medium)).opacity(0.7).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .padding(.vertical, 5).padding(.horizontal, 3).frame(maxWidth: .infinity)
                    }
                    .overlay { if on, busy { ZStack { Color.white.opacity(0.5); ProgressView() } } }
                }
                .buttonStyle(FlatButtonStyle(fill: on ? Flat.ink : Flat.card, fg: on ? .white : Flat.ink, radius: 16))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityElement(children: .ignore).accessibilityLabel("\(p.name)，\(p.note)").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    // MARK: 表情

    private var emotes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("点一下试试。打牌时按右上角的笑脸，也能做这些。").font(.system(size: 13)).foregroundStyle(Flat.sub)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(Emote.all) { e in
                    Button { scene.characters[seat].play(e, seconds: 2.8) } label: {
                        VStack(spacing: 1) { Text(e.icon).font(.system(size: 28)); Text(e.name).font(.system(size: 12, weight: .bold)) }.frame(maxWidth: .infinity, minHeight: 60)
                    }
                    .buttonStyle(FlatButtonStyle(radius: 14)).accessibilityLabel(e.name)
                }
            }
            Text("平时挂在脸上").font(.system(size: 16, weight: .heavy)).padding(.top, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                rest(nil, "自然")
                ForEach(Emote.resting) { e in rest(e.id, e.name) }
            }
            if look.persona.classic { Text("\(look.persona.name)是老模型，只会笑、苦着脸和张嘴。想要丰富的表情，换一位别的。").font(.system(size: 13)).foregroundStyle(Flat.sub) }
        }
    }
    private func rest(_ id: String?, _ name: String) -> some View {
        let on = look.rest == id
        return Button { look.rest = id; apply() } label: { Text(name).font(.system(size: 14, weight: .bold)).frame(maxWidth: .infinity, minHeight: 44) }
            .buttonStyle(FlatButtonStyle(fill: on ? Flat.ink : Flat.card, fg: on ? .white : Flat.ink, radius: 14)).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 捏脸

    @ViewBuilder private var face: some View {
        if look.persona.classic {
            VStack(spacing: 12) {
                Text("\(look.persona.name)的脸是固定的，捏不了。").font(.system(size: 16, weight: .bold))
                Button { side = look.persona.woman ? 1 : 2; tab = .who } label: { Text("去挑一位能捏的").font(.system(size: 15, weight: .bold)).padding(.horizontal, 24).frame(height: 46) }.buttonStyle(.flatInk)
            }
            .frame(maxWidth: .infinity).padding(.top, 40)
        } else {
            VStack(spacing: 6) {
                if seat == 0, FaceSwap.supports(look.persona) { own }
                ForEach(FaceShape.allCases) { f in
                    HStack(spacing: 10) {
                        Text(f.name).font(.system(size: 15, weight: .heavy)).frame(width: 40, alignment: .leading)
                        Text(f.ends.0).font(.system(size: 12)).foregroundStyle(Flat.sub)
                        Slider(value: $look.shape[f.rawValue], in: -1...1) { editing in if !editing { Cast.save(look, seat: seat) } }
                            .tint(Flat.ink).accessibilityLabel(f.name)
                        Text(f.ends.1).font(.system(size: 12)).foregroundStyle(Flat.sub)
                    }
                    .frame(height: 44)
                }
                HStack(spacing: 10) {
                    Button { withAnimation { for i in look.shape.indices { look.shape[i] = Float.random(in: -0.8...0.8) } }; apply() } label: { Label("随便捏", systemImage: "dice.fill").font(.system(size: 15, weight: .bold)).frame(maxWidth: .infinity, minHeight: 46) }.buttonStyle(.flatInk)
                    Button { withAnimation { for i in look.shape.indices { look.shape[i] = 0 } }; apply() } label: { Text("恢复原样").font(.system(size: 15, weight: .bold)).frame(maxWidth: .infinity, minHeight: 46) }.buttonStyle(.flat)
                }
                .padding(.top, 6)
            }
            .onChange(of: look.shape) { scene.characters[seat].apply(look) }
        }
    }
    private var own: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(look.selfie ? "现在用的是你的脸" : "换成我的脸").font(.system(size: 16, weight: .heavy))
                Text("只拍你本人。照片只在手机里处理，贴完就删。联机时朋友看到的是原来的脸。").font(.system(size: 12)).foregroundStyle(Flat.sub).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if look.selfie { Button { look.selfie = false; for i in look.shape.indices { look.shape[i] = 0 }; FaceSwap.forget(); apply() } label: { Text("删掉").font(.system(size: 15, weight: .bold)).frame(width: 60, height: 44) }.buttonStyle(FlatButtonStyle(fill: Flat.ink.opacity(0.07), radius: 22)) }
            Button { camera = true } label: { Group { if busy { ProgressView().tint(.white) } else { Text(look.selfie ? "重拍" : "拍照") } }.font(.system(size: 15, weight: .bold)).frame(width: 72, height: 44) }.buttonStyle(FlatButtonStyle(fill: Flat.blue, fg: .white, radius: 22)).disabled(busy)
        }
        .padding(14).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Flat.card)).padding(.bottom, 4)
    }

    // MARK: 动作

    private func sit(_ s: Int) { seat = s; look = Cast.look(s); aim() }
    private func aim() { scene.focusLounge(seat); scene.lounge?.facing = seat; scene.lounge?.near = tab != .who }
    private func apply() { Cast.save(look, seat: seat); let l = look, s = seat; Task { await scene.recast(s, l) } }
    private func choose(_ p: Persona) {
        guard p.id != look.who else { return }
        var l = Guise(who: p.id); l.rest = look.rest; l.shape = p.classic ? l.shape : look.persona.classic ? l.shape : look.shape
        l.selfie = seat == 0 && FaceSwap.has(p)
        look = l; busy = true
        Cast.save(l, seat: seat)
        SoundEngine.shared.applySettings()
        let s = seat
        Task { await scene.recast(s, l); if look.who == l.who { busy = false }; scene.characters[s].play(Emote.find("smile")!, seconds: 1.8) }
    }
    private func paste(_ photo: CGImage) {
        let p = look.persona
        busy = true
        Task {
            let r = await Task.detached(priority: .userInitiated) { Result { try FaceSwap.make(photo, for: p) } }.value
            busy = false
            switch r {
            case .success(let shape):
                guard look.who == p.id else { return }
                look.shape = shape; look.selfie = false
                await scene.recast(seat, look)                     // 先换回原脸再贴，重拍时才会刷新
                look.selfie = true; apply()
            case .failure(let e): trouble = (e as? FaceSwap.Trouble)?.text ?? "这张照片处理不了，再拍一张。"
            }
        }
    }
}

/// 前置相机，拍一张正脸。
struct SelfieView: View {
    var onDone: (CGImage?) -> Void
    @State private var cam = SelfieCamera()
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if cam.denied {
                VStack(spacing: 14) {
                    Text("没有相机权限").font(.system(size: 24, weight: .black))
                    Button { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } label: { Text("去设置里打开").font(.system(size: 16, weight: .bold)).padding(.horizontal, 24).frame(height: 48) }.buttonStyle(.flat)
                }
            } else {
                SelfiePreview(session: cam.session, device: cam.device).ignoresSafeArea()
                Ellipse().strokeBorder(.white.opacity(0.9), style: StrokeStyle(lineWidth: 3, dash: [10, 8])).aspectRatio(0.74, contentMode: .fit).padding(.vertical, 34).allowsHitTesting(false)
                VStack { Text("脸放进圈里，正对镜头，别笑，头发撩开").font(.system(size: 15, weight: .bold)).padding(.horizontal, 16).padding(.vertical, 8).background(Capsule().fill(.black.opacity(0.5))); Spacer() }.padding(.top, 14)
                Button { Task { onDone(await cam.shoot()) } } label: { Circle().fill(.white).frame(width: 70, height: 70).padding(6).overlay(Circle().strokeBorder(.white, lineWidth: 3)) }
                    .buttonStyle(.plain).disabled(!cam.ready).opacity(cam.ready ? 1 : 0.4).accessibilityLabel("拍照")
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 34)
            }
            Button { onDone(nil) } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .heavy)).frame(width: 50, height: 50) }
                .buttonStyle(GlassButtonStyle(radius: 25)).accessibilityLabel("取消")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16)
        }
        .foregroundStyle(.white).statusBarHidden()
        .task { await cam.start() }
        .onDisappear { cam.stop() }
    }
}

@MainActor @Observable
final class SelfieCamera: NSObject, AVCapturePhotoCaptureDelegate {
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let out = AVCapturePhotoOutput()
    private(set) var device: AVCaptureDevice?
    private(set) var ready = false
    private(set) var denied = false
    @ObservationIgnored private var turn: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var waiting: CheckedContinuation<CGImage?, Never>?

    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else { denied = true; return }
        guard let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front), let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i), session.canAddOutput(out) else { denied = true; return }
        session.beginConfiguration(); session.sessionPreset = .photo; session.addInput(i); session.addOutput(out); session.commitConfiguration()
        device = d; turn = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: nil)
        let s = session
        await Task.detached { s.startRunning() }.value
        ready = true
    }
    func stop() { let s = session; Task.detached { s.stopRunning() }; waiting?.resume(returning: nil); waiting = nil }
    func shoot() async -> CGImage? {
        guard ready, waiting == nil else { return nil }
        if let c = out.connection(with: .video), let a = turn?.videoRotationAngleForHorizonLevelCapture, c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
        return await withCheckedContinuation { waiting = $0; out.capturePhoto(with: AVCapturePhotoSettings(), delegate: self) }
    }
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let img = photo.fileDataRepresentation().flatMap(UIImage.init(data:)).flatMap(Self.upright)
        Task { @MainActor in waiting?.resume(returning: img); waiting = nil }
    }
    /// 转正、缩到 1600 以内。
    nonisolated private static func upright(_ i: UIImage) -> CGImage? {
        let k = min(1, 1600 / max(i.size.width, i.size.height)), s = CGSize(width: i.size.width * k, height: i.size.height * k)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: s, format: f).image { _ in i.draw(in: CGRect(origin: .zero, size: s)) }.cgImage
    }
}

private struct SelfiePreview: UIViewRepresentable {
    let session: AVCaptureSession
    let device: AVCaptureDevice?
    final class Box: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var turn: AVCaptureDevice.RotationCoordinator?
        override func layoutSubviews() { super.layoutSubviews(); level() }
        func level() { if let a = turn?.videoRotationAngleForHorizonLevelPreview, let c = preview.connection, c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a } }
    }
    func makeUIView(context: Context) -> Box { let b = Box(); b.preview.session = session; b.preview.videoGravity = .resizeAspectFill; return b }
    func updateUIView(_ b: Box, context: Context) {
        if b.turn == nil, let device { b.turn = .init(device: device, previewLayer: b.preview) }
        b.level()
    }
}
