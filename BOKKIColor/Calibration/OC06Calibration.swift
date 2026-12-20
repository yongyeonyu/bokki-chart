import Foundation
import CoreGraphics
import simd

/// The points in an analysis use the same orientation as its input image, with
/// (0, 0) at the top left and (1, 1) at the bottom right.
public enum OC06Guidance: String, Codable, Sendable {
    case notDetected, moveCloser, align, reduceGlare, refocus
    case adjustShutter, reduceExposure, retry, ready
}

public struct OC06Sample: Codable, Sendable {
    public let index: Int
    public let target: SIMD3<Double>
    public let observed: SIMD3<Double>
    public let validPixelCount: Int
    public let spread: Double
    public let linearVariance: SIMD3<Double>
}

public struct OC06ErrorMetrics: Codable, Sendable {
    public let mean: Double
    public let maximum: Double
}
public struct OC06Validation: Codable, Sendable {
    public let before: OC06ErrorMetrics
    public let after: OC06ErrorMetrics
    public let skinBefore: OC06ErrorMetrics
    public let skinAfter: OC06ErrorMetrics
    public let naturalBefore: OC06ErrorMetrics
    public let naturalAfter: OC06ErrorMetrics
}

/// A candidate describes nominal screen sRGB values and color-managed, linear
/// sRGB camera observations. A caller must obtain user approval before applying.
public struct OC06Candidate: Codable, Sendable {
    public let chartVersion: String
    public let gains: SIMD3<Double>
    public let toneInput: [Double]
    public let toneOutput: [Double]
    public let matrixRows: [SIMD3<Double>]
    public let strength: Double
    public let validation: OC06Validation
    public let confidence: Double

    public func correct(_ rgb: SIMD3<Double>) -> SIMD3<Double> {
        guard matrixRows.count == 3, toneInput.count >= 2, toneInput.count == toneOutput.count,
              zip(toneInput,toneInput.dropFirst()).allSatisfy({ $1 > $0 }),
              strength.isFinite, strength >= 0, strength <= 1 else { return rgb }
        let transformed = tone(rgb)
        let output = SIMD3(simd_dot(matrixRows[0], transformed),
                           simd_dot(matrixRows[1], transformed),
                           simd_dot(matrixRows[2], transformed))
        return simd_clamp(rgb + strength * (output - rgb), .zero, SIMD3(repeating: 1))
    }

    fileprivate func tone(_ rgb: SIMD3<Double>) -> SIMD3<Double> {
        let balanced = rgb * gains
        let luminance = OC06Calibration.luma(balanced)
        guard luminance > 0.000001 else { return .zero }
        let index = toneInput.indices.dropLast().first { luminance < toneInput[$0 + 1] }
            ?? toneInput.count - 2
        let fraction = max(0, min(1, (luminance - toneInput[index]) /
                                     (toneInput[index + 1] - toneInput[index])))
        let value = toneOutput[index] + fraction * (toneOutput[index + 1] - toneOutput[index])
        return balanced * (value / luminance)
    }
}

/// A manually placed circular ROI gives only nominal neutral/exposure
/// observations. It never verifies chart version or supplies a correction.
public struct OC06CentralDiagnosis: Sendable {
    public let samples: [OC06Sample]
    public let whiteClipped: Bool
    /// Positive values mean middle gray appears brighter than nominal screen gray.
    public let middleGrayExposureEV: Double
    public let middleGrayRGB: SIMD3<Double>
}

public struct OC06Analysis: Sendable {
    public let detected: Bool
    /// Outer chart corners in canonical order: top-left, top-right, bottom-right, bottom-left.
    public let corners: [CGPoint]
    public let center: CGPoint?
    public let guidance: OC06Guidance
    public let samples: [OC06Sample]
    public let candidate: OC06Candidate?
}

public enum OC06Calibration {
    // Same values and index order as docs/print/one-chart-06.mjs.
    public static let targets: [SIMD3<Double>] = [
        0xDB493F,0xEC8739,0xE6BD3D,0x49AB66,0xB64480,0x814FC3,0x4B64CD,0x32AFB6,
        0x272727,0x414141,0x555555,0x686868,0x898989,0xA9A9A9,0xCECECE,0xEEEEEE,
        0x58362D,0x925346,0xC87D69,0xF1BAAA,0x573C24,0x8B603B,0xC28B57,0xE9C398,
        0x607C43,0x9EAD5B,0xB09058,0x77543D,0x345178,0x6DA6DA,0x41969A,0x275851,
        0xFFFFFF,0xBBBBBB,0x767676,0x414141,0x000000
    ].map { hex in
        SIMD3(linear(Double((hex >> 16) & 255) / 255),
              linear(Double((hex >> 8) & 255) / 255), linear(Double(hex & 255) / 255))
    }

