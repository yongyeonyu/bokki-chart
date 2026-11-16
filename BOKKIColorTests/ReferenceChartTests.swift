import SwiftUI
import XCTest
@testable import BOKKIColor

/// The standalone "Chart for BOKKI Filter" screen must draw what the BOKKI CAM link draws for `cc24_after2014`.
/// BOKKI CAM's `CameraCalibrationAnalysis` is not linkable here (its package needs iOS 26 and Swift 6.2, this app builds for
/// iOS 17), so the layout maths below are a copy of `fiducialCentres` / `patchRect` and the pixels are checked against them.
@MainActor
final class ReferenceChartTests: XCTestCase {
    private let id = "cc24_after2014"

    /// What the link's `show(.chart)` does with a catalog chart for a screen of this orientation.
    private func linkedChart(landscape: Bool) throws -> PatchChart {
        let base = try XCTUnwrap(ChartCatalog.references[id])
        return base.isLandscape != landscape ? base.rotatedClockwise : base
    }

    func testLocalFrameEqualsLinkedFrame() throws {
        for landscape in [true, false] {
            let local = try XCTUnwrap(CalibrationFrame.reference(landscape: landscape))
            let linked = try linkedChart(landscape: landscape)
            XCTAssertEqual(local.target, .chart(id: id))
            XCTAssertNil(local.flat)
            XCTAssertNil(local.step)
            let chart = try XCTUnwrap(local.chart)
            XCTAssertEqual(chart.rows, landscape ? 4 : 6)
            XCTAssertEqual(chart.columns, landscape ? 6 : 4)
            XCTAssertEqual(chart.rows, linked.rows)
            XCTAssertEqual(chart.columns, linked.columns)
            XCTAssertEqual(chart.patches.count, 24)
            for (a, b) in zip(chart.patches, linked.patches) {
                XCTAssertEqual(a.name, b.name)
                let x = a.spec.encoded(in: .displayP3), y = b.spec.encoded(in: .displayP3)
                XCTAssertEqual(x.x, y.x, accuracy: 1e-12, a.name)
                XCTAssertEqual(x.y, y.y, accuracy: 1e-12, a.name)
                XCTAssertEqual(x.z, y.z, accuracy: 1e-12, a.name)
            }
        }
    }

    /// BOKKI Filter's `ChartTargets.json` names `cc24_after2014`, the link's default chart; the 24 names come out in its order.
    func testDatasetIsTheLinkDefault() throws {
        XCTAssertEqual(CalibrationProtocol.defaultChartID, id)
        let chart = try XCTUnwrap(CalibrationFrame.reference(landscape: true)?.chart)
        XCTAssertEqual(chart.patches.first?.name, "dark skin")
        XCTAssertEqual(chart.patches[18].name, "white 9.5 (.05 D)")
        XCTAssertEqual(chart.patches.last?.name, "black 2 (1.5 D)")
    }

    // MARK: Offscreen render

    private struct Raster {
        let width: Int, height: Int
        let data: [UInt8]   // RGBA, Display P3, origin top-left
        func rgb(_ x: Double, _ y: Double) -> [Double] {
            let ix = min(max(Int(x), 0), width - 1), iy = min(max(Int(y), 0), height - 1)
            let o = (iy * width + ix) * 4
            return [Double(data[o]) / 255, Double(data[o + 1]) / 255, Double(data[o + 2]) / 255]
        }
    }

    private func render(_ size: CGSize) throws -> Raster {
        let renderer = ImageRenderer(content: ReferenceChartScreen.content(size: size).frame(width: size.width, height: size.height))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        let w = image.width, h = image.height
        XCTAssertEqual(w, Int(size.width))
        XCTAssertEqual(h, Int(size.height))
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        XCTAssertTrue(drawn)
        return Raster(width: w, height: h, data: data)
    }

    /// Display P3 code values as the renderer returns them when it works in sRGB: through sRGB, clamped, and back.
    private static func clippedToSRGB(_ p3: Vec3) -> [Double] {
        guard let p3Space = CGColorSpace(name: CGColorSpace.displayP3), let srgb = CGColorSpace(name: CGColorSpace.extendedSRGB),
              let color = CGColor(colorSpace: p3Space, components: [CGFloat(p3.x), CGFloat(p3.y), CGFloat(p3.z), 1]),
              let inSRGB = color.converted(to: srgb, intent: .absoluteColorimetric, options: nil),
              let c = inSRGB.components, c.count >= 3,
              let clamped = CGColor(colorSpace: srgb, components: [min(max(c[0], 0), 1), min(max(c[1], 0), 1), min(max(c[2], 0), 1), 1]),
              let back = clamped.converted(to: p3Space, intent: .absoluteColorimetric, options: nil),
              let b = back.components, b.count >= 3 else { return [p3.x, p3.y, p3.z] }
        return [Double(b[0]), Double(b[1]), Double(b[2])]
    }

    private func assertColour(_ got: [Double], _ want: [Double], tol: Double, _ what: String, line: UInt = #line) {
        for k in 0..<3 { XCTAssertEqual(got[k], want[k], accuracy: tol, "\(what) channel \(k): \(got) vs \(want)", line: line) }
    }

    private func checkLayout(size: CGSize) throws {
        let raster = try render(size)
        let landscape = size.width > size.height
        let chart = try linkedChart(landscape: landscape)
        let w = Double(size.width), h = Double(size.height)
        let short = min(w, h)
        let tag = "\(Int(w))x\(Int(h))"

        // Corner markers: 0.06 x short side, inset 0.02 (CameraCalibrationAnalysis.fiducialCentres); white, with black just outside.
        let a = 0.02 * short + 0.03 * short
        for (n, c) in [(a, a), (w - a, a), (w - a, h - a), (a, h - a)].enumerated() {
            assertColour(raster.rgb(c.0, c.1), [1, 1, 1], tol: 0.02, "\(tag) fiducial \(n)")
        }
        assertColour(raster.rgb(0.01 * short, 0.01 * short), [0, 0, 0], tol: 0.02, "\(tag) surround")

        // Patches (CameraCalibrationAnalysis.patchRect with margin 0.1, gap 0.15 of one patch).
        let margin = 0.1 * short, g = 0.15
        let cols = Double(chart.columns), rows = Double(chart.rows)
        let pw = (w - 2 * margin) / (cols + (cols - 1) * g), ph = (h - 2 * margin) / (rows + (rows - 1) * g)
        for (i, patch) in chart.patches.enumerated() {
            let r = Double(i / chart.columns), c = Double(i % chart.columns)
            let cx = margin + c * pw * (1 + g) + pw / 2, cy = margin + r * ph * (1 + g) + ph / 2
            let want = patch.spec.encoded(in: .displayP3)
            // The offscreen renderer keeps to sRGB: a colour outside it comes back clipped, so compare against the clipped value.
            let expected = Self.clippedToSRGB(want)
            assertColour(raster.rgb(cx, cy), expected, tol: 0.012, "\(tag) patch \(i) \(patch.name)")
        }
        // The gap between the first two patches is black.
        assertColour(raster.rgb(margin + pw + g * pw / 2, margin + ph / 2), [0, 0, 0], tol: 0.02, "\(tag) gap")
    }

    func testRenderedLandscape() throws {
        try checkLayout(size: CGSize(width: 600, height: 400))
        try checkLayout(size: CGSize(width: 1180, height: 820))
    }

    func testRenderedPortrait() throws {
        try checkLayout(size: CGSize(width: 400, height: 860))
        try checkLayout(size: CGSize(width: 820, height: 1180))
    }
}
