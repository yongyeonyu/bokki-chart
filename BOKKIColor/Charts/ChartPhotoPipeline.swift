import CoreImage.CIFilterBuiltins
import Foundation

/// The lookup grid uses encoded P3. The scene reduction and adjustment must
/// run in a separate linear sRGB working space, matching CameraLUTRenderer.
final class ChartPhotoPipeline {
    static let seoulID = "shotguide-summer_platform"
    private static let space = CGColorSpace(name: CGColorSpace.displayP3)!
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
    private lazy var linear = CIContext(options: [.cacheIntermediates: false])

    struct FormulaData: Codable {
        let parameters: [String: [[SIMD4<Float>]]]
        let cubes: [String: Data]
    }
    private let resources: URL
    init(resources: URL = Bundle.main.resourceURL!) { self.resources = resources }
    private lazy var formulas: FormulaData? = {
        guard let data = try? Data(contentsOf: resources.appendingPathComponent("AdaptiveFormula.plist")) else { return nil }
        return try? PropertyListDecoder().decode(FormulaData.self, from: data)
    }()
    private var decoded = [String: Data]()
    private func cube(_ city: String) -> Data? {
        if let cached = decoded[city] { return cached }
        guard let rgb = formulas?.cubes[city], rgb.count == 33*33*33*6 else { return nil }
        let data = rgb.withUnsafeBytes { buffer in
            let half = buffer.bindMemory(to: Float16.self)
            var rgba = [Float]()
            rgba.reserveCapacity(33*33*33*4)
            for i in stride(from: 0, to: half.count, by: 3) {
                rgba += [Float(half[i]), Float(half[i+1]), Float(half[i+2]), 1]
            }
            return rgba.withUnsafeBytes { Data($0) }
        }
        decoded[city] = data
        return data
    }

    func render(_ photo: CGImage, table: Data, level: Int, city: String, adaptive: Bool) -> CGImage? {
        if level == 0 { return photo }
        guard (1...10).contains(level), !Task.isCancelled else { return nil }
        let precise = adaptive && ChartAdaptiveLook.names[city] != nil
        let source = CIImage(cgImage: photo)
        let amount = Double(level) / 10
        let base: CIImage
        if precise {
            let needsCube = city != "shotguide-otaru_snow" && city != "shotguide-jeonju_table"
            let lut = needsCube ? cube(city) : nil
            let levels = formulas?.parameters[city]
            let cubeOnly = city == Self.seoulID || city == "shotguide-tokyo_street"
            guard !needsCube || lut != nil, cubeOnly || levels?.count == 10,
                  let result = ChartFormula.render(source, parameters: cubeOnly ? [] : levels![level-1],
                                                   cube: lut, amount: amount) else { return nil }
            base = result
        } else {
            guard let side = [17, 33, 49].first(where: { $0 * $0 * $0 * 30 == table.count }) else { return nil }
            var rgba = [Float]()
            let stride = side * side * side * 3
            rgba.reserveCapacity(side * side * side * 4)
            for i in Swift.stride(from: (level - 1) * stride, to: level * stride, by: 3) {
                rgba.append(Float(table[i]) / 255)
                rgba.append(Float(table[i + 1]) / 255)
                rgba.append(Float(table[i + 2]) / 255)
                rgba.append(1)
            }
            let cube = CIFilter.colorCube()
            cube.cubeDimension = Float(side)
            cube.cubeData = rgba.withUnsafeBytes { Data($0) }
            cube.inputImage = CIImage(cgImage: photo, options: [.colorSpace: NSNull()])
            guard let output = cube.outputImage, !Task.isCancelled else { return nil }
            guard adaptive, ChartAdaptiveLook.names[city] != nil else {
                return context.createCGImage(output, from: output.extent, format: .RGBA8, colorSpace: Self.space)
            }
            guard let graded = context.createCGImage(output, from: output.extent, format: .RGBAh, colorSpace: Self.space)
            else { return nil }
            base = CIImage(cgImage: graded)
        }
        let adjusted = ChartAdaptiveLook.apply(base, source: source, id: city, amount: amount)
        guard !Task.isCancelled else { return nil }
        let result = ChartAdaptiveLook.finish(adjusted, id: city, amount: amount)
        return linear.createCGImage(result, from: source.extent, format: .RGBA8, colorSpace: Self.space)
    }

    static func chart(_ colors: [Int], bright: Bool) -> CGImage? {
        guard colors.count == 24,
              let space = CGColorSpace(name: CGColorSpace.displayP3),
              let ctx = CGContext(data: nil, width: 480, height: 320, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let gray: CGFloat = bright ? 0.92 : 0.08
        ctx.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 480, height: 320))
        for (i, value) in colors.enumerated() {
            ctx.setFillColor(red: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
                             blue: CGFloat(value & 255) / 255, alpha: 1)
            ctx.fill(CGRect(x: 92 + 50 * (i % 6), y: 212 - 50 * (i / 6), width: 46, height: 46))
        }
        return ctx.makeImage()
    }
}