    public static func analyze(_ image: CGImage) -> OC06Analysis {
        guard let pixels = Raster(image, maximumDimension: 1280),
              let geometry = locate(pixels) else {
            return OC06Analysis(detected: false, corners: [], center: nil,
                                guidance: .notDetected, samples: [], candidate: nil)
        }
        let map = geometry.map
        let corners = [Point(0,0), Point(1920,0), Point(1920,1080), Point(0,1080)]
            .map { pixels.normalized(map.project($0)) }
        let center = pixels.normalized(map.project(Point(960,540)))
        func result(_ guidance: OC06Guidance, _ samples: [OC06Sample] = [],
                    _ candidate: OC06Candidate? = nil) -> OC06Analysis {
            OC06Analysis(detected: true, corners: corners, center: center,
                         guidance: guidance, samples: samples, candidate: candidate)
        }
        // Ring widths are 30 reference pixels. Use their worst projected width,
        // including projective foreshortening, rather than chart bounding width.
        let ringWidth = (0..<16).map { index -> Double in
            let angle = Double(index) * .pi / 8
            let direction = Point(cos(angle), sin(angle))
            let origin = Point(960,540)
            return simd_length(map.project(origin + 160 * direction) -
                               map.project(origin + 130 * direction))
        }.min() ?? 0
        guard ringWidth >= 8 else { return result(.moveCloser) }
        let projected = [Point(0,0), Point(1920,0), Point(1920,1080), Point(0,1080)].map(map.project)
        let edges = (0..<4).map { projected[($0+1)%4]-projected[$0] }
        let lengths = edges.map { simd_length($0) }
        let severePerspective = abs(log(lengths[0]/lengths[2])) > log(1.7)
            || abs(log(lengths[1]/lengths[3])) > log(1.7)
            || (0..<4).contains { abs(simd_dot(edges[$0],edges[($0+1)%4]) /
                                          (lengths[$0]*lengths[($0+1)%4])) > 0.70 }
        guard !severePerspective, abs(center.x-0.5) < 0.25, abs(center.y-0.5) < 0.25,
              corners.allSatisfy({ $0.x > -0.02 && $0.x < 1.02 && $0.y > -0.02 && $0.y < 1.02 }) else {
            return result(.align)
        }
        guard let observations = sample(pixels, map: map) else { return result(.moveCloser) }
        let samples = observations.samples
        let gray = (8..<16).map { luma(samples[$0].observed) }
        let rings = (32..<37).map { luma(samples[$0].observed) }
        if encoded(rings[4]) > 0.20 || observations.background > 0.20 {
            return result(.reduceGlare, samples)
        }
        if observations.stripes { return result(.adjustShutter, samples) }
        if observations.variation > 0.32 { return result(.reduceGlare, samples) }
        if encoded(gray[0]) <= 0.025 { return result(.retry, samples) }
        if encoded(gray[7]) >= 0.989
            || samples[8..<16].contains(where: { simd_reduce_max($0.observed) >= 0.99 })
            || observations.clipped { return result(.reduceExposure, samples) }
        if geometry.gapContrast < 0.43 || observations.edgeContrast < 0.78
            || observations.variation > 0.13 { return result(.refocus, samples) }
        guard zip(gray, gray.dropFirst()).allSatisfy({ $1 - $0 > 0.002 }),
              zip(rings, rings.dropFirst()).allSatisfy({ $0 - $1 > 0.002 }) else {
            return result(.retry, samples)
        }
        let confidence = min(1, ringWidth / 18) * max(0, 1 - observations.variation)
        guard let candidate = fit(samples, confidence: confidence) else {
            return result(.retry, samples)
        }
        return result(.ready, samples, candidate)
    }

    /// Manually selected central ring: center uses top-left normalized image
    /// coordinates, radius is measured in original image pixels. A manual ROI
    /// can describe another object; do not use the result as chart identity.
    public static func centralDiagnosis(_ image: CGImage, center: CGPoint,
                                        outerRadiusPixels: Double) -> OC06CentralDiagnosis? {
        guard center.x.isFinite, center.y.isFinite, outerRadiusPixels.isFinite,
              (0...1).contains(center.x), (0...1).contains(center.y), outerRadiusPixels > 0,
              let pixels = Raster(image,maximumDimension: 1280) else { return nil }
        let origin = Point(center.x*Double(pixels.width),center.y*Double(pixels.height))
        let radius = outerRadiusPixels*Double(pixels.width)/Double(image.width)
        guard radius*30/160 >= 8, radius <= Double(max(pixels.width,pixels.height)),
              origin.x-radius >= 0, origin.y-radius >= 0,
              origin.x+radius < Double(pixels.width),origin.y+radius < Double(pixels.height) else { return nil }
        var values = Array(repeating: [RGB](),count: 5)
        for y in Int(origin.y-radius)...Int(origin.y+radius) {
            for x in Int(origin.x-radius)...Int(origin.x+radius) {
                let distance = simd_length(Point(Double(x)+0.5,Double(y)+0.5)-origin)*160/radius
                for (index,bounds) in [(0.0,40.0),(40,70),(70,100),(100,130),(130,160)].enumerated() {
                    if distance >= (index == 0 ? 0 : bounds.0+8) && distance < bounds.1-8 {
                        values[index].append(pixels.rgb(y*pixels.width+x))
                    }
                }
            }
        }
        guard values.allSatisfy({ $0.count >= 30 }) else { return nil }
        let samples = values.enumerated().map { summarize(index: $0+32,values:$1) }
        let levels = samples.map { luma($0.observed) }
        guard zip(levels,levels.dropFirst()).allSatisfy({ $0-$1 > 0.002 }),
              samples.allSatisfy({ $0.spread < 0.13 }), levels[2] > 0.001 else { return nil }
        let whites = values[0].filter { simd_reduce_max($0) >= 0.99 }.count
        return OC06CentralDiagnosis(samples: samples,
                                    whiteClipped: Double(whites)/Double(values[0].count) > 0.15,
                                    middleGrayExposureEV: log2(levels[2]/luma(targets[34])),
                                    middleGrayRGB: samples[2].observed)
    }

