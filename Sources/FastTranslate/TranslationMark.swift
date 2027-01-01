import SwiftUI

struct TranslationMark: Shape {
    func path(in rect: CGRect) -> Path {
        // Two facing speech bubbles stay distinct at menu bar size. / 相向的气泡在菜单栏尺寸下仍可区分。
        var path = Path()
        for reversed in [false, true] {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: rect.minX + rect.width * (reversed ? 1 - x : x),
                        y: rect.minY + rect.height * (reversed ? 1 - y : y))
            }
            path.move(to: point(0.035, 0.505))
            path.addLine(to: point(0.15, 0.36))
            path.addCurve(to: point(0.36, 0.135), control1: point(0.15, 0.23), control2: point(0.24, 0.135))
            path.addLine(to: point(0.55, 0.135))
            path.addCurve(to: point(0.675, 0.39), control1: point(0.68, 0.135), control2: point(0.75, 0.285))
            path.addCurve(to: point(0.32, 0.50), control1: point(0.58, 0.285), control2: point(0.47, 0.36))
            path.addQuadCurve(to: point(0.15, 0.56), control: point(0.25, 0.56))
            path.addLine(to: point(0.15, 0.49))
            path.closeSubpath()
        }
        return path
    }

    static func menuImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(TranslationMark().path(in: rect).cgPath)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "FastTranslate"
        return image
    }
}
