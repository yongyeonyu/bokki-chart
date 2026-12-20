import XCTest
@testable import BOKKIColor

final class PhotoChartExtractorTests: XCTestCase {
    func testTwoColorPhotoKeepsDistinctColorsAndDoesNotClaimMeasurement() throws {
        let pixels: [UInt8] = Array(repeating: [UInt8(255), 0, 0, 255], count: 64).flatMap { $0 }
            + Array(repeating: [UInt8(0), 0, 255, 255], count: 32).flatMap { $0 }
        let chart = try XCTUnwrap(PhotoChartExtractor.chart(rgba: pixels, title: "test"))
        XCTAssertEqual(chart.patches.count, 2)
        XCTAssertEqual(chart.rows * chart.columns, 2)
        XCTAssertTrue(chart.id.hasPrefix("custom_"))
        XCTAssertFalse(chart.source.isEmpty)
        XCTAssertTrue(chart.patches.allSatisfy { $0.reference == nil })
        let colors = chart.patches.map { ColorInfo($0.spec, space: .sRGB).hex24 }
        XCTAssertEqual(colors, ["#FF0000", "#0000FF"])
    }

    func testEmptyImageCannotBecomeChart() {
        XCTAssertNil(PhotoChartExtractor.chart(rgba: [], title: "empty"))
    }
}
