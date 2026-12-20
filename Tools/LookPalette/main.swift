import CameraLUTRender
import CoreImage
import Foundation

// Run from the Chart repository root. Sample the display patches and the colour-only
// response for photo previews. Neither the renderer nor the source LUTs ship in Chart.
struct Chart: Decodable {
    struct Patch: Decodable { let values: [Double] }
    let patches: [Patch]
}
struct Look: Encodable { let id, name, group: String; let levels: [[Int]] }
struct FilterCatalog: Decodable {
    struct City: Decodable, Hashable { let id, name: String }
    let looks: [City]
}
// Keep the Chart picker usable on every device supported by Filter.
CameraLUTHighPerformance.setEnabled(false)
let catalogURL = URL(fileURLWithPath: "../BOKKI Filter/Shared/base-looks.json")
let catalog = try JSONDecoder().decode(FilterCatalog.self, from: Data(contentsOf: catalogURL))
let expected = catalog.looks.filter {
    !CameraLUTPresets.isPhotoOnly($0.id) && CameraLUTRecipe.recipe(forIdentifier: $0.id)?.isStepped != true
}
guard Set(catalog.looks.map(\.id)).count == catalog.looks.count, !expected.isEmpty else {
    throw NSError(domain: "LookPalette", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid Filter city catalog"])
}
let chart = try JSONDecoder().decode(Chart.self, from: Data(contentsOf: URL(fileURLWithPath: "BOKKIColor/Resources/Charts/cc24_after2014.json")))
let space = CGColorSpace(name: CGColorSpace.displayP3)!
var pixels = [UInt8]()
for patch in chart.patches {
    let v = patch.values
    let rgb = ColorSpec.lab(v[0], v[1], v[2]).code8(in: .displayP3)
    pixels += [UInt8(rgb.0),UInt8(rgb.1),UInt8(rgb.2),255]
}
let image = CIImage(bitmapData: Data(pixels), bytesPerRow: pixels.count, size: CGSize(width: 24, height: 1), format: .RGBA8, colorSpace: space)
let context = CIContext(options: [.cacheIntermediates: false])
let renderer = CameraLUTRenderer(context: context)
// Core Image's red-fastest cube order, in encoded Display P3. Sample each
// strength independently since the recipes are not necessarily linear blends.
func makeGrid(_ side: Int) -> CIImage {
    let width = side * side
    let count = width * side
    var coordinates = [Float]()
    for i in 0..<count {
        for value in [i % side, (i / side) % side, i / width] {
            coordinates.append(Float(value) / Float(side - 1))
        }
        coordinates.append(1)
    }
    return CIImage(bitmapData: coordinates.withUnsafeBytes { Data($0) },
                       bytesPerRow: width * 16, size: CGSize(width: width, height: side),
                       format: .RGBAf, colorSpace: space)
}
// The largest patch errors came from sharp colour transitions in these looks.
// Keep small grids for the others. No city recipe or camera transform is duplicated.
let grids = [17: makeGrid(17), 33: makeGrid(33), 49: makeGrid(49)]
func gridSize(_ id: String) -> Int {
    switch id {
    case "shotguide-las_vegas_flip", "shotguide-nice_azure": 49
    case "shotguide-miami_neon", "shotguide-berlin_gray", "shotguide-mokpo_moonlit", "shotguide-dublin_green": 33
    case "shotguide-summer_platform", "shotguide-otaru_snow", "shotguide-jeonju_table",
         "shotguide-golden_years_film", "shotguide-tokyo_street": 33
    default: 17
    }
}
var sensorPatches = [String: [[Int]]]()
var previews = [String: Data]()
let cubes = try CameraLUTPresets.load(cubesIn: URL(fileURLWithPath: "../BOKKI Cam/ShotGuide/LUTs", isDirectory: true))
var looks = [Look]()
for cube in cubes {
    let id = cube.descriptor.identifier
    guard let group = CameraLUTPresets.group(forIdentifier: id), !CameraLUTPresets.isPhotoOnly(id) else { continue }
    let prepared = try renderer.prepare(cube)
    func sample(_ key: String, sensor: CameraLUTSensorContext?) throws -> [[Int]] {
        func render(_ input: CIImage, _ level: Int) throws -> CIImage {
            try renderer.filteredImage(input, lut: cube, intensity: Double(level)/10, preparedCube: prepared, sensor: sensor,
                                       includesFinish: false, includesCorrection: false, division: .off)
        }
        let side = gridSize(id)
        let grid = grids[side]!
        let width = side * side
        let count = width * side
        var preview = Data(capacity: 10 * count * 3)
        let levels = try (0...10).map { level -> [Int] in
            if level > 0 {
                let sample = try render(grid, level)
                var bytes = [UInt8](repeating: 0, count: count * 4)
                context.render(sample, toBitmap: &bytes, rowBytes: width * 4, bounds: grid.extent,
                               format: .RGBA8, colorSpace: space)
                guard stride(from: 3, to: bytes.count, by: 4).allSatisfy({ bytes[$0] == 255 }) else {
                    throw NSError(domain: "LookPalette", code: 3, userInfo: [NSLocalizedDescriptionKey: "Invalid preview for \(id) at \(level)"])
                }
                for j in bytes.indices where j % 4 != 3 { preview.append(bytes[j]) }
            }
            let out = try render(image, level)
            var data = pixels
            context.render(out, toBitmap: &data, rowBytes: pixels.count, bounds: image.extent, format: .RGBA8, colorSpace: space)
            return stride(from: 0, to: data.count, by: 4).map { Int(data[$0]) * 65536 + Int(data[$0+1]) * 256 + Int(data[$0+2]) }
        }
        previews[key] = preview
        return levels
    }
    let levels = try sample(id, sensor: nil)
    if ["Seoul", "Otaru", "Jeonju", "Rome", "Tokyo"].contains(cube.descriptor.name) {
        for (iso, kelvin) in [(3200, 5500), (200, 2800), (200, 9000)] {
            let key = "\(id)@\(iso)-\(kelvin)"
            let sensor = CameraLUTSensorContext(iso: Double(iso), colorTemperature: Double(kelvin))
            let patches = try sample(key, sensor: sensor)
            precondition(patches.first == levels.first)
            sensorPatches[key] = patches
        }
    }
    looks.append(Look(id: id, name: cube.descriptor.name, group: group, levels: levels))
}
let actual = Set(looks.map { FilterCatalog.City(id: $0.id, name: $0.name) })
let mismatch = actual.symmetricDifference(Set(expected))
guard mismatch.isEmpty, actual.count == looks.count,
      looks.allSatisfy({ $0.id.hasPrefix("shotguide-") && $0.levels.allSatisfy { $0.count == 24 } }) else {
    let changes = mismatch.map { "\($0.id) (\($0.name))" }.sorted().joined(separator: ", ")
    throw NSError(domain: "LookPalette", code: 2, userInfo: [NSLocalizedDescriptionKey:
        "Check CameraLUTKit and Filter's base-looks.json before updating Chart. Differences: \(changes)"])
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
let plist = PropertyListEncoder()
plist.outputFormat = .binary
precondition(sensorPatches.count == 15)
let sensorGrids = previews.filter { sensorPatches[$0.key] != nil }
previews = previews.filter { sensorPatches[$0.key] == nil }
try plist.encode(sensorGrids).write(to: URL(fileURLWithPath: "BOKKIColor/Resources/LookSensorPreview.plist"), options: .atomic)
try encoder.encode(sensorPatches).write(to: URL(fileURLWithPath: "BOKKIColor/Resources/LookSensors.json"), options: .atomic)
try plist.encode(previews).write(to: URL(fileURLWithPath: "BOKKIColor/Resources/LookPreview.plist"), options: .atomic)
try encoder.encode(looks).write(to: URL(fileURLWithPath: "BOKKIColor/Resources/LookPalette.json"), options: .atomic)
print("Exported \(looks.count) movie looks")
