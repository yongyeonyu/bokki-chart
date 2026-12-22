import SwiftUI

enum PhotoLookFormat: String, Codable, CaseIterable, Identifiable {
    case one, classic, legacy
    var id: Self { self }
    var title: String {
        switch self {
        case .one: "BOKKI ONE CHART"
        case .classic: "Classic 24"
        case .legacy: tr("사진 색상표")
        }
    }
    static let creationFormats: [Self] = [.one, .classic]
}

enum PhotoLookChart {
    static func make(palette: PatchChart, format: PhotoLookFormat, areaSamples: [Vec3]? = nil, amount: Double = 1) -> PatchChart {
        var extracted = palette
        extracted.photoLookFormat = .legacy
        extracted.photoSamples = areaSamples
        extracted.photoLookVersion = areaSamples == nil ? nil : 3
        extracted.photoLookAmount = areaSamples == nil ? nil : amount
        guard format != .legacy, let look = PhotoLookLUT(chart: extracted) else { return palette }
        let samples = areaSamples ?? palette.patches.map { $0.spec.encoded(in: .rec709) }
        let patches = referenceColors(format).enumerated().map { index, color in
            Patch(name: String(index + 1), spec: .encoded(look.look(color), space: .rec709))
        }
        return PatchChart(id: "custom_\(UUID().uuidString)", title: palette.title,
                          subtitle: format.title + " · PHOTO LOOK",
                          rows: format == .one ? 1 : 4, columns: format == .one ? 37 : 6,
                          patches: patches, source: "photoPaletteSuggestion",
                          photoLookFormat: format, photoSamples: samples, photoLookVersion: extracted.photoLookVersion,
                          photoLookAmount: extracted.photoLookAmount)
    }

    static func before(_ chart: PatchChart) -> PatchChart {
        guard let format = chart.photoLookFormat, format != .legacy else { return chart }
        var reference = chart
        reference.patches = referenceColors(format).enumerated().map {
            Patch(name: String($0.offset + 1), spec: .encoded($0.element, space: .rec709))
        }
        return reference
    }

    static func referenceColors(_ format: PhotoLookFormat) -> [Vec3] {
        if format == .one {
            return OC06Calibration.targets.map { rgb in
                Vec3(ColorMath.encodeRec709(rgb.x), ColorMath.encodeRec709(rgb.y), ColorMath.encodeRec709(rgb.z))
            }
        }
        return ChartCatalog.cc24.patches.map { $0.spec.encoded(in: .rec709).clamped(lowerBound: .zero, upperBound: Vec3(repeating: 1)) }
    }

    static func luma(_ rgb: Vec3) -> Double {
        rgb.x * 0.2126 + rgb.y * 0.7152 + rgb.z * 0.0722
    }

    static func aspect(_ chart: PatchChart) -> CGFloat {
        chart.photoLookFormat == .one ? 16/9 : 3/2
    }

    /// Shared export/display renderer. No official OC-06 corner windows, gray
    /// reference labels or model number are drawn in a photographic look.
    @MainActor
    static func draw(_ chart: PatchChart, rect: CGRect, context: CGContext) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func fill(_ color: Vec3) {
            context.setFillColor(CGColor(colorSpace: space, components: [color.x, color.y, color.z, 1])!)
        }
        func patch(_ index: Int) {
            guard chart.patches.indices.contains(index) else { fill(.zero); return }
            // The renderer walks from outside in, the reference is in reading order.
            var slot = index
            if (chart.photoSamples != nil || chart.storedCube != nil) && chart.photoLookFormat == .one {
                if index >= 32 { slot = 68 - index }
                else {
                    let quadrant = index / 8
                    let row = (index % 8) / 4
                    let column = index % 4
                    slot = quadrant * 8 + (quadrant < 2 ? 1 - row : row) * 4
                        + (quadrant % 2 == 0 ? column : 3 - column)
                }
            }
            fill(chart.patches[slot].spec.encoded(in: .sRGB))
        }
        let height = CGFloat(1080), width = height * aspect(chart)
        let scale = min(rect.width / width, rect.height / height)
        context.saveGState()
        context.translateBy(x: rect.midX - width * scale / 2, y: rect.midY - height * scale / 2)
        context.scaleBy(x: scale, y: scale)
        fill(.zero)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if chart.photoLookFormat == .one, chart.patches.count == 37 {
            // Four curved panes use the OC-06 shape with its recognition markers omitted.
            for (index, quadrant) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)].enumerated() {
                context.saveGState()
                context.translateBy(x: 960, y: 540)
                context.scaleBy(x: quadrant.0, y: quadrant.1)
                let boundary = CGPath(roundedRect: CGRect(x: 17, y: 17, width: 853, height: 408),
                                      cornerWidth: 50, cornerHeight: 50, transform: nil)
                context.addPath(boundary)
                context.clip()
                for row in 0..<2 {
                    context.saveGState()
                    context.clip(to: CGRect(x: 0, y: row == 0 ? 0 : 228, width: 900, height: row == 0 ? 214 : 230))
                    let start = index * 8 + row * 4
                    patch(start)
                    context.fill(CGRect(x: 0, y: 0, width: 900, height: 450))
                    for (step, divider) in [664.0, 469.0, 274.0].enumerated() {
                        for gap in [14.0, 0.0] {
                            let a = divider + gap
                            if gap > 0 { fill(.zero) } else { patch(start + step + 1) }
                            context.move(to: .zero)
                            context.addLine(to: CGPoint(x: a - 40, y: 0))
                            context.addCurve(to: CGPoint(x: a + 40, y: 450),
                                             control1: CGPoint(x: a - 35, y: 230), control2: CGPoint(x: a + 35, y: 195))
                            context.addLine(to: CGPoint(x: 0, y: 450))
                            context.closePath()
                            context.fillPath()
                        }
                    }
                    context.restoreGState()
                }
                context.restoreGState()
            }
            for (index, radius) in [160.0, 130.0, 100.0, 70.0, 40.0].enumerated() {
                patch(32 + index)
                context.fillEllipse(in: CGRect(x: 960 - radius, y: 540 - radius, width: radius * 2, height: radius * 2))
            }
        } else {
            let columns = chart.columns, rows = chart.rows
            let cellWidth = (width - 140) / CGFloat(columns)
            let cellHeight = 840 / CGFloat(rows)
            for index in chart.patches.indices {
                let row = index / columns, col = index % columns
                patch(index)
                context.fill(CGRect(x: 70 + CGFloat(col) * cellWidth + 8,
                                    y: 110 + CGFloat(row) * cellHeight + 8,
                                    width: cellWidth - 16, height: cellHeight - 16))
            }
        }
        UIGraphicsPushContext(context)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: 40), .foregroundColor: UIColor.white
        ]
        ("BOKKI Chart · PHOTO LOOK" as NSString).draw(at: CGPoint(x: 64, y: 22), withAttributes: attributes)
        ("CREATIVE PALETTE  /  NO CALIBRATION" as NSString).draw(at: CGPoint(x: 64, y: 1001), withAttributes: attributes)
        UIGraphicsPopContext()
        context.restoreGState()
    }
}

struct PhotoLookPreview: View {
    let chart: PatchChart
    var body: some View {
        Canvas { graphics, size in
            graphics.withCGContext { context in
                PhotoLookChart.draw(chart, rect: CGRect(origin: .zero, size: size), context: context)
            }
        }.aspectRatio(PhotoLookChart.aspect(chart), contentMode: .fit)
        .accessibilityLabel("\(chart.title) · PHOTO LOOK")
    }
}
