import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
guard let original = NSImage(contentsOf: root.appendingPathComponent("Resources/FastTranslate.png")) else {
    fatalError("Missing FastTranslate.png / 找不到品牌图标")
}

func png(_ pixels: Int, insetRatio: CGFloat, rounded: Bool = true) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    g.imageInterpolation = .high
    let side = CGFloat(pixels)
    let box = NSRect(x: 0, y: 0, width: side, height: side)
    g.cgContext.clear(box)
    let rect = box.insetBy(dx: side * insetRatio, dy: side * insetRatio)
    if rounded {
        let radius = 0.229 * rect.width
        let mask = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        if insetRatio > 0 {
            NSGraphicsContext.saveGraphicsState()
            g.cgContext.setShadow(offset: CGSize(width: 0, height: -0.012 * side), blur: side * 0.03,
                                  color: NSColor.black.withAlphaComponent(0.24).cgColor)
            NSColor.systemBlue.setFill()
            mask.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        mask.addClip()
    }
    original.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    g.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

func write(_ data: Data, to path: String) throws {
    let url = root.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: iconset) }
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try png(base * scale, insetRatio: 0.09).write(to: iconset.appendingPathComponent(name))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try tool.run()
tool.waitUntilExit()
precondition(tool.terminationStatus == 0, "iconutil failed")

if CommandLine.arguments.contains("--all") {
    // A PNG-backed ICO keeps detail at tray and taskbar sizes. / 使用多尺寸 PNG 封装的 ICO，兼顾托盘与任务栏。
    let sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    var directory = Data([0, 0, 1, 0, UInt8(sizes.count), 0])
    var images = Data()
    func little(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).littleEndian) { Data($0) } }
    for size in sizes {
        let image = png(size, insetRatio: 0)
        let side = UInt8(truncatingIfNeeded: size)
        directory.append(contentsOf: [side, side, 0, 0, 1, 0, 32, 0])
        directory.append(little(image.count))
        directory.append(little(6 + sizes.count * 16 + images.count))
        images.append(image)
    }
    let assets = "Windows/SelectionProbe/Assets/FastTranslate"
    try write(directory + images, to: assets + ".ico")
    try write(png(256, insetRatio: 0), to: assets + ".png")
    try write(png(512, insetRatio: 0, rounded: false), to: "Android/app/src/main/res/drawable-nodpi/ft_brand.png")
}
