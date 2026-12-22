import XCTest
@testable import BOKKIColor

final class PhotoLookP2Tests: XCTestCase {
    private func palette() throws -> PatchChart {
        let pixels: [UInt8] = Array(repeating: [UInt8(225), 128, 70, 255], count: 80).flatMap { $0 }
            + Array(repeating: [UInt8(62), 34, 17, 255], count: 40).flatMap { $0 }
        return try XCTUnwrap(PhotoChartExtractor.chart(rgba: pixels, title: "Sunset"))
    }

    @MainActor
    func testPhotoFormatsPersistAndNeverEnterCalibration() throws {
        let input = try palette()
        let one = PhotoLookChart.make(palette: input, format: .one)
        let classic = PhotoLookChart.make(palette: input, format: .classic)
        XCTAssertEqual(one.patches.count, 37)
        XCTAssertEqual(classic.patches.count, 24)
        XCTAssertTrue(one.patches.suffix(5).allSatisfy { patch in
            let rgb = patch.spec.encoded(in: .sRGB)
            return rgb.x > rgb.z
        })
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = CustomChartStore(url: url)
        store.save(one)
        store.save(classic)
        let reopened = CustomChartStore(url: url)
        XCTAssertEqual(reopened.charts, [one, classic])
        XCTAssertTrue(CalibrationCatalog.entries(custom: reopened.charts).allSatisfy { !$0.chart.isPhotoLook })
        XCTAssertNoThrow(try ChartExport.data(ChartItem(one), format: .basic, printOptions: .init(), unlocked: false, store: store))
        XCTAssertThrowsError(try ChartExport.data(ChartItem(classic), format: .pdf, printOptions: .init(), unlocked: false, store: store))
    }

    func testCubeCompositionAndInputGuards() throws {
        let chart = PhotoLookChart.make(palette: try palette(), format: .one)
        let look = try XCTUnwrap(PhotoLookLUT(chart: chart))
        let identity = Data(String(decoding: PhotoLookCube.build(side: 2) { $0 }
            .data(metadata: ["synthetic identity"]), as: UTF8.self)
            .replacingOccurrences(of: "BOKKI Photo Look v1", with: "Synthetic conversion").utf8)
        let source = try PhotoLookConversion(camera: .pocket, filename: Osmo.pocket.file, data: identity)
        XCTAssertThrowsError(try PhotoLookConversion(camera: .action, filename: Osmo.pocket.file, data: identity))
        XCTAssertThrowsError(try look.export(input: .pocket, source: source, confirmed: false, unlocked: true))
        XCTAssertThrowsError(try look.export(input: .pocket, source: nil, confirmed: true, unlocked: true))
        XCTAssertThrowsError(try look.export(input: .action, source: source, confirmed: true, unlocked: true))
        XCTAssertThrowsError(try look.export(input: .rec709, source: nil, confirmed: true, unlocked: false))
        let normal = try look.export(input: .rec709, source: nil, confirmed: true, unlocked: true)
        let composed = try look.export(input: .pocket, source: source, confirmed: true, unlocked: true)
        let color = Vec3(0.25, 0.56, 0.73)
        let actual = try PhotoLookCube.parse(composed).sample(color)
        let expected = look.look(color)
        XCTAssertLessThan(abs(actual.x - expected.x), 0.002)
        XCTAssertLessThan(abs(actual.y - expected.y), 0.002)
        XCTAssertLessThan(abs(actual.z - expected.z), 0.002)
        XCTAssertEqual(try PhotoLookCube.parse(composed).values, try PhotoLookCube.parse(normal).values)
        XCTAssertThrowsError(try PhotoLookConversion(camera: .pocket, filename: Osmo.pocket.file, data: composed))
    }

    func testNonIdentityConversionPrecedesCreativeLookExactlyOnce() throws {
        let look = try XCTUnwrap(PhotoLookLUT(chart: PhotoLookChart.make(palette: try palette(), format: .one)))
        func rotate(_ rgb: Vec3) -> Vec3 { Vec3(rgb.z, rgb.x, rgb.y) }
        let sourceData = Data(String(decoding: PhotoLookCube.build(side: 2, transform: rotate)
            .data(metadata: ["synthetic channel rotation"]), as: UTF8.self)
            .replacingOccurrences(of: "BOKKI Photo Look v1", with: "Synthetic conversion").utf8)
        let source = try PhotoLookConversion(camera: .action, filename: Osmo.action.file, data: sourceData)
        let data = try look.export(input: .action, source: source, confirmed: true, unlocked: true)
        let input = Vec3(0.21, 0.54, 0.83)
        let actual = try PhotoLookCube.parse(data).sample(input)
        let expected = look.look(rotate(input))
        let wrongOrder = rotate(look.look(input))
        let duplicate = look.look(rotate(rotate(input)))
        func distance(_ a: Vec3, _ b: Vec3) -> Double {
            max(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z))
        }
        XCTAssertLessThan(distance(actual, expected), 0.002)
        XCTAssertGreaterThan(distance(actual, wrongOrder), 0.02)
        XCTAssertGreaterThan(distance(actual, duplicate), 0.15)
    }
}

