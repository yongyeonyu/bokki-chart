import Foundation
import CryptoKit

struct PhotoLookCube: Hashable {
    let side: Int
    let values: [Vec3]

    enum Invalid: LocalizedError {
        case input, domain, name, profile, verification
        var errorDescription: String? {
            switch self {
            case .input: tr("유효한 3D .cube 파일을 선택하세요.")
            case .domain: tr("0–1 입력 범위와 SDR 출력 범위가 필요합니다.")
            case .name: tr("선택한 기종의 DJI 원본 변환 파일이 필요합니다.")
            case .profile: tr("입력 프로필과 변환 이력 확인이 필요합니다.")
            case .verification: tr("LUT 검증에 실패했습니다.")
            }
        }
    }

    static func parse(_ data: Data) throws -> Self {
        guard data.count < 32_000_000, let text = String(data: data, encoding: .utf8) else { throw Invalid.input }
        var side: Int?
        var minimumSeen = false, maximumSeen = false
        var values: [Vec3] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .trimmingCharacters(in: .whitespaces)
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard let first = fields.first else { continue }
            if first == "TITLE" { continue }
            if first == "LUT_3D_SIZE" {
                guard side == nil, values.isEmpty, fields.count == 2,
                      let size = Int(fields[1]), (2...65).contains(size) else { throw Invalid.input }
                side = size
                values.reserveCapacity(size * size * size)
                continue
            }
            if first == "DOMAIN_MIN" || first == "DOMAIN_MAX" {
                let isMin = first == "DOMAIN_MIN"
                guard values.isEmpty, fields.count == 4, !(isMin ? minimumSeen : maximumSeen),
                      fields.dropFirst().allSatisfy({ Double($0) == (isMin ? 0 : 1) }) else { throw Invalid.domain }
                if isMin { minimumSeen = true } else { maximumSeen = true }
                continue
            }
            guard let side, fields.count == 3, values.count < side * side * side else { throw Invalid.input }
            let rgb = fields.compactMap { Double($0) }
            guard rgb.count == 3, rgb.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { throw Invalid.domain }
            values.append(Vec3(rgb[0], rgb[1], rgb[2]))
        }
        guard let side, values.count == side * side * side else { throw Invalid.input }
        return Self(side: side, values: values)
    }

    func sample(_ input: Vec3) -> Vec3 {
        let p = input.clamped(lowerBound: .zero, upperBound: Vec3(repeating: 1)) * Double(side - 1)
        let x = min(side - 2, Int(p.x)), y = min(side - 2, Int(p.y)), z = min(side - 2, Int(p.z))
        let f = p - Vec3(Double(x), Double(y), Double(z))
        func value(_ r: Int, _ g: Int, _ b: Int) -> Vec3 { values[(b * side + g) * side + r] }
        func mix(_ a: Vec3, _ b: Vec3, _ weight: Double) -> Vec3 { a * (1 - weight) + b * weight }
        let b0 = mix(mix(value(x,y,z), value(x+1,y,z), f.x), mix(value(x,y+1,z), value(x+1,y+1,z), f.x), f.y)
        let b1 = mix(mix(value(x,y,z+1), value(x+1,y,z+1), f.x), mix(value(x,y+1,z+1), value(x+1,y+1,z+1), f.x), f.y)
        return mix(b0, b1, f.z)
    }

    static func build(side: Int, transform: (Vec3) -> Vec3) -> Self {
        let d = Double(side - 1)
        var values: [Vec3] = []
        values.reserveCapacity(side * side * side)
        // .cube convention: red index varies fastest, then green, then blue.
        for b in 0..<side {
            for g in 0..<side {
                for r in 0..<side {
                    values.append(transform(Vec3(Double(r), Double(g), Double(b)) / d))
                }
            }
        }
        return Self(side: side, values: values)
    }

    func data(metadata: [String]) -> Data {
        let locale = Locale(identifier: "en_US_POSIX")
        var text = metadata.map { "# " + $0 }.joined(separator: "\n")
        text += "\nTITLE \"BOKKI Photo Look v1\"\nLUT_3D_SIZE \(side)\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n"
        for color in values {
            text += String(format: "%.8f %.8f %.8f\n", locale: locale, color.x, color.y, color.z)
        }
        return Data(text.utf8)
    }
}

enum PhotoLookInput: String, CaseIterable, Identifiable {
    case rec709, sRGB, pocket, action
    var id: Self { self }
    var camera: Osmo? {
        switch self {
        case .rec709, .sRGB: nil
        case .pocket: .pocket
        case .action: .action
        }
    }
    var title: String { self == .sRGB ? "sRGB · BOKKI Filter" : camera.map { $0.name + " · D-Log M" } ?? "Rec.709 / SDR" }
}

struct PhotoLookConversion {
    let camera: Osmo
    let name: String
    let sha256: String
    let cube: PhotoLookCube

    init(camera: Osmo, filename: String, data: Data) throws {
        // A matching name is required, but source authenticity and camera profile
        // still require explicit confirmation from the importing user.
        guard [camera.file, camera.downloadName].contains(filename),
              !String(decoding: data.prefix(4096), as: UTF8.self).contains("BOKKI Photo Look") else {
            throw PhotoLookCube.Invalid.name
        }
        self.camera = camera
        name = filename
        sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        cube = try PhotoLookCube.parse(data)
    }
}

struct PhotoLookLUT {
    let shadowTint: Vec3
    let middleTint: Vec3
    let highlightTint: Vec3
    let contrast: Double
    let brightness: Double
    let saturation: Double
    let tintStrength: Double
    private let grade: PhotoHueGrade?
    private let stored: StoredPhotoCube?
    private let amount: Double

