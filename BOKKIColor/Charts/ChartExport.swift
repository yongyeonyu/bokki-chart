import SwiftUI
import ImageIO
import UniformTypeIdentifiers

enum ChartExportFormat: String, CaseIterable, Identifiable {
    case basic, high, pdf, values
    var id: Self { self }
    var requiresPurchase: Bool { self != .basic }
    var title: String {
        switch self {
        case .basic: tr("기본 PNG · sRGB · 8비트 · 무료")
        case .high: tr("고화질 PNG · sRGB · 8비트")
        case .pdf: tr("인쇄 PDF · sRGB")
        case .values: tr("색상 수치 JSON · 원본 색공간")
        }
    }
}

struct ChartPrintOptions {
    var a3 = false
    var landscape = true
    var marginMM = 10.0
    static let pointsPerMM = 72.0 / 25.4
    var page: CGRect {
        let dimensions = a3 ? CGSize(width: 297, height: 420) : CGSize(width: 210, height: 297)
        return CGRect(origin: .zero, size: CGSize(width: (landscape ? dimensions.height : dimensions.width) * Self.pointsPerMM,
                                                  height: (landscape ? dimensions.width : dimensions.height) * Self.pointsPerMM))
    }
    var printable: CGRect { page.insetBy(dx: marginMM * Self.pointsPerMM, dy: marginMM * Self.pointsPerMM) }
    var chartArea: CGRect { printable.insetBy(dx: 0, dy: 18) }
}

@MainActor
enum ChartExport {
    static let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

    static func aspect(_ item: ChartItem) -> CGFloat {
        guard item.id != "one", case let .patches(chart) = item.kind else { return 16 / 9 }
        if chart.isPhotoLook { return PhotoLookChart.aspect(chart) }
        if let size = chart.cardSize { return size[0] / size[1] }
        return (Double(chart.columns) * chart.patchAspect + Double(chart.columns - 1) * chart.physicalGap + 2 * chart.physicalBorder)
            / (Double(chart.rows) + Double(chart.rows - 1) * chart.physicalGap + 2 * chart.physicalBorder)
    }

    static func size(_ item: ChartItem, longSide: CGFloat) -> CGSize {
        let ratio = aspect(item)
        return ratio >= 1 ? CGSize(width: longSide, height: max(1, (longSide / ratio).rounded()))
            : CGSize(width: max(1, (longSide * ratio).rounded()), height: longSide)
    }

    static func fit(_ item: ChartItem, in rect: CGRect) -> CGRect {
        let ratio = aspect(item)
        // Anchor the limiting edge exactly, including fractional PDF margins.
        let w = min(rect.width, rect.height * ratio)
        let h = min(rect.height, rect.width / ratio)
        return CGRect(x: rect.minX + (rect.width - w) / 2,
                      y: rect.minY + (rect.height - h) / 2, width: w, height: h)
    }

    static func vectorPage() throws -> CGPDFPage {
        guard let url = Bundle.main.url(forResource: "OneChartVector", withExtension: "pdf"),
              let document = CGPDFDocument(url as CFURL), let page = document.page(at: 1) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return page
    }

    static func draw(_ item: ChartItem, in rect: CGRect, context: CGContext, store: CustomChartStore) throws {
        if item.id == "one" {
            let page = try vectorPage()
            context.saveGState()
            context.translateBy(x: rect.minX, y: rect.maxY)
            context.scaleBy(x: 1, y: -1)
            let target = CGRect(origin: .zero, size: rect.size)
            context.concatenate(page.getDrawingTransform(.mediaBox, rect: target, rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(page)
            context.restoreGState()
        } else if case let .patches(chart) = item.kind {
            if chart.isPhotoLook {
                PhotoLookChart.draw(chart, rect: rect, context: context)
                return
            }
            let layout = PatchLayout(chart: chart, in: rect.size, aspect: .physical)
            context.setFillColor(CGColor(colorSpace: rgb, components: [0, 0, 0, 1])!)
            context.fill(rect)
            for (patch, patchRect) in zip(chart.patches, layout.rects) {
                let color = patch.spec.encoded(in: .sRGB)
                context.setFillColor(CGColor(colorSpace: rgb, components: [color.x, color.y, color.z, 1])!)
                context.fill(patchRect.offsetBy(dx: rect.minX, dy: rect.minY))
            }
        } else {
            let renderer = ImageRenderer(content: Group {
                switch item.kind {
                case let .pattern(kind): PatternView(kind: kind, space: .sRGB)
                case .slate: SlateView(space: .sRGB, aspect: .physical, showControls: false, onSelect: { _ in }).environment(store)
                case .patches: EmptyView()
                }
            }.frame(width: rect.width, height: rect.height).background(.black))
            renderer.render(rasterizationScale: 4) { _, render in
                context.saveGState()
                context.translateBy(x: rect.minX, y: rect.maxY)
                context.scaleBy(x: 1, y: -1)
                render(context)
                context.restoreGState()
            }
        }
    }

    static func data(_ item: ChartItem, format: ChartExportFormat, printOptions: ChartPrintOptions,
                     unlocked: Bool, store: CustomChartStore) throws -> Data {
        guard !format.requiresPurchase || unlocked else { throw CocoaError(.fileWriteNoPermission) }
        switch format {
        case .values:
            guard case let .patches(chart) = item.kind else { throw CocoaError(.fileWriteUnsupportedScheme) }
            return try JSONEncoder().encode(chart)
        case .pdf:
            let result = NSMutableData()
            guard let consumer = CGDataConsumer(data: result as CFMutableData) else { throw CocoaError(.fileWriteUnknown) }
            var mediaBox = printOptions.page
            guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { throw CocoaError(.fileWriteUnknown) }
            context.beginPDFPage(nil)
            context.translateBy(x: 0, y: mediaBox.height)
            context.scaleBy(x: 1, y: -1)
            let printable = printOptions.printable
            context.setFillColor(CGColor(colorSpace: rgb, components: [0, 0, 0, 1])!)
            context.fill(printable)
            UIGraphicsPushContext(context)
            let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 9)]
            ("BOKKI Chart" as NSString).draw(at: CGPoint(x: printable.minX + 4, y: printable.minY + 3), withAttributes: attributes)
            let title = item.title as NSString
            title.draw(at: CGPoint(x: max(printable.minX + 75, printable.maxX - title.size(withAttributes: attributes).width - 4),
                                  y: printable.minY + 3), withAttributes: attributes)
            let summary: String
            if case let .patches(chart) = item.kind, item.id != "one" {
                summary = chart.isPhotoLook ? "PHOTO LOOK · sRGB · bokkiyaw.com"
                    : "\(chart.patches.count) patches · sRGB / D65 · bokkiyaw.com"
            } else { summary = "sRGB / D65 · bokkiyaw.com" }
            (summary as NSString).draw(at: CGPoint(x: printable.minX + 4, y: printable.maxY - 14), withAttributes: attributes)
            UIGraphicsPopContext()
            try draw(item, in: fit(item, in: printOptions.chartArea), context: context, store: store)
            context.endPDFPage()
            context.closePDF()
            return result as Data
        case .basic, .high:
            let size = size(item, longSide: format == .basic ? 1280 : 4096)
            guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            try draw(item, in: CGRect(origin: .zero, size: size), context: context, store: store)
            let result = NSMutableData()
            guard let image = context.makeImage(),
                  let destination = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
            return result as Data
        }
    }
}