extension PhotoLookP2Tests {
    func testStandardCoverageAndCubeAfterReload() throws {
        let original = try palette()
        let raw = try XCTUnwrap(PhotoLookLUT(chart: original))
        let data = try raw.export(input: .rec709, source: nil, confirmed: true, unlocked: true)
        let cube = try PhotoLookCube.parse(data)
        for format in [PhotoLookFormat.one, .classic] {
            let made = PhotoLookChart.make(palette: original, format: format)
            let copy = try JSONDecoder().decode(PatchChart.self, from: JSONEncoder().encode(made))
            XCTAssertEqual(try PhotoLookLUT(chart: copy)?.export(input: .rec709, source: nil, confirmed: true, unlocked: true), data)
            for (patch, rgb) in zip(copy.patches, PhotoLookChart.referenceColors(format)) {
                let delta = patch.spec.encoded(in: .rec709) - cube.sample(rgb)
                XCTAssertLessThan(max(abs(delta.x), abs(delta.y), abs(delta.z)), 0.003)
            }
            let colors = copy.patches.map { $0.spec.encoded(in: .rec709) }
            XCTAssertTrue(colors.contains { $0.z > $0.x + 0.1 })
            XCTAssertTrue(colors.contains { $0.y > $0.x + 0.05 })
        }
    }
}

extension PhotoLookP2Tests {
    func testAreaChangesBothStandardChartsAndSavedLook() throws {
        let warm: [UInt8] = [135, 68, 30, 255]
        let cool: [UInt8] = [120, 195, 250, 255]
        func make(_ count: Int, _ format: PhotoLookFormat) throws -> PatchChart {
            let pixels = (Array(repeating: warm, count: count) + Array(repeating: cool, count: 32-count)).flatMap { $0 }
            let palette = try XCTUnwrap(PhotoChartExtractor.chart(rgba: pixels, title: "test"))
            XCTAssertEqual(palette.patches.count, 2)
            return PhotoLookChart.make(palette: palette, format: format, areaSamples: PhotoChartExtractor.areaSamples(pixels))
        }
        for format in PhotoLookFormat.creationFormats {
            let a = try make(30, format)
            let b = try make(2, format)
            XCTAssertEqual(PhotoLookChart.before(a).patches.map { $0.spec.encoded(in: .rec709) }, PhotoLookChart.before(b).patches.map { $0.spec.encoded(in: .rec709) })
            XCTAssertNotEqual(a.patches.map { $0.spec.encoded(in: .rec709) }, b.patches.map { $0.spec.encoded(in: .rec709) })
            let copy = try JSONDecoder().decode(PatchChart.self, from: JSONEncoder().encode(a))
            let lut = try XCTUnwrap(PhotoLookLUT(chart: copy))
            let other = try XCTUnwrap(PhotoLookLUT(chart: b))
            let gray = Vec3(repeating: 0.5)
            XCTAssertGreaterThan(other.look(gray).z - lut.look(gray).z, 0.2)
            let cube = try PhotoLookCube.parse(lut.export(input: .rec709, source: nil, confirmed: true, unlocked: true))
            for (patch, rgb) in zip(copy.patches, PhotoLookChart.referenceColors(format)) {
                let diff = patch.spec.encoded(in: .rec709) - cube.sample(rgb)
                XCTAssertLessThan(max(abs(diff.x), abs(diff.y), abs(diff.z)), 0.015)
            }
        }
    }
}

extension PhotoLookP2Tests {
    func testEqualMeanAndLumaStillChangeHue() throws {
        let gray = Vec3(repeating: 0.5)
        func pair(_ r: Double, _ b: Double) -> [Vec3] {
            let c = Vec3(r, -(0.2126*r + 0.0722*b) / 0.7152, b)
            return Array(repeating: [gray + c, gray - c], count: 16).flatMap { $0 }
        }
        let a = pair(0.18, 0.32), b = pair(-0.18, 0.32)
        let source = try palette()
        let blue = pair(0, 0.28)[0]
        for format in PhotoLookFormat.creationFormats {
            func render(_ samples: [Vec3], _ amount: Double) throws -> PhotoLookLUT {
                let chart = PhotoLookChart.make(palette: source, format: format, areaSamples: samples, amount: amount)
                let saved = try JSONDecoder().decode(PatchChart.self, from: JSONEncoder().encode(chart))
                return try XCTUnwrap(PhotoLookLUT(chart: saved))
            }
            let first = try render(a, 1), second = try render(b, 1)
            XCTAssertEqual(first.look(gray).x, second.look(gray).x, accuracy: 0.00001)
            XCTAssertGreaterThan(first.look(blue).x - second.look(blue).x, 0.06)
            XCTAssertEqual(try render(a, 0).look(blue), blue)
            XCTAssertEqual(try render(a, 0.5).look(blue).x, (first.look(blue).x + blue.x)/2, accuracy: 0.00001)
        }
    }
}
