import AppKit
// Draws the app icon: a dark rounded square with the bars of a quiet voice.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (pt, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let n = CGFloat(pt * scale)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(n), pixelsHigh: Int(n), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let box = CGRect(x: n * 0.1, y: n * 0.1, width: n * 0.8, height: n * 0.8)
    NSGradient(starting: NSColor(red: 0.17, green: 0.19, blue: 0.25, alpha: 1), ending: NSColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1))!
        .draw(in: NSBezierPath(roundedRect: box, xRadius: n * 0.18, yRadius: n * 0.18), angle: -90)
    let heights: [CGFloat] = [0.10, 0.22, 0.14, 0.40, 0.26, 0.17, 0.08], w = n * 0.044, gap = n * 0.036
    var x = n / 2 - (CGFloat(heights.count) * w + CGFloat(heights.count - 1) * gap) / 2
    for (i, h) in heights.enumerated() {
        NSColor(white: 1, alpha: 1 - abs(CGFloat(i) - 3) * 0.17).setFill()
        NSBezierPath(roundedRect: CGRect(x: x, y: n / 2 - n * h / 2, width: w, height: n * h), xRadius: w / 2, yRadius: w / 2).fill()
        x += w + gap
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
}
