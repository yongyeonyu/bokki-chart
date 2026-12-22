import Foundation

/// A creative prior, not an inverse camera model. Work in encoded Rec.709
/// luma and two color-difference axes. No angular seam at red.
struct PhotoHueGrade {
    private struct Sample {
        let y: Double
        let u: Double
        let v: Double
        let radius: Double

        init(_ rgb: Vec3) {
            y = PhotoLookChart.luma(rgb)
            let cb = (rgb.z - y) / 1.8556
            let cr = (rgb.x - y) / 1.5748
            radius = hypot(cb, cr)
            u = cb / max(radius, 0.000001)
            v = cr / max(radius, 0.000001)
        }
    }

    private let samples: [Sample]
    private let amount: Double
    private let vibrance: Double

    init(colors: [Vec3], amount: Double) {
        samples = colors.map(Sample.init).filter { $0.radius > 0.025 }
        self.amount = min(1, max(0, amount))
        let mean = samples.reduce(0.0) { $0 + $1.radius } / Double(colors.count)
        vibrance = min(1.10, 0.54 + mean * 3.4)
    }

    func apply(_ rgb: Vec3, tone: Double, cast: Vec3) -> Vec3 {
        guard amount > 0 else { return rgb }
        let p = Sample(rgb)
        var weight = 0.0, turn = 0.0, color = 0.0, light = 0.0
        if p.radius > 0.000001 {
            for s in samples {
                let dot = max(0, p.u * s.u + p.v * s.v)
                let d2 = dot * dot
                let d4 = d2 * d2
                let dy = s.y - p.y
                let w = d4 * d2 * min(1, s.radius * 10) / (1 + 7 * dy * dy)
                weight += w
                turn += w * (p.u * s.v - p.v * s.u)
                color += w * s.radius
                light += w * dy
            }
        }
        // Weak or missing evidence fades to the global grade. Limit rotation
        // near the orange skin-tone axis without detecting people.
        let support = weight / (weight + 1.5)
        let inverse = 1 / max(weight, 0.000001)
        let presence = p.radius / (p.radius + 0.06)
        let skinAxis = max(0, -0.65 * p.u + 0.76 * p.v)
        let protect = 1 - 0.75 * pow(skinAxis, 16) * presence
        let angle = 0.65 * turn * inverse * support * protect * presence
        let target = min(1.25, 0.78 + color * inverse * 1.6)
        let gain = vibrance + (target - vibrance) * support * 0.8
        let radius = p.radius * gain
        let red = 1.5748 * radius * (p.v * cos(angle) + p.u * sin(angle))
        let blue = 1.8556 * radius * (p.u * cos(angle) - p.v * sin(angle))
        let green = -(red * 0.2126 + blue * 0.0722) / 0.7152
        let y = min(1, max(0, tone + 0.28 * light * inverse * support * presence * protect))
        let delta = Vec3(red, green, blue) + cast * (1 - presence * 0.72)
        // Compress chroma uniformly at the gamut edge instead of clipping channels.
        let upper = (1 - y) / max(0.000001, delta.max())
        let lower = y / max(0.000001, -delta.min())
        let mapped = Vec3(repeating: y) + delta * min(1, upper, lower)
        return (rgb + (mapped - rgb) * amount).clamped(lowerBound: .zero, upperBound: Vec3(repeating: 1))
    }
}
