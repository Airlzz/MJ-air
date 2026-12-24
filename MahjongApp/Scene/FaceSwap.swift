import RealityKit
import UIKit
import Vision

/// 把自拍贴到人物脸上。全程在本机：照片用完就丢，只留一张贴好的脸部贴图。
/// 人物那边的资料由 Tools/convert_people.py 准备：脸部三角形在正面图里的位置（.face）、正面图上的五官点（.marks）。
enum FaceSwap {
    enum Trouble: Error { case noFace, many, small, turned, noData
        var text: String {
            switch self {
            case .noFace: return "没找到脸。光线亮一点，正对镜头再拍一张。"
            case .many: return "画面里有好几张脸，只留你一个人。"
            case .small: return "脸太小了，靠近一点。"
            case .turned: return "脸没正对镜头，转正了再拍。"
            case .noData: return "这位人物换不了脸，挑一位别的。"
            }
        }
    }
    private static var folder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("face", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func supports(_ p: Persona) -> Bool { Persona.url(p.file, "face") != nil && Persona.url(p.file, "marks") != nil }
    private static func file(_ p: Persona) -> URL { folder.appendingPathComponent(p.id + ".jpg") }
    static func has(_ p: Persona) -> Bool { FileManager.default.fileExists(atPath: file(p).path) }
    static func forget() { try? FileManager.default.removeItem(at: folder) }

    @MainActor static func texture(for p: Persona) async -> TextureResource? {
        guard has(p) else { return nil }
        return try? await TextureResource(contentsOf: file(p), options: .init(semantic: .color))
    }

    // MARK: 五官

    /// 76 个五官点，外加两只眼睛的中心。图片坐标 0…1，左上角是原点。
    static func marks(_ cg: CGImage, strict: Bool = true) throws -> [SIMD2<Float>] {
        let r = VNDetectFaceLandmarksRequest()
        r.revision = VNDetectFaceLandmarksRequestRevision3
        r.constellation = .constellation76Points
        #if targetEnvironment(simulator)       // 模拟器找的五官不准，测试时用 Tools/face_marks.swift 找好的
        if let f = ProcessInfo.processInfo.environment["MJ_MARKS"], let d = try? Data(contentsOf: URL(fileURLWithPath: f)), let m = try? JSONDecoder().decode([SIMD2<Float>].self, from: d) { return m }
        #endif
        try VNImageRequestHandler(cgImage: cg).perform([r])
        let faces = (r.results ?? []).sorted { $0.boundingBox.width > $1.boundingBox.width }
        guard let f = faces.first, let m = f.landmarks, let l = m.allPoints, l.pointCount == 76, let le = m.leftEye, let re = m.rightEye else { throw Trouble.noFace }
        if strict {
            if faces.count > 1, faces[1].boundingBox.width > f.boundingBox.width * 0.5 { throw Trouble.many }
            if f.boundingBox.width * CGFloat(cg.width) < 180 { throw Trouble.small }
            if abs(f.yaw?.floatValue ?? 0) > 0.35 { throw Trouble.turned }
        }
        let b = f.boundingBox
        let p = l.normalizedPoints + [le, re].map { e in e.normalizedPoints.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / CGFloat(e.pointCount), y: $0.y + $1.y / CGFloat(e.pointCount)) } }
        // 找得离谱就别贴：两眼该隔开一段，嘴在眼睛下面
        let eyeGap = p[77].x - p[76].x, lips = p[26...45].map(\.y).reduce(0, +) / 20
        guard eyeGap > 0.25, eyeGap < 0.75, lips < min(p[76].y, p[77].y) - 0.2 else { throw Trouble.noFace }
        return p.map { SIMD2(Float(b.minX + $0.x * b.width), Float(1 - (b.minY + $0.y * b.height))) }
    }

    // MARK: 贴

    /// 返回按你的脸型估出来的捏脸数值。
    static func make(_ photo: CGImage, for p: Persona) throws -> [Float] {
        guard let fu = Persona.url(p.file, "face"), let mu = Persona.url(p.file, "marks"), let fd = try? Data(contentsOf: fu), let md = try? Data(contentsOf: mu),
              let marks = try? JSONDecoder().decode([SIMD2<Float>].self, from: md), let base = skin(p), var tex = Bitmap(base) else { throw Trouble.noData }
        guard let img = Bitmap(photo) else { throw Trouble.noFace }
        let aspect = Float(photo.width) / Float(photo.height)
        let mine = try Self.marks(photo).map { SIMD2($0.x * aspect, $0.y) }            // 统一成方格，算形变才不会歪
        guard mine.count == marks.count else { throw Trouble.noFace }
        let warp = Warp(from: marks, to: mine)
        let n = fd.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
        guard fd.count >= 4 + n * 60 else { throw Trouble.noData }
        let v: [Float] = fd.withUnsafeBytes { b in (0..<n * 15).map { b.loadUnaligned(fromByteOffset: 4 + $0 * 4, as: Float.self) } }
        struct Corner { var uv, at: SIMD2<Float>; var w: Float }
        let corners = (0..<n * 3).map { i -> Corner in
            let k = i * 5, q = warp.map(SIMD2(v[k + 2], v[k + 3]))
            return Corner(uv: SIMD2(v[k] - floor(v[k]), 1 - (v[k + 1] - floor(v[k + 1]))), at: SIMD2(q.x / aspect, q.y), w: v[k + 4])
        }
        let W = Float(tex.w), H = Float(tex.h)
        func each(_ body: (_ x: Int, _ y: Int, _ at: SIMD2<Float>, _ w: Float) -> Void) {
            for t in 0..<n {
                let c = [corners[t * 3], corners[t * 3 + 1], corners[t * 3 + 2]], a = c[0].uv * [W, H], b = c[1].uv * [W, H], d = c[2].uv * [W, H]
                let area = (b.x - a.x) * (d.y - a.y) - (d.x - a.x) * (b.y - a.y)
                guard abs(area) > 1e-3 else { continue }
                let lo = simd_min(simd_min(a, b), d), hi = simd_max(simd_max(a, b), d)
                guard hi.x - lo.x < W * 0.5, hi.y - lo.y < H * 0.5 else { continue }
                let x0 = max(0, Int(lo.x)), x1 = min(tex.w - 1, Int(hi.x) + 1), y0 = max(0, Int(lo.y)), y1 = min(tex.h - 1, Int(hi.y) + 1)
                guard x0 <= x1, y0 <= y1 else { continue }
                for y in y0...y1 { for x in x0...x1 {
                    let q = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
                    let u = ((b.x - q.x) * (d.y - q.y) - (d.x - q.x) * (b.y - q.y)) / area, s = ((d.x - q.x) * (a.y - q.y) - (a.x - q.x) * (d.y - q.y)) / area, r = 1 - u - s
                    guard u >= 0, s >= 0, r >= 0 else { continue }
                    let p1 = c[0].at * u, p2 = c[1].at * s, p3 = c[2].at * r
                    let w1 = c[0].w * u + c[1].w * s, w2 = c[2].w * r
                    body(x, y, p1 + p2 + p3, w1 + w2)
                } }
            }
        }
        // 先量两边的平均肤色，让脸和脖子、手接得上
        var a = SIMD3<Float>(), b = SIMD3<Float>(), sum: Float = 0
        each { x, y, at, w in guard w > 0.9, (x + y) % 3 == 0, let c = img.sample(at) else { return }; a += tex[x, y]; b += c; sum += 1 }
        guard sum > 500 else { throw Trouble.noFace }
        let gain = simd_clamp((a / sum) / simd_max(b / sum, SIMD3(repeating: 0.02)), SIMD3(repeating: 0.45), SIMD3(repeating: 2.2))
        let old = tex
        each { x, y, at, w in
            guard w > 0, let c = img.sample(at) else { return }
            let k = w * w * (3 - 2 * w)
            tex[x, y] = old[x, y] * (1 - k) + simd_clamp(c * gain, .zero, .one) * k
        }
        guard let out = tex.image, let jpg = UIImage(cgImage: out).jpegData(compressionQuality: 0.9) else { throw Trouble.noData }
        try jpg.write(to: file(p), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return shape(mine, marks)
    }

    /// 你的五官比例跟人物原来的差多少，换成滑杆。都以瞳距当尺子。
    private static func shape(_ me: [SIMD2<Float>], _ him: [SIMD2<Float>]) -> [Float] {
        func box(_ p: [SIMD2<Float>]) -> (w: Float, low: Float) {
            let e = eyes(p), d = simd_length(e.0 - e.1), mid = (e.0 + e.1) / 2, up = simd_normalize(SIMD2(-(e.1 - e.0).y, (e.1 - e.0).x))
            let across = simd_normalize(e.1 - e.0)
            let xs = p.map { simd_dot($0 - mid, across) / d }, ys = p.map { abs(simd_dot($0 - mid, up)) / d }
            return (xs.max()! - xs.min()!, ys.max()!)
        }
        let a = box(me), b = box(him)
        var s = [Float](repeating: 0, count: FaceShape.allCases.count)
        s[FaceShape.face.rawValue] = max(-0.8, min(0.8, (a.w / b.w - 1) / 0.13))
        s[FaceShape.chin.rawValue] = max(-0.8, min(0.8, (a.low - b.low) / 0.26))
        return s
    }
    /// 最后两个点是两眼中心。
    private static func eyes(_ p: [SIMD2<Float>]) -> (SIMD2<Float>, SIMD2<Float>) {
        let a = p[p.count - 2], b = p[p.count - 1]
        return a.x < b.x ? (a, b) : (b, a)
    }

    /// 人物原来的脸部贴图：usdz 就是没压缩的 zip，直接从里面取。
    private static func skin(_ p: Persona) -> CGImage? {
        guard let u = Persona.url(p.file, "usdz"), let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { return nil }
        var i = 0
        func u16(_ o: Int) -> Int { Int(d[o]) | Int(d[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        while i + 30 < d.count, u32(i) == 0x04034b50 {
            let size = u32(i + 18), nl = u16(i + 26), el = u16(i + 28), start = i + 30 + nl + el
            guard start + size <= d.count else { return nil }
            if String(decoding: d[(i + 30)..<(i + 30 + nl)], as: UTF8.self).hasSuffix("_face.jpg") { return UIImage(data: d.subdata(in: start..<(start + size)))?.cgImage }
            i = start + size
        }
        return nil
    }

    // MARK: 工具

    /// 薄板样条：五官点一一对上，中间平滑过渡。
    private struct Warp {
        let p: [SIMD2<Double>], wx: [Double], wy: [Double]
        init(from a: [SIMD2<Float>], to b: [SIMD2<Float>]) {
            let n = a.count, m = n + 3
            p = a.map { SIMD2<Double>($0) }
            var A = [[Double]](repeating: [Double](repeating: 0, count: m + 2), count: m)
            for i in 0..<n {
                for j in 0..<n { A[i][j] = Self.u(simd_length(p[i] - p[j])) }
                A[i][i] += 0.002                                             // 松一点，个别点找偏了也不会扭
                A[i][n] = 1; A[i][n + 1] = p[i].x; A[i][n + 2] = p[i].y
                A[n][i] = 1; A[n + 1][i] = p[i].x; A[n + 2][i] = p[i].y
                A[i][m] = Double(b[i].x); A[i][m + 1] = Double(b[i].y)
            }
            for c in 0..<m {
                let k = (c..<m).max { abs(A[$0][c]) < abs(A[$1][c]) }!
                A.swapAt(c, k)
                guard abs(A[c][c]) > 1e-12 else { continue }
                for r in 0..<m where r != c { let f = A[r][c] / A[c][c]; if f != 0 { for q in c..<(m + 2) { A[r][q] -= f * A[c][q] } } }
            }
            wx = (0..<m).map { A[$0][m] / A[$0][$0] }; wy = (0..<m).map { A[$0][m + 1] / A[$0][$0] }
        }
        private static func u(_ r: Double) -> Double { r < 1e-9 ? 0 : r * r * log(r) }
        func map(_ q: SIMD2<Float>) -> SIMD2<Float> {
            let q = SIMD2<Double>(q), n = p.count
            var x = wx[n] + wx[n + 1] * q.x + wx[n + 2] * q.y, y = wy[n] + wy[n + 1] * q.x + wy[n + 2] * q.y
            for i in 0..<n { let k = Self.u(simd_length(q - p[i])); x += wx[i] * k; y += wy[i] * k }
            return SIMD2(Float(x), Float(y))
        }
    }
    private struct Bitmap {
        let w, h: Int
        var px: [UInt8]
        init?(_ c: CGImage) {
            w = c.width; h = c.height; px = [UInt8](repeating: 255, count: c.width * c.height * 4)
            let (w, h) = (w, h)
            guard w > 0, px.withUnsafeMutableBytes({ b -> Bool in
                guard let g = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
                g.draw(c, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
            }) else { return nil }
        }
        subscript(x: Int, y: Int) -> SIMD3<Float> {
            get { let i = (y * w + x) * 4; return SIMD3(Float(px[i]), Float(px[i + 1]), Float(px[i + 2])) / 255 }
            set { let i = (y * w + x) * 4, v = newValue * 255; px[i] = UInt8(max(0, min(255, v.x))); px[i + 1] = UInt8(max(0, min(255, v.y))); px[i + 2] = UInt8(max(0, min(255, v.z))) }
        }
        func sample(_ q: SIMD2<Float>) -> SIMD3<Float>? {
            let x = q.x * Float(w) - 0.5, y = q.y * Float(h) - 0.5
            guard x >= 0, y >= 0, x < Float(w - 1), y < Float(h - 1) else { return nil }
            let i = Int(x), j = Int(y), fx = x - Float(i), fy = y - Float(j)
            let a = self[i, j] * (1 - fx) + self[i + 1, j] * fx, b = self[i, j + 1] * (1 - fx) + self[i + 1, j + 1] * fx
            return a * (1 - fy) + b * fy
        }
        var image: CGImage? {
            var c = px
            return c.withUnsafeMutableBytes { b in
                CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
            }
        }
    }
}