    fileprivate typealias RGB = SIMD3<Double>
    private typealias Point = SIMD2<Double>
    fileprivate static func luma(_ rgb: RGB) -> Double {
        simd_dot(rgb, RGB(0.2126,0.7152,0.0722))
    }
    private static func linear(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    private static func encoded(_ value: Double) -> Double {
        value <= 0.0031308 ? value * 12.92 : 1.055 * pow(max(0,value), 1/2.4) - 0.055
    }

    private struct Raster {
        let width: Int
        let height: Int
        let bytes: [UInt8]
        private static let linearTable = (0...255).map { linear(Double($0) / 255) }

        init?(_ image: CGImage, maximumDimension: Int) {
            let scale = min(1, Double(maximumDimension) / Double(max(image.width,image.height)))
            width = max(1, Int((Double(image.width) * scale).rounded()))
            height = max(1, Int((Double(image.height) * scale).rounded()))
            var storage = [UInt8](repeating: 0, count: width * height * 4)
            let w = width, h = height
            let ok = storage.withUnsafeMutableBytes { buffer -> Bool in
                guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                      let context = CGContext(data: buffer.baseAddress, width: w, height: h,
                                              bitsPerComponent: 8, bytesPerRow: w * 4, space: colorSpace,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { return nil }
            bytes = storage
        }

        func normalized(_ point: Point) -> CGPoint {
            CGPoint(x: point.x / Double(width), y: point.y / Double(height))
        }

        func pixel(_ point: Point) -> Int? {
            guard point.x.isFinite, point.y.isFinite,
                  point.x >= 0, point.y >= 0, point.x < Double(width), point.y < Double(height) else { return nil }
            return Int(point.y) * width + Int(point.x)
        }

        func rgb(_ index: Int) -> RGB {
            let position = index * 4
            return RGB(Self.linearTable[Int(bytes[position])],
                       Self.linearTable[Int(bytes[position + 1])],
                       Self.linearTable[Int(bytes[position + 2])])
        }

        func encodedLuma(_ index: Int) -> Double {
            let p = index * 4
            return (0.2126 * Double(bytes[p]) + 0.7152 * Double(bytes[p+1]) + 0.0722 * Double(bytes[p+2])) / 255
        }

        func light(_ point: Point) -> Double {
            guard let index = pixel(point) else { return -1 }
            return encodedLuma(index)
        }

        func neutral(_ index: Int) -> Bool {
            let p = index * 4
            let lo = min(bytes[p], bytes[p+1], bytes[p+2])
            let hi = max(bytes[p], bytes[p+1], bytes[p+2])
            return Double(hi - lo) < Double(hi) * 0.30 + 10
        }
    }

    private struct Component {
        let center: Point
        let size: Double
        let light: Double
    }
    private struct Marker {
        let center: Point
        let size: Double
        let dim: Point
    }

    private static func components(_ image: Raster, threshold: Double) -> [Component] {
        let w = image.width, h = image.height
        let maxSize = Double(max(w,h)) * 0.045
        var mask = (0..<(w*h)).map { image.encodedLuma($0) > threshold && image.neutral($0) }
        var output: [Component] = []
        for start in mask.indices where mask[start] {
            mask[start] = false
            var queue = [start]
            var head = 0
            var minX = w, minY = h, maxX = 0, maxY = 0
            var totalX = 0.0, totalY = 0.0, totalLight = 0.0
            while head < queue.count {
                let item = queue[head]; head += 1
                let x = item % w, y = item / w
                minX = min(minX,x); maxX = max(maxX,x)
                minY = min(minY,y); maxY = max(maxY,y)
                totalX += Double(x); totalY += Double(y)
                totalLight += image.encodedLuma(item)
                let neighbors = [x > 0 ? item-1 : -1, x < w-1 ? item+1 : -1,
                                 y > 0 ? item-w : -1, y < h-1 ? item+w : -1]
                for n in neighbors where n >= 0 && mask[n] {
                    mask[n] = false; queue.append(n)
                }
            }
            let bw = Double(maxX-minX+1), bh = Double(maxY-minY+1)
            let count = Double(queue.count)
            guard bw >= 3, bh >= 3, max(bw,bh) <= maxSize,
                  min(bw,bh) / max(bw,bh) > 0.40, count / (bw*bh) > 0.40 else { continue }
            output.append(Component(center: Point(totalX/count,totalY/count),
                                    size: sqrt(count), light: totalLight / count))
        }
        return output
    }

    private static func clockwise(_ points: [Point]) -> [Point] {
        let center = points.reduce(.zero,+) / Double(points.count)
        return points.sorted { atan2($0.y-center.y,$0.x-center.x) < atan2($1.y-center.y,$1.x-center.x) }
    }

    private static func cross(_ a: Point, _ b: Point) -> Double { a.x*b.y-a.y*b.x }

    private static func convex(_ points: [Point]) -> Bool {
        (0..<4).allSatisfy { cross(points[($0+1)%4]-points[$0], points[($0+2)%4]-points[($0+1)%4]) > 0 }
    }

    private static func findMarkers(_ image: Raster) -> [Marker] {
        var markers: [Marker] = []
        for threshold in [0.19,0.31,0.43] {
            let items = components(image, threshold: threshold)
            // Index small cells by image position. Nearby squares are the only
            // possible marker mates, even in a frame full of unrelated texture.
            let binSize = 32.0
            func bin(_ point: Point) -> SIMD2<Int> {
                SIMD2(Int(point.x/binSize), Int(point.y/binSize))
            }
            var buckets: [SIMD2<Int>:[Int]] = [:]
            for (index,item) in items.enumerated() {
                buckets[bin(item.center),default: []].append(index)
            }
            // A true marker has four isolated, similarly sized cells and a single dim cell.
            for (index, item) in items.enumerated() {
                let extent = Point(repeating: 2.55*item.size)
                let lower = bin(item.center-extent), upper = bin(item.center+extent)
                var nearby: [Int] = []
                for x in lower.x...upper.x {
                    for y in lower.y...upper.y { nearby += buckets[SIMD2(x,y)] ?? [] }
                }
                let neighbors = nearby.filter { other in
                    guard other != index else { return false }
                    let ratio = items[other].size / item.size
                    let distance = simd_length(items[other].center-item.center) / item.size
                    return ratio > 0.60 && ratio < 1.65 && distance > 0.75 && distance < 2.55
                }.sorted { simd_length(items[$0].center-item.center) < simd_length(items[$1].center-item.center) }
                let nearest = Array(neighbors.prefix(5))
                guard nearest.count >= 3 else { continue }
                for a in 0..<(nearest.count-2) {
                    for b in (a+1)..<(nearest.count-1) {
                        for c in (b+1)..<nearest.count {
                            let group = [item,items[nearest[a]],items[nearest[b]],items[nearest[c]]]
                            let points = clockwise(group.map(\.center))
                            guard convex(points) else { continue }
                            let sides = (0..<4).map { simd_length(points[($0+1)%4]-points[$0]) }
                            guard let short = sides.min(), let long = sides.max(),
                                  short/long > 0.49, short/item.size > 0.75,
                                  long/item.size < 1.9 else { continue }
                            let diagonals = [simd_length(points[2]-points[0]),simd_length(points[3]-points[1])]
                            guard diagonals.min()! > long * 1.03,
                                  diagonals.min()! / diagonals.max()! > 0.58 else { continue }
                            let sorted = group.sorted { $0.light < $1.light }
                            guard sorted[1].light - sorted[0].light > 0.10,
                                  sorted[3].light - sorted[1].light < 0.15,
                                  sorted[1].light > 0.42 else { continue }
                            let center = points.reduce(.zero,+) / 4
                            let size = group.map(\.size).reduce(0,+) / 4
                            if markers.contains(where: { simd_length($0.center-center) < 0.65 * size }) { continue }
                            markers.append(Marker(center: center,size: size,dim: sorted[0].center))
                        }
                    }
                }
            }
            if markers.count >= 4 { break }
        }
        return markers.sorted { $0.size > $1.size }.prefix(16).map { $0 }
    }

    private struct Homography {
        let values: [Double]
        init?(source: [Point], destination: [Point]) {
            var matrix: [[Double]] = []
            for (src,dst) in zip(source,destination) {
                let x = src.x, y = src.y, u = dst.x, v = dst.y
                matrix += [[x,y,1,0,0,0,-u*x,-u*y,u], [0,0,0,x,y,1,-v*x,-v*y,v]]
            }
            guard let result = solve(matrix) else { return nil }
            values = result
        }
        func project(_ p: Point) -> Point {
            let v = values
            let denominator = v[6]*p.x+v[7]*p.y+1
            return Point((v[0]*p.x+v[1]*p.y+v[2])/denominator,
                         (v[3]*p.x+v[4]*p.y+v[5])/denominator)
        }
    }
    private struct Geometry {
        let map: Homography
        let gapContrast: Double
        let score: Double
    }
    private static let markerCenters: [Point] = [Point(94,67),Point(1826,67),Point(1826,1013),Point(94,1013)]
    private static let markerDims: [Point] = [Point(-21,21),Point(-21,21),Point(21,21),Point(21,-21)]

    private static func locate(_ image: Raster) -> Geometry? {
        let markers = findMarkers(image)
        guard markers.count >= 4 else { return nil }
        var best: Geometry?
        for a in 0..<(markers.count-3) {
            for b in (a+1)..<(markers.count-2) {
                for c in (b+1)..<(markers.count-1) {
                    for d in (c+1)..<markers.count {
                        let group = [markers[a],markers[b],markers[c],markers[d]]
                        let points = clockwise(group.map(\.center))
                        guard convex(points) else { continue }
                        for rotation in 0..<4 {
                            let ordered = (0..<4).map { points[($0+rotation)%4] }
                            let width = (simd_length(ordered[1]-ordered[0])+simd_length(ordered[2]-ordered[3]))/2
                            let height = (simd_length(ordered[3]-ordered[0])+simd_length(ordered[2]-ordered[1]))/2
                            guard width/height > 1.18, width/height < 3.0,
                                  width > 110, height > 62,
                                  let map = Homography(source: markerCenters,destination: ordered) else { continue }
                            var contrast = 1.0, score = 0.0, valid = true
                            for i in 0..<4 {
                                let marker = group.min { simd_length($0.center-ordered[i]) < simd_length($1.center-ordered[i]) }!
                                let expected = map.project(markerCenters[i] + markerDims[i])
                                guard simd_length(expected-marker.dim) < marker.size * 0.52 else {
                                    valid = false; break
                                }
                                let white = [Point(-21,-21),Point(21,-21),Point(-21,21),Point(21,21)]
                                    .filter { $0 != markerDims[i] }
                                    .map { image.light(map.project(markerCenters[i]+$0)) }
                                let dim = image.light(expected), gap = image.light(map.project(markerCenters[i]))
                                guard white.min()! > dim+0.09, gap >= 0, dim > gap + 0.08 else {
                                    valid = false; break
                                }
                                contrast = min(contrast,white.min()!-gap)
                                score += white.min()!-dim
                            }
                            guard valid else { continue }
                            // Screen version and orientation must also match the central neutral
                            // geometry and the eight ascending gray window patches. These checks
                            // distinguish the chart from four coincidentally matching symbols.
                            let gray = (8..<16).map { index -> Double in
                                let x = [200.0,370.0,565.0,770.0][index%4]
                                let y = index < 12 ? 330.0 : 120.0
                                return image.light(map.project(Point(960+x,540-y)))
                            }
                            let ring = [0.0,55,85,115,145].map { image.light(map.project(Point(960+$0,540))) }
                            let grayPairs = zip(gray,gray.dropFirst()).filter { $1 > $0+0.015 }.count
                            let ringPairs = zip(ring,ring.dropFirst()).filter { $0 > $1+0.025 }.count
                            guard grayPairs >= 5, ringPairs >= 3 else { continue }
                            score += Double(grayPairs+ringPairs) * 0.2
                            let candidate = Geometry(map: map,gapContrast: contrast,score: score)
                            if best == nil || candidate.score > best!.score { best = candidate }
                        }
                    }
                }
            }
        }
        return best
    }

    private struct Observations {
        let samples: [OC06Sample]
        let variation: Double
        let stripes: Bool
        let clipped: Bool
        let background: Double
        let edgeContrast: Double
    }

    // Invert the actual PDF's monotone cubic Bézier y-coordinate, then evaluate x.
    private static func curveOffset(_ y: Double) -> Double {
        var low = 0.0, high = 1.0
        for _ in 0..<13 {
            let t = (low+high)/2, u = 1-t
            let value = 3*u*u*t*230 + 3*u*t*t*195 + t*t*t*450
            if value < y { low = t } else { high = t }
        }
        let t = (low+high)/2, u = 1-t
        return -40*u*u*u - 105*u*u*t + 105*u*t*t + 40*t*t*t
    }

    private static func patch(at point: Point, curve: Double) -> Int? {
        let x = abs(point.x-960), y = abs(point.y-540)
        let radius = hypot(x,y)
        // Five central masks. The center of every 30px ring is sampled; no
        // boundary, overlaid window, or near-boundary pixel can enter a mask.
        for (index, bounds) in [(0.0,40.0),(40,70),(70,100),(100,130),(130,160)].enumerated() {
            let inner = index == 0 ? 0 : bounds.0+8
            if radius >= inner && radius < bounds.1-8 { return index + 32 }
        }
        guard radius > 169 else { return nil }
        // Shape interior, including its rounded corners and inner 14px gaps.
        guard x > 27, x < 860, y > 27, y < 415 else { return nil }
        if y > 204 && y < 238 { return nil }
        let cornerX = max(0,abs(x-443.5)-376.5)
        let cornerY = max(0,abs(y-221)-154)
        guard hypot(cornerX,cornerY) < 40 else { return nil }

        for boundary in [274.0,469,664] {
            guard x < boundary+curve-9 || x > boundary+curve+23 else { return nil }
        }
        let outward: Int
        if x > 664+curve { outward = 3 }
        else if x > 469+curve { outward = 2 }
        else if x > 274+curve { outward = 1 }
        else { outward = 0 }
        let right = point.x > 960, bottom = point.y > 540
        let column = right ? outward : 3-outward
        let row = (y >= 228) == bottom ? 1 : 0
        return (bottom ? 16 : 0) + (right ? 8 : 0) + row*4 + column
    }

    private static func quantile(_ values: [Double], _ fraction: Double) -> Double {
        let sorted = values.sorted()
        return sorted[min(sorted.count-1, Int((Double(sorted.count-1)*fraction).rounded()))]
    }
    private static func median(_ values: [Double]) -> Double { quantile(values,0.5) }

    private static func summarize(index: Int,values: [RGB]) -> OC06Sample {
        let observed = RGB(median(values.map(\.x)),median(values.map(\.y)),median(values.map(\.z)))
        let channelSpreads = [
            values.map { encoded($0.x) }, values.map { encoded($0.y) }, values.map { encoded($0.z) }
        ].map { quantile($0,0.9)-quantile($0,0.1) }
        let mean = values.reduce(.zero,+) / Double(values.count)
        let variance = values.reduce(RGB.zero) { total,value in
            let difference = value-mean
            return total+difference*difference
        } / Double(values.count)
        return OC06Sample(index: index,target: targets[index],observed: observed,
                          validPixelCount: values.count,spread: channelSpreads.max()!,linearVariance: variance)
    }

    private static func sample(_ image: Raster, map: Homography) -> Observations? {
        var indices = Array(repeating: Set<Int>(),count: 37)
        var rows = Array(repeating: [Int:[Double]](),count: 37)
        var columns = rows
        for y in stride(from: 2, to: 1080, by: 5) {
            let curve = curveOffset(abs(Double(y)-540))
            for x in stride(from: 2, to: 1920, by: 5) {
                let point = Point(Double(x),Double(y))
                guard let patch = patch(at: point,curve: curve),
                      let index = image.pixel(map.project(point)),
                      indices[patch].insert(index).inserted else { continue }
                let luminance = image.encodedLuma(index)
                rows[patch][y,default: []].append(luminance)
                columns[patch][x,default: []].append(luminance)
            }
        }
        guard indices.allSatisfy({ $0.count >= 30 }) else { return nil }
        var allSamples: [OC06Sample] = []
        var clipped = false, stripes = false
        func oscillates(_ groups: [Int:[Double]]) -> Bool {
            let levels = groups.sorted { $0.key < $1.key }.compactMap { _, values in
                values.count >= 5 ? median(values) : nil
            }
            guard levels.count >= 12 else { return false }
            let differences = zip(levels,levels.dropFirst()).map { $1-$0 }.filter { abs($0) > 0.025 }
            let reversals = zip(differences,differences.dropFirst()).filter { $0*$1 < 0 }.count
            return reversals >= 3 && quantile(levels,0.9)-quantile(levels,0.1) > 0.075
        }
        for index in indices.indices {
            let values = indices[index].map { image.rgb($0) }
            if index < 32 || (33...35).contains(index) {
                let clipCount = values.filter { simd_reduce_max($0) >= 0.99 || simd_reduce_min($0) < 0.0005 }.count
                clipped = clipped || Double(clipCount)/Double(values.count) > 0.15
            }
            if index < 32 && (oscillates(rows[index]) || oscillates(columns[index])) { stripes = true }
            allSamples.append(summarize(index: index,values: values))
        }
        let background = [Point(960,100),Point(960,980),Point(50,540),Point(1870,540),
                          Point(960,350),Point(960,730)]
            .map { image.light(map.project($0)) }.max() ?? 1
        // Measure edge contrast in narrow bands just inside adjacent rings, as a
        // proportion of their observed center-to-center contrast.
        var edgeRatios: [Double] = []
        let boundaries = [40.0,70,100,130]
        for angleIndex in 0..<8 {
            let angle = Double(angleIndex) * Double.pi / 4
            let direction = Point(cos(angle),sin(angle)), center = Point(960,540)
            for (index,boundary) in boundaries.enumerated() {
                let delta = image.light(map.project(center+direction*(boundary-5))) -
                            image.light(map.project(center+direction*(boundary+5)))
                let expected = encoded(luma(allSamples[32+index].observed)) -
                               encoded(luma(allSamples[33+index].observed))
                if expected > 0.07 { edgeRatios.append(delta/expected) }
            }
        }
        let edge = edgeRatios.isEmpty ? 0 : median(edgeRatios)
        return Observations(samples: allSamples,variation: allSamples.map(\.spread).max()!,
                            stripes: stripes,clipped: clipped,background: background,edgeContrast: edge)
    }

    /// Gaussian elimination with partial pivoting, used for the projective
    /// transform and the regularized color fit.
    private static func solve(_ rows: [[Double]]) -> [Double]? {
        var matrix = rows
        let n = matrix.count
        for i in 0..<n {
            let pivot = (i..<n).max { abs(matrix[$0][i]) < abs(matrix[$1][i]) }!
            guard abs(matrix[pivot][i]) > 0.0000001 else { return nil }
            matrix.swapAt(i,pivot)
            let scale = matrix[i][i]
            for j in i...n { matrix[i][j] /= scale }
            for j in 0..<n where j != i {
                let factor = matrix[j][i]
                for k in i...n { matrix[j][k] -= factor*matrix[i][k] }
            }
        }
        let result = matrix.map { $0[n] }
        return result.allSatisfy(\.isFinite) ? result : nil
    }

    private static func fit(_ samples: [OC06Sample], confidence: Double) -> OC06Candidate? {
        let reference = samples[34]
        guard simd_reduce_min(reference.observed) > 0.025 else { return nil }
        let gains = reference.target / reference.observed
        guard simd_reduce_min(gains) > 0.35, simd_reduce_max(gains) < 3 else { return nil }
        // Neutral gray anchors only. White/black are endpoints and their camera
        // readings are not used as tone anchors.
        let anchors = (8..<16).map { (luma(samples[$0].observed*gains),luma(samples[$0].target)) }
        guard zip(anchors,anchors.dropFirst()).allSatisfy({ $1.0-$0.0 > 0.0001 }),
              anchors.first!.0 > 0, anchors.last!.0 < 1.5 else { return nil }
        let toneInput = [0.0] + anchors.map { $0.0 } + [max(1,anchors.last!.0+0.05)]
        let toneOutput = [0.0] + anchors.map { $0.1 } + [1]
        let identity = [RGB(1,0,0),RGB(0,1,0),RGB(0,0,1)]
        let empty = OC06ErrorMetrics(mean: 0,maximum: 0)
        let emptyReport = OC06Validation(before: empty,after: empty,skinBefore: empty,skinAfter: empty,
                                          naturalBefore: empty,naturalAfter: empty)
        let preliminary = OC06Candidate(chartVersion: "OC-06",gains: gains,toneInput: toneInput,
                                        toneOutput: toneOutput,matrixRows: identity,strength: 1,
                                        validation: emptyReport,confidence: confidence)
        // Chromatic targets fit a bounded linear transform; all eight skin
        // targets and six natural targets are held out for independent verification.
        let training = Array(0..<8) + [24,29]
        let regularization = 0.012
        var matrixRows: [RGB] = []
        for channel in 0..<3 {
            var system = Array(repeating: Array(repeating: 0.0,count: 4),count: 3)
            for i in 0..<3 {
                for j in 0..<3 {
                    system[i][j] = (i == j ? regularization : 0) + training.reduce(0) { sum,index in
                        let value = preliminary.tone(samples[index].observed)
                        return sum+value[i]*value[j]
                    }
                }
                system[i][3] = (i == channel ? regularization : 0) + training.reduce(0) { sum,index in
                    let value = preliminary.tone(samples[index].observed)
                    return sum+value[i]*samples[index].target[channel]
                }
            }
            // Preserve neutral balance by normalizing the row sum.
            guard let row = solve(system) else { return nil }
            let sum = row.reduce(0,+)
            guard sum > 0.50, sum < 1.5 else { return nil }
            let normalized = RGB(row[0],row[1],row[2])/sum
            guard simd_reduce_min(normalized) > -0.60,simd_reduce_max(normalized) < 1.75 else { return nil }
            matrixRows.append(normalized)
        }
        let skin = Array(16..<24), natural = [25,26,27,28,30,31]
        let evaluation = Array(0..<32)
        func metrics(_ indices: [Int], transform: (RGB)->RGB) -> OC06ErrorMetrics {
            let errors = indices.map { deltaE2000(transform(samples[$0].observed),samples[$0].target) }
            return OC06ErrorMetrics(mean: errors.reduce(0,+)/Double(errors.count),maximum: errors.max() ?? 0)
        }
        let before = metrics(evaluation) { $0 }
        let skinBefore = metrics(skin) { $0 }
        let naturalBefore = metrics(natural) { $0 }
        // Already accurate input retains identity instead of introducing noise.
        let strengths = before.mean < 0.75 ? [0.0,0.25] : [1.0,0.75,0.5,0.25]
        var best: OC06Candidate?
        for strength in strengths {
            let provisional = OC06Candidate(chartVersion: "OC-06",gains: gains,toneInput: toneInput,
                                             toneOutput: toneOutput,matrixRows: matrixRows,strength: strength,
                                             validation: emptyReport,confidence: confidence)
            let after = metrics(evaluation,transform: provisional.correct)
            let skinAfter = metrics(skin,transform: provisional.correct)
            let naturalAfter = metrics(natural,transform: provisional.correct)
            let orderedSkin = [16,20].allSatisfy { start in
                let levels = (start..<(start+4)).map { luma(provisional.correct(samples[$0].observed)) }
                return zip(levels,levels.dropFirst()).allSatisfy { $1 > $0 }
            }
            guard orderedSkin, after.mean <= before.mean+0.00001,
                  skinAfter.mean <= skinBefore.mean+0.00001, skinAfter.maximum <= skinBefore.maximum+0.00001,
                  naturalAfter.mean <= naturalBefore.mean+0.00001 else { continue }
            let report = OC06Validation(before: before,after: after,skinBefore: skinBefore,skinAfter: skinAfter,
                                        naturalBefore: naturalBefore,naturalAfter: naturalAfter)
            let candidate = OC06Candidate(chartVersion: "OC-06",gains: gains,toneInput: toneInput,
                                         toneOutput: toneOutput,matrixRows: matrixRows,strength: strength,
                                         validation: report,confidence: confidence)
            if best == nil || after.mean < best!.validation.after.mean { best = candidate }
        }
        return best
    }

    private static func lab(_ rgb: RGB) -> RGB {
        let x = simd_dot(rgb,RGB(0.4124564,0.3575761,0.1804375))/0.95047
        let y = simd_dot(rgb,RGB(0.2126729,0.7151522,0.0721750))
        let z = simd_dot(rgb,RGB(0.0193339,0.1191920,0.9503041))/1.08883
        func f(_ t: Double) -> Double {
            t > 216.0/24389 ? pow(t,1.0/3) : (24389.0/27*t+16)/116
        }
        return RGB(116*f(y)-16,500*(f(x)-f(y)),200*(f(y)-f(z)))
    }

    /// CIEDE2000, D65 Lab, unit weighting factors.
    public static func deltaE2000(_ lhs: SIMD3<Double>, _ rhs: SIMD3<Double>) -> Double {
        let first = lab(lhs), second = lab(rhs)
        let c1 = hypot(first.y,first.z), c2 = hypot(second.y,second.z)
        let cMean = (c1+c2)/2
        let cPower = pow(cMean,7)
        let g = 0.5*(1-sqrt(cPower/(cPower+pow(25,7))))
        let a1 = (1+g)*first.y, a2 = (1+g)*second.y
        let p1 = hypot(a1,first.z), p2 = hypot(a2,second.z)
        func hue(_ a: Double,_ b: Double) -> Double {
            let degrees = atan2(b,a)*180/Double.pi
            return degrees < 0 ? degrees+360 : degrees
        }
        func radians(_ degrees: Double) -> Double { degrees*Double.pi/180 }
        let h1 = hue(a1,first.z),h2 = hue(a2,second.z)
        let dL = second.x-first.x,dC = p2-p1
        var dh = h2-h1
        if p1*p2 == 0 { dh = 0 }
        else if dh > 180 { dh -= 360 }
        else if dh < -180 { dh += 360 }
        let dH = 2*sqrt(p1*p2)*sin(radians(dh/2))
        let meanL = (first.x+second.x)/2,meanC = (p1+p2)/2
        var meanH = (h1+h2)/2
        if p1*p2 == 0 { meanH = h1+h2 }
        else if abs(h1-h2) > 180 { meanH += h1+h2 < 360 ? 180 : -180 }
        let t = 1-0.17*cos(radians(meanH-30))+0.24*cos(radians(2*meanH))
            + 0.32*cos(radians(3*meanH+6))-0.20*cos(radians(4*meanH-63))
        let lSquare = pow(meanL-50,2)
        let sl = 1+0.015*lSquare/sqrt(20+lSquare)
        let sc = 1+0.045*meanC,sh = 1+0.015*meanC*t
        let theta = 30*exp(-pow((meanH-275)/25,2))
        let power = pow(meanC,7)
        let rt = -2*sqrt(power/(power+pow(25,7)))*sin(radians(2*theta))
        let l = dL/sl,c = dC/sc,h = dH/sh
        return sqrt(max(0,l*l+c*c+h*h+rt*c*h))
    }
}
