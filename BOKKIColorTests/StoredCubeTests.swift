import XCTest
@testable import BOKKIColor

final class StoredCubeTests: XCTestCase {
    @MainActor func testImportChartPersistenceAndNativeExport() throws {
        let cube = PhotoLookCube.build(side: 5) { Vec3($0.y, $0.z, $0.x) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = CustomChartStore(url: url)
        for profile in StoredPhotoCube.Profile.allCases {
            let source = StoredPhotoCube(cube: cube, profile: profile, paired: false)
            for format in PhotoLookFormat.creationFormats {
                let chart = source.chart(format: format, amount: 1, name: "Imported", id: UUID().uuidString)
                XCTAssertTrue(chart.isPhotoLook)
                try store.saveCubeChart(chart)
                let copy = try XCTUnwrap(CustomChartStore(url: url).charts.last)
                let lut = try XCTUnwrap(PhotoLookLUT(chart: copy))
                for (patch, rgb) in zip(copy.patches, PhotoLookChart.referenceColors(format)) {
                    XCTAssertEqual(patch.spec.encoded(in: .rec709).x, lut.look(rgb).x, accuracy: 0.0001)
                }
                let input: PhotoLookInput = profile == .sRGB ? .sRGB : .rec709
                XCTAssertThrowsError(try lut.export(input: input, source: nil, confirmed: true, unlocked: false))
                let exported = try PhotoLookCube.parse(lut.export(input: input, source: nil, confirmed: true, unlocked: true))
                XCTAssertEqual(exported, cube)
            }
        }
    }

    func testSRGBConversionAndAmount() throws {
        let cube = PhotoLookCube.build(side: 3) { $0 * 0.5 }
        let source = StoredPhotoCube(cube: cube, profile: .sRGB, paired: false)
        let input = Vec3(repeating: 0.45)
        XCTAssertEqual(source.render(input, amount: 0), input)
        let chart = source.chart(format: .one, amount: 0.5, name: "Half", id: "sample")
        let lut = try XCTUnwrap(PhotoLookLUT(chart: chart))
        let expected = ColorMath.encodeRec709(ColorMath.decodeSRGB(ColorMath.encodeSRGB(ColorMath.decodeRec709(0.45)) * 0.5))
        XCTAssertEqual(lut.look(input).z, (0.45 + expected) / 2, accuracy: 0.0001)
        let exported = try PhotoLookCube.parse(lut.export(input: .sRGB, source: nil, confirmed: true, unlocked: true))
        let rgb = StoredPhotoCube.convert(input, to: .sRGB)
        XCTAssertEqual(exported.sample(rgb).z, StoredPhotoCube.convert(lut.look(input), to: .sRGB).z, accuracy: 0.002)
    }
}