    init?(chart: PatchChart) {
        guard chart.isPhotoLook, !chart.patches.isEmpty else { return nil }
        stored = chart.storedCube
        amount = chart.photoLookAmount ?? 1
        // The five illustrative rings are derived tones, not photo observations.
        let patches = chart.photoLookFormat == .one ? Array(chart.patches.prefix(32)) : chart.patches
        let colors = chart.photoSamples ?? patches.map { $0.spec.encoded(in: .rec709) }
        guard !colors.isEmpty else { return nil }
        guard colors.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return nil }
        let mean = colors.reduce(Vec3.zero, +) / Double(colors.count)
        func tint(near center: Double) -> Vec3 {
            var weighted = Vec3.zero
            var total = 0.0
            for rgb in colors {
                let weight = max(0, 1 - abs(PhotoLookChart.luma(rgb) - center) / 0.45)
                weighted += rgb * weight
                total += weight
            }
            let representative = total > 0 ? weighted / total : mean
            return representative - Vec3(repeating: PhotoLookChart.luma(representative))
        }
        shadowTint = tint(near: 0.17)
        middleTint = tint(near: 0.50)
        highlightTint = tint(near: 0.83)
        let levels = colors.map(PhotoLookChart.luma)
        grade = chart.photoLookVersion == 3 ? PhotoHueGrade(colors: colors, amount: chart.photoLookAmount ?? 1) : nil
        let adaptive = chart.photoLookVersion == 2 || grade != nil
        let chroma = colors.reduce(0.0) { $0 + $1.max() - $1.min() } / Double(colors.count)
        brightness = adaptive ? (PhotoLookChart.luma(mean) - 0.5) * 0.48 : 0
        saturation = adaptive ? min(1.2, 0.62 + 1.7 * chroma) : 1
        tintStrength = adaptive ? 0.52 : 0.20
        contrast = 0.85 + 0.2 * ((levels.max() ?? 0) - (levels.min() ?? 0))
    }

    func look(_ input: Vec3) -> Vec3 {
        if let stored { return stored.render(input, amount: amount) }
        // A mild global creative mapping. It preserves tonal order and applies
        // a photograph-derived cast; there is no measured camera transform.
        let tone = (input - Vec3(repeating: 0.5)) * contrast + Vec3(repeating: 0.5)
        let position = PhotoLookChart.luma(input)
        let phase = position < 0.5 ? position * 2 : (position - 0.5) * 2
        let weight = phase * phase * (3 - 2 * phase)
        let from = position < 0.5 ? shadowTint : middleTint
        let to = position < 0.5 ? middleTint : highlightTint
        let tint = from * (1 - weight) + to * weight
        if let grade {
            return grade.apply(input, tone: PhotoLookChart.luma(tone), cast: tint * tintStrength)
        }
        let chroma = input - Vec3(repeating: position)
        let adjustment = chroma * ((saturation - 1) * contrast) + Vec3(repeating: brightness)
        let result = tone + adjustment + tint * tintStrength
        return result.clamped(lowerBound: .zero, upperBound: Vec3(repeating: 1))
    }

    func export(input: PhotoLookInput, source: PhotoLookConversion?, confirmed: Bool, unlocked: Bool) throws -> Data {
        guard unlocked else { throw CocoaError(.fileWriteNoPermission) }
        guard confirmed, source?.camera == input.camera else { throw PhotoLookCube.Invalid.profile }
        if input.camera != nil && source == nil { throw PhotoLookCube.Invalid.profile }
        let profile: StoredPhotoCube.Profile = input == .sRGB ? .sRGB : .rec709
        let native = source == nil && stored?.profile == profile && amount == 1 ? stored?.cube : nil
        let side = native?.side ?? max(33, source?.cube.side ?? 0, stored?.cube.side ?? 0)
        let transform: (Vec3) -> Vec3 = { color in
            if let native { return native.sample(color) }
            if input == .sRGB {
                return StoredPhotoCube.convert(look(StoredPhotoCube.convert(color, to: .rec709)), to: .sRGB)
            }
            return look(source?.cube.sample(color) ?? color)
        }
        let cube = native ?? PhotoLookCube.build(side: side, transform: transform)
        var metadata = [
            "BOKKI Photo Look v1",
            "Purpose: creative look / " + (stored.map { $0.paired ? "photo pair" : "imported cube" } ?? "photo estimate"),
            "Input: \(input.title) / normalized full-range code values",
            "Output: " + profile.label + " / normalized full range",
            "Grid: \(side) / RGB red fastest",
            "Log conversion embedded: \(source == nil ? "no" : "yes")",
            "Order: \(source == nil ? profile.label + " input -> creative look" : "camera D-Log M -> imported Rec.709 conversion -> creative look")",
            "Pixel application: file only; not applied to media"
        ]
        if let source {
            metadata += ["Input conversion: \(source.name)", "Source SHA256: \(source.sha256)",
                         "Source and unconverted input profile confirmed by user; authenticity not independently verified"]
        }
        let result = cube.data(metadata: metadata)
        let parsed = try PhotoLookCube.parse(result)
        // Verify off-grid colors and neutral ramp against the intended transform.
        for i in 0...32 {
            let f = Double(i) / 32
            for sample in [Vec3(repeating: f), Vec3(f, 0.237, 0.839), Vec3(0.731, f, 0.193), Vec3(0.131, 0.683, f)] {
                let difference = parsed.sample(sample) - transform(sample)
                guard abs(difference.x) <= 0.03, abs(difference.y) <= 0.03, abs(difference.z) <= 0.03 else {
                    throw PhotoLookCube.Invalid.verification
                }
            }
        }
        return result
    }
}
