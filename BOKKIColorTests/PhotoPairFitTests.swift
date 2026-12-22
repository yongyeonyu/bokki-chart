import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import BOKKIColor

final class PhotoPairFitTests: XCTestCase {
    private let side = 96

    private func sourceColors() -> [Vec3] {
        // Deterministic broad-gamut samples. Spatial ordering varies between
        // pixels so a translation cannot masquerade as a simple grade.
        var state: UInt64 = 5917
        return (0..<(side * side)).map { _ in
            var rgb = Vec3.zero
            for channel in 0..<3 {
                state = state &* 6364136223846793005 &+ 1
                rgb[channel] = Double((state >> 32) & 255) / 255
            }
            return rgb
        }
    }

    private func grade(_ rgb: Vec3) -> Vec3 {
        Vec3(0.05 + 0.72 * rgb.x + 0.12 * rgb.y * rgb.y,
             0.02 + 0.88 * rgb.y + 0.04 * rgb.z * rgb.x,
             0.03 + 0.80 * rgb.z + 0.14 * rgb.x * rgb.y)
    }

    private func png(_ colors: [Vec3], width: Int, height: Int) throws -> Data {
        XCTAssertEqual(colors.count, width * height)
        let bytes = colors.flatMap { color -> [UInt8] in
            let rgb = [color.x, color.y, color.z].map {
                UInt8((255 * ColorMath.encodeSRGB(ColorMath.decodeRec709($0))).rounded())
            }
            return rgb + [255]
        }
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        let image = try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
                                            .union(.byteOrder32Big), provider: provider, decode: nil,
                                          shouldInterpolate: false, intent: .defaultIntent))
        return try encode(image)
    }

    private func encode(_ image: CGImage) throws -> Data {
        let output = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(output as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }

    func testRepeatedHEICFitExportsTheSameLattice() throws {
        let ramp = (0..<(side * side)).map { index -> Vec3 in
            let x = Double(index % side) / Double(side - 1)
            let y = Double(index / side) / Double(side - 1)
            return Vec3(x, y, (x + y) * 0.5)
        }
        let original = try png(ramp, width: side, height: side)
        let graded = try png(ramp.map(grade), width: side, height: side)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(graded as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let bytes = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            bytes, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: 0.98
        ] as CFDictionary)
        try XCTSkipUnless(CGImageDestinationFinalize(destination), "HEIC encoder unavailable")
        let first = try PhotoPairFit.fit(original: original, graded: bytes as Data)
        let second = try PhotoPairFit.fit(original: original, graded: bytes as Data)
        XCTAssertLessThan(first.meanError, 0.02)
        XCTAssertEqual(first.cube.data(metadata: []), second.cube.data(metadata: []))
    }

    func testLargeDetailedPairKeepsPixelCorrespondence() throws {
        // Downsampling each image separately blends unrelated colours before fitting.
        let colors = sourceColors()
        let width = 397, height = 313
        let input = (0..<(width * height)).map { colors[$0 % colors.count] }
        let original = try png(input, width: width, height: height)
        let output = input.map { $0 * $0 }
        let result = try PhotoPairFit.fit(original: original, graded: png(output, width: width, height: height))
        XCTAssertLessThan(result.meanError, 0.012)
        XCTAssertGreaterThan(result.coverage, 0.9)
        for i in stride(from: 0, to: colors.count, by: 113) {
            let error = result.cube.sample(input[i]) - output[i]
            XCTAssertLessThan(max(abs(error.x), abs(error.y), abs(error.z)), 0.025)
        }
    }

    func testFitsRec709GradeAndVerifiesHeldOutPixels() throws {
        let input = sourceColors()
        let original = try png(input, width: side, height: side)
        let graded = try png(input.map(grade), width: side, height: side)
        let result = try PhotoPairFit.fit(original: original, graded: graded)
        XCTAssertEqual(result.cube.side, 33)
        XCTAssertGreaterThan(result.coverage, 0.90)
        XCTAssertLessThan(result.meanError, 0.012)
        let parsed = try PhotoLookCube.parse(result.cube.data(metadata: []))
        for input in [Vec3(0.21, 0.54, 0.83), Vec3(0.95, 0.07, 0.18), Vec3(0.03, 0.61, 0.98), Vec3(repeating: 0.5)] {
            let expected = grade(input)
            let actual = parsed.sample(input)
            XCTAssertEqual(actual.x, expected.x, accuracy: 0.025)
            XCTAssertEqual(actual.y, expected.y, accuracy: 0.025)
            XCTAssertEqual(actual.z, expected.z, accuracy: 0.025)
        }
    }

    func testRejectsUnregisteredPairAndMismatchedGeometry() throws {
        let input = sourceColors()
        let original = try png(input, width: side, height: side)
        for offset in [1, 6, side * 11 + 17] {
            let shifted = (0..<input.count).map { grade(input[($0 + offset) % input.count]) }
            let graded = try png(shifted, width: side, height: side)
            XCTAssertThrowsError(try PhotoPairFit.fit(original: original, graded: graded)) { error in
                XCTAssertEqual(error as? PhotoPairFit.Invalid, .correspondence)
            }
        }
        let differentAspect = try png(input, width: side * 2, height: side / 2)
        XCTAssertThrowsError(try PhotoPairFit.fit(original: original, graded: differentAspect)) { error in
            XCTAssertEqual(error as? PhotoPairFit.Invalid, .geometry)
        }
    }

    func testLimitedCoverageLeavesSmoothBoundedUnobservedColours() throws {
        let input = (0..<(side * side)).map { index in
            Vec3(repeating: 0.08 + Double(index % side) / Double(side) * 0.84)
        }
        let original = try png(input, width: side, height: side)
        let graded = try png(input.map(grade), width: side, height: side)
        let result = try PhotoPairFit.fit(original: original, graded: graded)
        XCTAssertLessThan(result.coverage, 0.10)
        XCTAssertLessThan(result.meanError, 0.015)
        XCTAssertTrue(result.cube.values.allSatisfy { rgb in
            rgb.x.isFinite && rgb.y.isFinite && rgb.z.isFinite && rgb.min() >= 0 && rgb.max() <= 1
        })
        let before = result.cube.sample(Vec3(0.15, 0.7, 0.3))
        let after = result.cube.sample(Vec3(0.16, 0.7, 0.3))
        XCTAssertLessThan(abs(before.x - after.x), 0.05)
        XCTAssertLessThan(abs(before.y - after.y), 0.05)
        XCTAssertLessThan(abs(before.z - after.z), 0.05)
    }

    func testEmbeddedColorProfileIsHonored() throws {
        let original = try png(sourceColors(), width: side, height: side)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(original as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let displayP3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                              bytesPerRow: side * 4, space: displayP3,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let taggedP3 = try encode(XCTUnwrap(context.makeImage()))
        let result = try PhotoPairFit.fit(original: original, graded: taggedP3)
        let rgb = Vec3(0.19, 0.87, 0.26)
        XCTAssertLessThan(result.meanError, 0.012)
        XCTAssertEqual(result.cube.sample(rgb).x, rgb.x, accuracy: 0.02)
        XCTAssertEqual(result.cube.sample(rgb).y, rgb.y, accuracy: 0.02)
        XCTAssertEqual(result.cube.sample(rgb).z, rgb.z, accuracy: 0.02)
    }
}
