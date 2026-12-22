import Foundation

/// Normalized RGB lattice, red fastest. Store no source pixels or file metadata.
struct StoredPhotoCube: Codable, Hashable {
    enum Profile: String, CaseIterable, Codable {
        case rec709, sRGB
        var label: String { self == .rec709 ? "Rec.709" : "sRGB" }
    }
    let profile: Profile
    let cube: PhotoLookCube
    let paired: Bool
    private enum CodingKeys: String, CodingKey { case profile, side, rgb, paired }

    init(cube: PhotoLookCube, profile: Profile, paired: Bool) {
        self.cube = cube
        self.profile = profile
        self.paired = paired
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let n = try c.decode(Int.self, forKey: .side)
        guard (2...65).contains(n) else { throw PhotoLookCube.Invalid.input }
        let data = try c.decode(Data.self, forKey: .rgb)
        guard data.count == n*n*n*12 else { throw PhotoLookCube.Invalid.input }
        var values = [Vec3]()
        values.reserveCapacity(n*n*n)
        try data.withUnsafeBytes { bytes in
            func channel(_ i: Int) -> Double {
                Double(Float(bitPattern: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: i, as: UInt32.self))))
            }
            for i in stride(from: 0, to: bytes.count, by: 12) {
                let p = Vec3(channel(i), channel(i+4), channel(i+8))
                guard (0...1).contains(p.x), (0...1).contains(p.y), (0...1).contains(p.z) else {
                    throw PhotoLookCube.Invalid.domain
                }
                values.append(p)
            }
        }
        self.init(cube: PhotoLookCube(side: n, values: values),
                  profile: try c.decode(Profile.self, forKey: .profile),
                  paired: try c.decode(Bool.self, forKey: .paired))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(profile, forKey: .profile)
        try c.encode(paired, forKey: .paired)
        try c.encode(cube.side, forKey: .side)
        var bytes = [UInt32]()
        bytes.reserveCapacity(cube.values.count * 3)
        for p in cube.values {
            bytes.append(Float(p.x).bitPattern.littleEndian)
            bytes.append(Float(p.y).bitPattern.littleEndian)
            bytes.append(Float(p.z).bitPattern.littleEndian)
        }
        try c.encode(bytes.withUnsafeBytes { Data($0) }, forKey: .rgb)
    }

    static func convert(_ color: Vec3, to profile: Profile) -> Vec3 {
        func channel(_ value: Double) -> Double {
            switch profile {
            case .rec709: ColorMath.encodeRec709(ColorMath.decodeSRGB(value))
            case .sRGB: ColorMath.encodeSRGB(ColorMath.decodeRec709(value))
            }
        }
        return Vec3(channel(color.x), channel(color.y), channel(color.z))
    }

    func render(_ input: Vec3, amount: Double) -> Vec3 {
        guard amount > 0 else { return input }
        let result = profile == .rec709 ? cube.sample(input)
            : Self.convert(cube.sample(Self.convert(input, to: .sRGB)), to: .rec709)
        return input + (result - input) * amount
    }

    func chart(format: PhotoLookFormat, amount: Double, name: String, id: String) -> PatchChart {
        let one = format == .one
        let patches = PhotoLookChart.referenceColors(format).enumerated().map { index, rgb in
            Patch(name: String(index+1), spec: .encoded(render(rgb, amount: amount), space: .rec709))
        }
        return PatchChart(id: id, title: name, subtitle: format.title + " · " + profile.label,
                          rows: one ? 1 : 4, columns: one ? 37 : 6, patches: patches,
                          source: paired ? "photoPair" : "importedCube", photoLookFormat: format,
                          photoLookAmount: amount, storedCube: self)
    }
}
