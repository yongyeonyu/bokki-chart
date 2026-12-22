import CoreGraphics
import CoreImage
import Foundation
import ImageIO

/// Fits a global creative transform from corresponding pixels in two SDR images.
/// Coverage describes observed input colours, and error is measured on spatially
/// held-out pixels of the delivered cube. Neither is a camera calibration result.
struct PhotoPairFit {
    let cube: PhotoLookCube
    let meanError: Double
    let coverage: Double

    enum Invalid: LocalizedError, Equatable {
        case image, geometry, samples, correspondence

        var errorDescription: String? {
            switch self {
            case .image: tr("원본과 보정본 사진을 읽을 수 없습니다.")
            case .geometry: tr("원본과 보정본의 구도와 비율이 같아야 합니다.")
            case .samples: tr("룩을 추정하기에 사진의 색상 정보가 부족합니다.")
            case .correspondence: tr("두 사진에서 일치하는 전역 색 변환을 찾지 못했습니다.")
            }
        }
    }

    private static let workingSize = 2560
    private static let residualSide = 29
    private static let coverageSide = 8
    private static let unit = Vec3(repeating: 1)

    private struct Pair {
        let input: Vec3
        let output: Vec3
    }

    static func fit(original: Data, graded: Data) throws -> Self {
        let before = try thumbnail(original), after = try thumbnail(graded)
        let width = Int(min(before.extent.width, after.extent.width).rounded())
        let height = Int(min(before.extent.height, after.extent.height).rounded())
        // Allow the one-pixel rounding caused by differently sized copies of the same photo.
        let aspectDifference = abs(Double(before.extent.width / before.extent.height - after.extent.width / after.extent.height))
        guard width >= 16, height >= 16,
              aspectDifference <= max(1.0 / Double(height), Double(width) / Double(height * height)) else {
            throw Invalid.geometry
        }
        // Corresponding native pixels avoid fitting independently filtered thumbnails.
        // Bound the regression work, keeping a regular grid for shift detection.
        let step = max(1, Int(ceil(sqrt(Double(width * height) / 180000))))
        let columns = (width + step - 1) / step, rows = (height + step - 1) / step
        let source = try pixels(before, width: width, height: height, step: step)
        let target = try pixels(after, width: width, height: height, step: step)
        let pairs: [Pair?] = zip(source, target).map { input, output in
            guard let input, let output else { return nil }
            return Pair(input: input, output: output)
        }
        var observed = [Int](repeating: 0, count: coverageSide * coverageSide * coverageSide)
        var targetObserved = observed
        var training = [Pair](), validation = [Int]()
        for (index, pair) in pairs.enumerated() {
            guard let pair else { continue }
            observed[bin(pair.input)] += 1
            targetObserved[bin(pair.output)] += 1
            let x = index % columns, y = index / columns
            // Hold out entire spatial blocks, rather than adjacent individual pixels.
            if (x / 4 + 3 * (y / 4)) % 5 == 0 {
                validation.append(index)
            } else {
                training.append(pair)
            }
        }
        let covered = observed.filter { $0 >= 2 }.count
        guard covered >= 4, targetObserved.filter({ $0 >= 2 }).count >= 4,
              training.count + validation.count >= columns * rows * 9 / 10,
              training.count >= 128, validation.count >= 32 else { throw Invalid.samples }

        let model = polynomial(training)
        let field = residuals(training, model: model)
        let residualCube = PhotoLookCube(side: residualSide, values: field)
        let fitted = PhotoLookCube.build(side: 33) { input in
            (evaluate(model, input) + residualCube.sample(input)).clamped(lowerBound: .zero, upperBound: unit)
        }
        // Measure the actual cube (including clamping and its grid interpolation).
        let predictions = pairs.map { $0.map { fitted.sample($0.input) } }
        var error = 0.0, outliers = 0
        for index in validation {
            guard let predicted = predictions[index], let pair = pairs[index] else { continue }
            let difference = meanAbsolute(predicted - pair.output)
            error += difference
            if difference > 0.10 { outliers += 1 }
        }
        error /= Double(validation.count)
        guard error <= 0.045, outliers * 5 <= validation.count,
              !betterShift(predictions: predictions, pairs: pairs, validation: validation,
                           width: columns, height: rows) else { throw Invalid.correspondence }
        return Self(cube: fitted, meanError: error, coverage: Double(covered) / Double(observed.count))
    }

