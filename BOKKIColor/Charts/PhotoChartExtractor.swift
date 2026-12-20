import CoreGraphics
import Foundation
import ImageIO

/// Turns one local image into a descriptive palette. It never treats photographed colours as measured reference values.
enum PhotoChartExtractor {
    private struct Bin {
        var count = 0
        var red = 0
        var green = 0
        var blue = 0
        var mean: SIMD3<Double> {
            SIMD3(Double(red), Double(green), Double(blue)) / Double(count)
        }
    }

    private struct Box {
        var bins: [Bin]
        var count: Int { bins.reduce(0) { $0 + $1.count } }
        var range: SIMD3<Double> {
            let values = bins.map(\.mean)
            return SIMD3(values.map(\.x).max()! - values.map(\.x).min()!,
                         values.map(\.y).max()! - values.map(\.y).min()!,
                         values.map(\.z).max()! - values.map(\.z).min()!)
        }
        var canSplit: Bool { bins.count > 1 }
    }

    static func chart(from data: Data, title: String, maxColors: Int = 24) -> PatchChart? {
        guard maxColors > 0, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 256
              ] as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        return chart(rgba: pixels, title: title, maxColors: maxColors)
    }

    /// Accepts 8-bit sRGB RGBA samples; separate from image decoding for deterministic testing.
    static func chart(rgba: [UInt8], title: String, maxColors: Int = 24) -> PatchChart? {
        guard rgba.count >= 4, rgba.count.isMultiple(of: 4), maxColors > 0 else { return nil }
        var histogram = [Int: Bin]()
        for offset in stride(from: 0, to: rgba.count, by: 4) {
            let r = Int(rgba[offset]), g = Int(rgba[offset + 1]), b = Int(rgba[offset + 2])
            let key = (r >> 3) << 10 | (g >> 3) << 5 | (b >> 3)
            var bin = histogram[key] ?? Bin()
            bin.count += 1; bin.red += r; bin.green += g; bin.blue += b
            histogram[key] = bin
        }
        var boxes = [Box(bins: histogram.sorted { $0.key < $1.key }.map(\.value))]
        while boxes.count < maxColors {
            guard let index = boxes.indices.filter({ boxes[$0].canSplit }).max(by: {
                let a = boxes[$0], b = boxes[$1]
                return a.range.max() * Double(a.count) < b.range.max() * Double(b.count)
            }) else { break }
            let box = boxes.remove(at: index)
            let range = box.range
            let axis = range.x >= range.y && range.x >= range.z ? 0 : (range.y >= range.z ? 1 : 2)
            let sorted = box.bins.sorted { lhs, rhs in lhs.mean[axis] < rhs.mean[axis] }
            var weight = 0, cut = 0
            for bin in sorted {
                weight += bin.count; cut += 1
                if weight >= box.count / 2 { break }
            }
            cut = min(max(1, cut), sorted.count - 1)
            boxes.append(Box(bins: Array(sorted[..<cut])))
            boxes.append(Box(bins: Array(sorted[cut...])))
        }
        boxes.sort { $0.count > $1.count }
        let patches = boxes.enumerated().map { index, box -> Patch in
            let total = Double(box.count)
            let rgb = box.bins.reduce(SIMD3<Double>(repeating: 0)) { $0 + $1.mean * Double($1.count) } / total / 255
            return Patch(name: String(format: "%02d", index + 1), spec: .encoded(rgb, space: .sRGB), reference: nil)
        }
        let columns = min(6, patches.count)
        return PatchChart(id: "custom_\(UUID().uuidString)", title: title,
                          subtitle: String(format: tr("%lld색 · 사진에서 추출"), patches.count), rows: (patches.count + columns - 1) / columns,
                          columns: columns, patches: patches, source: tr("사진에서 추출한 색 · 측정 기준 아님"), photoLookFormat: .legacy)
    }
}
