import AppKit

enum IconStyle: String, CaseIterable {
    case standard, dark, tinted, clear

    var title: String {
        switch self {
        case .standard: return "Default"
        case .dark: return "Dark"
        case .tinted: return "Tinted"
        case .clear: return "Clear"
        }
    }
}

enum AppIconArt {
    static func image(_ style: IconStyle, size: CGFloat = 512) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            draw(style, in: rect)
            return true
        }
    }

    static func draw(_ style: IconStyle, in rect: CGRect) {
        let s = rect.width
        let inset = s * 0.06
        let body = rect.insetBy(dx: inset, dy: inset)
        let shape = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)

        let top: NSColor, bottom: NSColor, petalLight: NSColor, petalDark: NSColor, center: NSColor
        switch style {
        case .standard:
            top = NSColor(red: 0.42, green: 0.19, blue: 0.36, alpha: 1); bottom = NSColor(red: 0.2, green: 0.08, blue: 0.2, alpha: 1)
            petalLight = NSColor(red: 1, green: 0.88, blue: 0.93, alpha: 1); petalDark = NSColor(red: 0.97, green: 0.62, blue: 0.76, alpha: 1)
            center = NSColor(red: 0.93, green: 0.74, blue: 0.29, alpha: 1)
        case .dark:
            top = NSColor(red: 0.1, green: 0.08, blue: 0.13, alpha: 1); bottom = NSColor(red: 0.03, green: 0.02, blue: 0.05, alpha: 1)
            petalLight = NSColor(red: 0.95, green: 0.7, blue: 0.8, alpha: 1); petalDark = NSColor(red: 0.8, green: 0.45, blue: 0.62, alpha: 1)
            center = NSColor(red: 0.85, green: 0.68, blue: 0.3, alpha: 1)
        case .tinted:
            top = NSColor(white: 0.46, alpha: 1); bottom = NSColor(white: 0.22, alpha: 1)
            petalLight = NSColor(white: 0.98, alpha: 1); petalDark = NSColor(white: 0.78, alpha: 1)
            center = NSColor(white: 0.9, alpha: 1)
        case .clear:
            top = NSColor(white: 1, alpha: 0.22); bottom = NSColor(white: 1, alpha: 0.06)
            petalLight = NSColor(white: 1, alpha: 0.92); petalDark = NSColor(white: 1, alpha: 0.55)
            center = NSColor(white: 1, alpha: 0.95)
        }

        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        NSGradient(starting: top, ending: bottom)?.draw(in: body, angle: -90)
        NSGraphicsContext.restoreGraphicsState()
        if style == .clear {
            NSColor(white: 1, alpha: 0.45).setStroke()
            shape.lineWidth = s * 0.012
            shape.stroke()
        }

        let c = CGPoint(x: rect.midX, y: rect.midY)
        let petalLength = body.width * 0.3
        for i in 0..<5 {
            let angle = CGFloat(i) * 2 * .pi / 5 + .pi / 2
            let transform = NSAffineTransform()
            transform.translateX(by: c.x, yBy: c.y)
            transform.rotate(byRadians: angle - .pi / 2)
            let petal = NSBezierPath()
            petal.move(to: .zero)
            petal.curve(to: CGPoint(x: 0, y: petalLength * 1.15), controlPoint1: CGPoint(x: -petalLength * 0.85, y: petalLength * 0.35), controlPoint2: CGPoint(x: -petalLength * 0.62, y: petalLength * 1.15))
            petal.curve(to: .zero, controlPoint1: CGPoint(x: petalLength * 0.62, y: petalLength * 1.15), controlPoint2: CGPoint(x: petalLength * 0.85, y: petalLength * 0.35))
            petal.close()
            petal.transform(using: transform as AffineTransform)
            NSGraphicsContext.saveGraphicsState()
            petal.addClip()
            NSGradient(starting: petalDark, ending: petalLight)?.draw(in: petal.bounds, angle: 90 + (angle - .pi / 2) * 180 / .pi)
            NSGraphicsContext.restoreGraphicsState()
        }
        center.setFill()
        let dot = body.width * 0.05
        NSBezierPath(ovalIn: CGRect(x: c.x - dot, y: c.y - dot, width: dot * 2, height: dot * 2)).fill()
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4
            let r = body.width * 0.1
            let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            let d = body.width * 0.011
            NSBezierPath(ovalIn: CGRect(x: p.x - d, y: p.y - d, width: d * 2, height: d * 2)).fill()
        }
    }

    static func writePNGs(to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for size in [16, 32, 64, 128, 256, 512, 1024] {
            let img = image(.standard, size: CGFloat(size))
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = NSSize(width: size, height: size)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            img.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
            NSGraphicsContext.restoreGraphicsState()
            try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("icon_\(size).png"))
        }
    }
}

func applyIconStyle() {
    let style = Prefs.iconStyle
    NSApp.applicationIconImage = style == .standard ? nil : AppIconArt.image(style, size: 512)
}
