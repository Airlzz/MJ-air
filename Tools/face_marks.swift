// 在人物正面照上找五官点：swift Tools/face_marks.swift <front 目录> <输出目录>  → p_<编号>.marks
import AppKit
import Vision
let a = CommandLine.arguments, src = URL(fileURLWithPath: a[1]), out = URL(fileURLWithPath: a[2])
for f in try FileManager.default.contentsOfDirectory(at: src, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "png" }).sorted(by: { $0.path < $1.path }) {
    let id = f.deletingPathExtension().lastPathComponent
    guard let im = NSImage(contentsOf: f)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let g = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let all = CGRect(x: 0, y: 0, width: im.width, height: im.height)
    g.setFillColor(gray: 0.55, alpha: 1); g.fill(all); g.draw(im, in: all)
    let r = VNDetectFaceLandmarksRequest(); r.revision = VNDetectFaceLandmarksRequestRevision3; r.constellation = .constellation76Points
    try VNImageRequestHandler(cgImage: g.makeImage()!).perform([r])
    guard let face = r.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }), let m = face.landmarks, let l = m.allPoints, l.pointCount == 76, let le = m.leftEye, let re = m.rightEye else { print(id, "没找到脸"); continue }
    let b = face.boundingBox, p = (l.normalizedPoints + [le, re].map { e in e.normalizedPoints.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / CGFloat(e.pointCount), y: $0.y + $1.y / CGFloat(e.pointCount)) } }).map { [Float(b.minX + $0.x * b.width), Float(1 - (b.minY + $0.y * b.height))] }
    try JSONEncoder().encode(p).write(to: out.appendingPathComponent("p_\(id).marks"))
    let e = p.suffix(2); print(id, "OK", "眼睛", e.map { $0.map { String(format: "%.3f", $0) } })
}
