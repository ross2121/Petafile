import SwiftUI
import PetalCore

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

struct SeasonBranch: View {
    var season: Season = Season.current(Date(), southernHemisphere: Prefs.southern)

    var title: LocalizedStringKey {
        switch season {
        case .spring: return "Spring: blossom on the branch"
        case .summer: return "Summer: green leaves on the branch"
        case .autumn: return "Autumn: falling leaves on the branch"
        case .winter: return "Winter: a bare branch with snow"
        }
    }

    var body: some View {
        Canvas { context, size in
            var rng = SeededRandom(state: 42)
            let w = size.width, h = size.height
            let start = CGPoint(x: -4, y: h * 0.78)
            let end = CGPoint(x: w * 0.96, y: h * 0.24)
            var trunk = Path()
            trunk.move(to: start)
            trunk.addCurve(to: end, control1: CGPoint(x: w * 0.3, y: h * 0.95), control2: CGPoint(x: w * 0.6, y: h * 0.1))
            context.stroke(trunk, with: .color(Color(red: 0.36, green: 0.25, blue: 0.2)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))

            var twigs: [CGPoint] = []
            let tips: [(Double, Double, Double)] = [(0.28, -0.9, 0.2), (0.45, 0.9, 0.22), (0.6, -0.8, 0.18), (0.75, 0.7, 0.2), (0.9, -0.7, 0.14)]
            for (t, dir, len) in tips {
                let p = trunkPoint(t, start: start, end: end, size: size)
                let tip = CGPoint(x: p.x + CGFloat(len) * w * 0.5, y: p.y + CGFloat(dir) * h * CGFloat(len) * 1.4)
                var twig = Path()
                twig.move(to: p)
                twig.addQuadCurve(to: tip, control: CGPoint(x: p.x + (tip.x - p.x) * 0.3, y: p.y + (tip.y - p.y) * 0.9))
                context.stroke(twig, with: .color(Color(red: 0.4, green: 0.28, blue: 0.22)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                twigs.append(tip)
                for k in 1...3 {
                    let f = CGFloat(k) / 3
                    twigs.append(CGPoint(x: p.x + (tip.x - p.x) * f, y: p.y + (tip.y - p.y) * f))
                }
            }
            twigs.append(end)
            decorate(&context, points: twigs, size: size, rng: &rng)
        }
        .frame(height: 96)
        .accessibilityElement()
        .accessibilityLabel(title)
    }

    func trunkPoint(_ t: Double, start: CGPoint, end: CGPoint, size: CGSize) -> CGPoint {
        let w = size.width, h = size.height
        let p1 = CGPoint(x: w * 0.3, y: h * 0.95), p2 = CGPoint(x: w * 0.6, y: h * 0.1)
        let u = 1 - t
        let x = u*u*u*Double(start.x) + 3*u*u*t*Double(p1.x) + 3*u*t*t*Double(p2.x) + t*t*t*Double(end.x)
        let y = u*u*u*Double(start.y) + 3*u*u*t*Double(p1.y) + 3*u*t*t*Double(p2.y) + t*t*t*Double(end.y)
        return CGPoint(x: x, y: y)
    }

    func decorate(_ context: inout GraphicsContext, points: [CGPoint], size: CGSize, rng: inout SeededRandom) {
        switch season {
        case .spring:
            for p in points {
                for _ in 0..<2 {
                    let c = CGPoint(x: p.x + CGFloat.random(in: -7...7, using: &rng), y: p.y + CGFloat.random(in: -7...7, using: &rng))
                    blossom(&context, at: c, radius: CGFloat.random(in: 3.5...5.5, using: &rng))
                }
            }
        case .summer:
            for p in points {
                for _ in 0..<3 {
                    let c = CGPoint(x: p.x + CGFloat.random(in: -8...8, using: &rng), y: p.y + CGFloat.random(in: -8...8, using: &rng))
                    leaf(context, at: c, angle: Double.random(in: 0..<360, using: &rng), color: Color(hue: Double.random(in: 0.25...0.36, using: &rng), saturation: 0.6, brightness: Double.random(in: 0.5...0.72, using: &rng)))
                }
            }
        case .autumn:
            for p in points {
                for _ in 0..<2 {
                    let c = CGPoint(x: p.x + CGFloat.random(in: -8...8, using: &rng), y: p.y + CGFloat.random(in: -8...8, using: &rng))
                    leaf(context, at: c, angle: Double.random(in: 0..<360, using: &rng), color: Color(hue: Double.random(in: 0.0...0.11, using: &rng), saturation: 0.78, brightness: 0.85))
                }
            }
            for _ in 0..<5 {
                let c = CGPoint(x: CGFloat.random(in: 10...size.width - 10, using: &rng), y: CGFloat.random(in: size.height * 0.7...size.height - 4, using: &rng))
                leaf(context, at: c, angle: Double.random(in: 0..<360, using: &rng), color: Color(hue: Double.random(in: 0.02...0.1, using: &rng), saturation: 0.7, brightness: 0.75).opacity(0.7))
            }
        case .winter:
            for p in points {
                let c = CGPoint(x: p.x, y: p.y - 3)
                context.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 2, width: 6, height: 4)), with: .color(.white.opacity(0.9)))
            }
            for _ in 0..<8 {
                let c = CGPoint(x: CGFloat.random(in: 4...size.width - 4, using: &rng), y: CGFloat.random(in: 4...size.height - 4, using: &rng))
                context.fill(Path(ellipseIn: CGRect(x: c.x, y: c.y, width: 2.4, height: 2.4)), with: .color(.white.opacity(0.55)))
            }
        }
    }

    func blossom(_ context: inout GraphicsContext, at c: CGPoint, radius r: CGFloat) {
        for i in 0..<5 {
            let a = Double(i) * 2 * .pi / 5 - .pi / 2
            let p = CGPoint(x: c.x + CGFloat(cos(a)) * r * 0.75, y: c.y + CGFloat(sin(a)) * r * 0.75)
            context.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.6, y: p.y - r * 0.6, width: r * 1.2, height: r * 1.2)), with: .color(Color(red: 1, green: 0.78, blue: 0.86)))
        }
        context.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.28, y: c.y - r * 0.28, width: r * 0.56, height: r * 0.56)), with: .color(Color(red: 0.93, green: 0.74, blue: 0.29)))
    }

    func leaf(_ context: GraphicsContext, at c: CGPoint, angle: Double, color: Color) {
        var ctx = context
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: .degrees(angle))
        ctx.fill(Path(ellipseIn: CGRect(x: -6, y: -2.6, width: 12, height: 5.2)), with: .color(color))
    }
}
