import Foundation
import CoreImage.CIFilterBuiltins

// Decode each array member in isolation. A malformed or future entry must not
// make the rest of the catalogue or a user's bookmarks disappear.
private struct DecodedRow<Row: Decodable>: Decodable {
    let value: Row?
    init(from decoder: Decoder) throws { value = try? Row(from: decoder) }
}

struct CityLook: Decodable, Identifiable {
    let id, name, group: String
    let levels: [[Int]]

    static let library: [Self] = {
        guard let url = Bundle.main.url(forResource: "LookPalette", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([DecodedRow<Self>].self, from: data) else { return [] }
        return validated(rows.compactMap { $0.value })
    }()

    // Mirrors CameraLUTPresets.currentIdentifier for previously stored choices.
    // Never guess a replacement for an unknown or unsupported city.
    static let previousIDs = [
        "shotguide-lisbon_polaroid": "shotguide-porto_film",
        "shotguide-quebec_autumn": "shotguide-kyoto_film",
        "shotguide-hong_kong_street": "shotguide-tokyo_street",
        "shotguide-hong_kong_90s": "shotguide-hanoi_90s"
    ]
    private static let byID = Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0) })

    static func resolve(_ id: String) -> Self? { byID[previousIDs[id] ?? id] }

    // Only offer looks that Filter can parse at every strength. Ambiguous IDs
    // cannot reliably identify the patches shown on the slate.
    static func validated(_ looks: [Self]) -> [Self] {
        let counts = Dictionary(grouping: looks, by: \.id)
        return looks.filter { look in
            counts[look.id]?.count == 1 && previousIDs[look.id] == nil &&
            !look.name.isEmpty && !look.group.isEmpty && look.levels.count == 11 &&
            look.levels.allSatisfy { $0.count == 24 && $0.allSatisfy { (0...0xFFFFFF).contains($0) } } &&
            look.payload(camera: .pocket, log: true, level: 10) != nil
        }
    }

    // Keep the wire allowlist independent of any future preview-only cities.
    static let adaptiveIDs: Set<String> = [
        "shotguide-summer_platform", "shotguide-otaru_snow", "shotguide-jeonju_table",
        "shotguide-golden_years_film", "shotguide-tokyo_street"
    ]

    func payload(camera: Osmo, log: Bool, level: Int, adaptive: Bool = false) -> String? {
        guard (0...10).contains(level), id.hasPrefix("shotguide-"), id.count > 10,
              id.dropFirst(10).utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 })
        else { return nil }
        let version = adaptive && !log && level > 0 && Self.adaptiveIDs.contains(id) ? 2 : 1
        let code = "BOKKI:\(version):\(camera.rawValue):\(log ? "M" : "N"):\(level):\(id)"
        return code.utf8.count <= 100 ? code : nil
    }

    // The first row is a shortlist; the full library stays in Filter's group order.
    static let vintage = ["golden_years_film", "manila_digicam", "hanoi_90s", "gunsan_vintage",
                          "faded_memories", "kyoto_film", "porto_film", "barcelona_kodachrome"]
        .compactMap { file in library.first { $0.id == "shotguide-" + file } }
}

enum Osmo: String, CaseIterable, Codable {
    case pocket = "P3", action = "A6"
    var name: String { self == .pocket ? "Osmo Pocket 3" : "Osmo Action 6" }
    var file: String { self == .pocket ? "Pocket3-DLogM-709.cube" : "Action6-DLogM-709.cube" }
    var downloadName: String {
        switch self {
        case .pocket: return "DJI OSMO Pocket 3 D-Log M to Rec.709 V1.cube"
        case .action: return "DJI OSMO Action 6 D-LogM to Rec.709 LUT-11.17.cube"
        }
    }
    var download: URL {
        URL(string: self == .pocket ? "https://www.dji.com/downloads/softwares/osmo-pocket-3-dlog-to-rec709"
                                   : "https://www.dji.com/downloads/softwares/dji-osmo-action-6-d-log-m-to-rec-709-lut")!
    }
}

struct LookRecipe: Codable, Equatable, Identifiable {
    let camera: Osmo
    let log: Bool
    let city: String
    let level: Int

    var look: CityLook? { CityLook.resolve(city) }
    var id: String { "\(camera.rawValue):\(log):\(level):\(city)" }

    static func saved(in data: Data) -> [Self] {
        guard let rows = try? JSONDecoder().decode([DecodedRow<Self>].self, from: data) else { return [] }
        var seen = Set<String>()
        return rows.compactMap { row in
            guard let item = row.value, let recipe = item.current,
                  seen.insert(recipe.id).inserted else { return nil }
            return recipe
        }
    }

    private var current: Self? {
        guard (0...10).contains(level), let look else { return nil }
        return Self(camera: camera, log: log, city: look.id, level: level)
    }

    func toggled(in data: Data) -> Data {
        guard let current else { return data }
        // Retain entries from versions with other cameras or fields when editing
        // this list. A malformed entry must not turn a toggle into a full reset.
        // Empty storage means first use. Preserve an unreadable or newer envelope
        // instead of replacing the entire library with one new bookmark.
        let source = data.isEmpty ? Data("[]".utf8) : data
        guard let raw = try? JSONSerialization.jsonObject(with: source) as? [Any],
              let rows = try? JSONDecoder().decode([DecodedRow<Self>].self, from: source),
              rows.count == raw.count else { return data }
        var kept = raw.enumerated().compactMap { index, item in
            rows[index].value?.current == current ? nil : item
        }
        if kept.count == raw.count {
            guard let bytes = try? JSONEncoder().encode(current),
                  let item = try? JSONSerialization.jsonObject(with: bytes) else { return data }
            kept.insert(item, at: 0)
        }
        return (try? JSONSerialization.data(withJSONObject: kept)) ?? data
    }
}

/// Freeze one selection for the QR and its guide, even if another window changes defaults.
struct LookHandoff: Identifiable {
    static let filterURL = URL(string: "bokkifilter://chart")!
    let camera: Osmo
    let log: Bool
    let look: CityLook
    let level: Int
    let id: String

    var adaptive: Bool { id.hasPrefix("BOKKI:2:") }

    init?(_ recipe: LookRecipe, adaptive: Bool = false) {
        guard let look = recipe.look,
              let code = look.payload(camera: recipe.camera, log: recipe.log, level: recipe.level, adaptive: adaptive)
        else { return nil }
        camera = recipe.camera
        log = recipe.log
        self.look = look
        level = recipe.level
        id = code
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])
    func qrImage() -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(id.utf8)
        filter.correctionLevel = "Q"
        guard let image = filter.outputImage else { return nil }
        return Self.context.createCGImage(image, from: image.extent)
    }
}