    private static func thumbnail(_ data: Data) throws -> CIImage {
        // Avoid ImageIO's device-dependent HEIC thumbnail conversion. Decode
        // lazily, apply orientation once, then bound the rendered raster.
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]),
              !image.extent.isEmpty, !image.extent.isInfinite else { throw Invalid.image }
        let size = image.extent.size
        let scale = min(1, CGFloat(workingSize) / max(size.width, size.height))
        let origin = image.extent.origin
        let normalized = image.transformed(by: CGAffineTransform(translationX: -origin.x, y: -origin.y))
        if scale == 1 { return normalized }
        return normalized.transformed(by: CGAffineTransform(
            scaleX: (size.width * scale).rounded() / size.width,
            y: (size.height * scale).rounded() / size.height))
    }

    private static func pixels(_ image: CIImage, width: Int, height: Int, step: Int) throws -> [Vec3?] {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw Invalid.image }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        // Direct CGContext draws of the same HEIC can round differently on
        // different decoders. Render both inputs through the same sRGB pipeline.
        // Flip CI's bottom-up raster so sampling starts at the top-left as before.
        let context = CIContext(options: [.useSoftwareRenderer: true,
                                         .workingColorSpace: space,
                                         .cacheIntermediates: false])
        let input = image.oriented(.downMirrored)
        let scaled = input.transformed(by: CGAffineTransform(
            scaleX: CGFloat(width) / image.extent.width,
            y: CGFloat(height) / image.extent.height))
        rgba.withUnsafeMutableBytes { bytes in
            context.render(scaled, toBitmap: bytes.baseAddress!, rowBytes: width * 4,
                           bounds: CGRect(x: 0, y: 0, width: width, height: height),
                           format: .RGBA8, colorSpace: space)
        }
        // The two spaces have the same primaries, so only their transfer curves differ.
        let rec709 = (0...255).map { ColorMath.encodeRec709(ColorMath.decodeSRGB(Double($0) / 255)) }
        let columns = (width + step - 1) / step
        return (0..<(columns * ((height + step - 1) / step))).map { i in
            let index = ((i / columns) * step * width + (i % columns) * step) * 4
            guard rgba[index + 3] == 255 else { return nil }
            return Vec3(rec709[Int(rgba[index])], rec709[Int(rgba[index + 1])], rec709[Int(rgba[index + 2])])
        }
    }

    private static func bin(_ color: Vec3) -> Int {
        let xyz = color * Double(coverageSide)
        let r = min(coverageSide - 1, Int(xyz.x)), g = min(coverageSide - 1, Int(xyz.y))
        let b = min(coverageSide - 1, Int(xyz.z))
        return (b * coverageSide + g) * coverageSide + r
    }

    private static func meanAbsolute(_ value: Vec3) -> Double {
        (abs(value.x) + abs(value.y) + abs(value.z)) / 3
    }

    /// A low-degree, regularized displacement from the identity provides a
    /// smoothly varying prior even where no corresponding pixels were observed.
    private static func basis(_ rgb: Vec3) -> [Double] {
        let v = rgb * 2 - unit
        return [1, v.x, v.y, v.z, v.x*v.x, v.y*v.y, v.z*v.z, v.x*v.y, v.x*v.z, v.y*v.z]
    }

    private static func evaluate(_ coefficients: [Vec3], _ input: Vec3) -> Vec3 {
        let terms = basis(input)
        return coefficients.indices.reduce(input) { $0 + coefficients[$1] * terms[$1] }
    }

    private static func polynomial(_ training: [Pair]) -> [Vec3] {
        let terms = 10
        var normal = Array(repeating: Array(repeating: 0.0, count: terms), count: terms)
        var rhs = [Vec3](repeating: .zero, count: terms)
        for sample in training {
            let features = basis(sample.input)
            let delta = sample.output - sample.input
            for i in 0..<terms {
                rhs[i] += delta * features[i]
                for j in i..<terms { normal[i][j] += features[i] * features[j] }
            }
        }
        let count = Double(training.count)
        for i in 0..<terms {
            // Ridge regression keeps poorly observed directions near the identity
            // and penalizes higher-order extrapolation more strongly.
            normal[i][i] += count * (i == 0 ? 0.00001 : i < 4 ? 0.0003 : 0.001)
            for j in 0..<i { normal[i][j] = normal[j][i] }
        }
        // The regularized Gram matrix is positive definite, so elimination
        // without pivoting is safe here (the penalty gives every term mass).
        for i in 0..<terms {
            let pivot = normal[i][i]
            for j in i..<terms { normal[i][j] /= pivot }
            rhs[i] /= pivot
            for row in 0..<terms where row != i {
                let factor = normal[row][i]
                for j in i..<terms { normal[row][j] -= factor * normal[i][j] }
                rhs[row] -= rhs[i] * factor
            }
        }
        return rhs
    }

    private struct Corner {
        let index: Int
        let weight: Double
    }

    private struct Observation {
        let corners: [Corner]
        let difference: Vec3
        let weight: Double
    }

    private static func stencil(_ input: Vec3) -> [Corner] {
        let side = residualSide
        let scaled = input * Double(side - 1)
        let x = min(side - 2, Int(scaled.x)), y = min(side - 2, Int(scaled.y)), z = min(side - 2, Int(scaled.z))
        let fraction = scaled - Vec3(Double(x), Double(y), Double(z))
        var corners = [Corner]()
        corners.reserveCapacity(8)
        for dz in 0...1 {
            for dy in 0...1 {
                for dx in 0...1 {
                    let wx = dx == 0 ? 1 - fraction.x : fraction.x
                    let wy = dy == 0 ? 1 - fraction.y : fraction.y
                    let wz = dz == 0 ? 1 - fraction.z : fraction.z
                    corners.append(Corner(index: ((z + dz) * side + y + dy) * side + x + dx, weight: wx * wy * wz))
                }
            }
        }
        return corners
    }

    /// Optimize a coarse correction field by least squares with an adjacency
    /// smoothness penalty. A shrinkage penalty makes unsupported corrections
    /// fade toward the global polynomial instead of extending noise indefinitely.
    private static func residuals(_ training: [Pair], model: [Vec3]) -> [Vec3] {
        let side = residualSide, size = side * side * side
        let observations = training.map { sample -> Observation in
            let difference = sample.output - evaluate(model, sample.input)
            // Mild Huber weighting limits the influence of isolated bad pixels.
            let weight = min(1, 0.12 / max(0.12, meanAbsolute(difference)))
            return Observation(corners: stencil(sample.input), difference: difference, weight: weight)
        }
        let smoothness = max(0.02, Double(training.count) / Double(size) * 0.015)
        let shrinkage = smoothness * 0.02
        var edges = [(Int, Int)]()
        for z in 0..<side {
            for y in 0..<side {
                for x in 0..<side {
                    let i = (z * side + y) * side + x
                    if x + 1 < side { edges.append((i, i + 1)) }
                    if y + 1 < side { edges.append((i, i + side)) }
                    if z + 1 < side { edges.append((i, i + side * side)) }
                }
            }
        }
        var diagonal = [Double](repeating: shrinkage, count: size)
        var rhs = [Vec3](repeating: .zero, count: size)
        for (i, j) in edges {
            diagonal[i] += smoothness
            diagonal[j] += smoothness
        }
        for observation in observations {
            for corner in observation.corners {
                diagonal[corner.index] += observation.weight * corner.weight * corner.weight
                rhs[corner.index] += observation.difference * (observation.weight * corner.weight)
            }
        }
        func multiply(_ vector: [Vec3]) -> [Vec3] {
            var product = vector.map { $0 * shrinkage }
            for (i, j) in edges {
                let delta = (vector[i] - vector[j]) * smoothness
                product[i] += delta
                product[j] -= delta
            }
            for observation in observations {
                var value = Vec3.zero
                for corner in observation.corners { value += vector[corner.index] * corner.weight }
                for corner in observation.corners { product[corner.index] += value * (corner.weight * observation.weight) }
            }
            return product
        }
        func dot(_ a: [Vec3], _ b: [Vec3]) -> Double {
            a.indices.reduce(0) { $0 + (a[$1] * b[$1]).sum() }
        }
        // Diagonally preconditioned conjugate gradients; all three independent
        // colour channels share the same positive definite normal matrix.
        var solution = [Vec3](repeating: .zero, count: size)
        var residual = rhs
        var direction = zip(residual, diagonal).map { $0 / $1 }
        var energy = dot(residual, direction)
        let tolerance = max(energy * 0.00000001, 1e-14)
        for _ in 0..<24 {
            guard energy > tolerance else { break }
            let product = multiply(direction)
            let scale = energy / dot(direction, product)
            for i in 0..<size {
                solution[i] += direction[i] * scale
                residual[i] -= product[i] * scale
            }
            let corrected = zip(residual, diagonal).map { $0 / $1 }
            let next = dot(residual, corrected)
            let beta = next / energy
            for i in 0..<size { direction[i] = corrected[i] + direction[i] * beta }
            energy = next
        }
        return solution
    }

    /// If an offset consistently explains the held-out colours better than
    /// the registered positions, the photos cannot be treated as aligned.
    private static func betterShift(predictions: [Vec3?], pairs: [Pair?], validation: [Int],
                                    width: Int, height: Int) -> Bool {
        for distance in [1, 2, 4, 8] {
            for dy in [-distance, 0, distance] {
                for dx in [-distance, 0, distance] where dx != 0 || dy != 0 {
                    var aligned = 0.0, shifted = 0.0, count = 0
                    for i in validation {
                        let x = i % width + dx, y = i / width + dy
                        guard x >= 0, x < width, y >= 0, y < height,
                              let predicted = predictions[i], let pair = pairs[i],
                              let neighbor = pairs[y * width + x] else { continue }
                        aligned += meanAbsolute(predicted - pair.output)
                        shifted += meanAbsolute(predicted - neighbor.output)
                        count += 1
                    }
                    if count * 2 >= validation.count, shifted < aligned * 0.7,
                       (aligned - shifted) / Double(count) > 0.003 { return true }
                }
            }
        }
        return false
    }
}
