import CameraLUTRender
import CoreImage
import Foundation

let output = ProcessInfo.processInfo.environment["CHART_CHECK_DIR"] ?? "build/five"
let space = CGColorSpace(name: CGColorSpace.displayP3)!
let ci = CIContext(options: [.cacheIntermediates: false])
let engine = CameraLUTRenderer(context: ci)
let resources = URL(fileURLWithPath:"BOKKIColor/Resources", isDirectory:true)
let pipeline = ChartPhotoPipeline(resources: resources)

let data = try Data(contentsOf: URL(fileURLWithPath: "BOKKIColor/Resources/LookPreview.plist"))
let tables = try PropertyListDecoder().decode([String: Data].self, from: data)
CameraLUTHighPerformance.setEnabled(false)
let luts = try CameraLUTPresets.load(cubesIn: URL(fileURLWithPath:"../BOKKI Cam/ShotGuide/LUTs", isDirectory:true))
func pixels(_ image: CIImage) -> [Int] {
    let bounds = image.extent
    var bytes = [UInt8](repeating:0,count:Int(bounds.width*bounds.height)*4)
    ci.render(image, toBitmap:&bytes, rowBytes:Int(bounds.width)*4, bounds:bounds, format:.RGBA8, colorSpace:space)
    return bytes.indices.compactMap { $0 % 4 == 3 ? nil : Int(bytes[$0]) }
}
var passed = true
struct City: Decodable { let id: String; let levels: [[Int]] }
let palette = try Data(contentsOf: URL(fileURLWithPath:"BOKKIColor/Resources/LookPalette.json"))
let colors = try JSONDecoder().decode([City].self, from: palette).first {  $0.id == ChartPhotoPipeline.seoulID }!.levels[0]
if CommandLine.arguments.contains("--generate") {
    var params = [String: [[SIMD4<Float>]]]()
    for key in ["shotguide-otaru_snow", "shotguide-golden_years_film", "shotguide-jeonju_table"] {
        let recipe = CameraLUTRecipe.recipe(forIdentifier:key)!
        params[key] = (1...10).map { Array(recipe.shaderParameters(amount:Double($0)/10).prefix(key == "shotguide-jeonju_table" ? 21 : 9)) }
    }
    var cubes = [String:Data]()
    for key in [ChartPhotoPipeline.seoulID, "shotguide-golden_years_film", "shotguide-tokyo_street"] {
    let film = try engine.prepare(luts.first { $0.descriptor.identifier == key }!)
    precondition(film.dimension == 33)
    let rgb = film.rgbaFloatData.withUnsafeBytes { buffer -> Data in
        let floats = buffer.bindMemory(to:Float.self)
        let half = floats.indices.compactMap { $0 % 4 == 3 ? nil : Float16(floats[$0]) }
        return half.withUnsafeBytes { Data($0) }
    }
    cubes[key] = rgb
    }
    let pack = ChartPhotoPipeline.FormulaData(parameters:params, cubes:cubes)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    try encoder.encode(pack).write(to:resources.appendingPathComponent("AdaptiveFormula.plist"), options:.atomic)
}
for (id, name) in ChartAdaptiveLook.names.sorted(by: { $0.value < $1.value }) {
let lut = luts.first { $0.descriptor.identifier == id }!
precondition(CameraAdaptiveLook.supports(lut))
let prepared = try engine.prepare(lut)
let table = tables[id]!
var maxResponse = 0
for exposure in [-80, 0, 100, 175, 70, 222, -1, -2] {
    let bounds = CGRect(x:0,y:0,width:128,height:64)
    let flat = exposure == 70 || exposure == 222
    var bytes = [UInt8]()
    for y in 0..<64 {
        for x in 0..<128 {
            let v = flat ? exposure : (y < 32 ? x*2 : 60) + exposure
            let w = !flat && y % 16 < 8 ? x % 40 : 0
            bytes += [UInt8(clamping:v+w), UInt8(clamping:v), UInt8(clamping:v-w), 255]
        }
    }
    let raster = CIImage(bitmapData: Data(bytes), bytesPerRow:512, size:bounds.size, format:.RGBA8, colorSpace:space)
    let demo = exposure == -1 || exposure == -2
    let photo = demo ? ChartPhotoPipeline.chart(colors, bright: exposure == -2)! : ci.createCGImage(raster, from:bounds, format:.RGBA8, colorSpace:space)!
    let source = CIImage(cgImage:photo)
    for level in (CommandLine.arguments.contains("--all") ? Array(0...10) : [0, 8, 10]) {
        func chart(_ enabled: Bool) -> [Int] {
            pixels(CIImage(cgImage:pipeline.render(photo, table:table, level:level, city:id, adaptive:enabled)!))
        }
        func cam(_ enabled: Bool) throws -> [Int] {
            pixels(try engine.filteredImage(source, lut:lut, intensity:Double(level)/10, preparedCube:prepared,
                canvas:source.extent, includesFinish:true, includesCorrection:false, division:.off, adaptiveLook:enabled))
        }
        let ref = try cam(true), base = try cam(false), actual = chart(true), plain = chart(false)
        if demo && level == 8 {
            for (tag, values) in [("CAM",ref), ("Chart",actual), ("Standard",plain)] {
                var rgba = Data()
                for (offset,value) in values.enumerated() {
                    rgba.append(UInt8(value))
                    if offset % 3 == 2 { rgba.append(255) }
                }
                let render = CIImage(bitmapData: rgba, bytesPerRow: photo.width*4, size:source.extent.size, format:.RGBA8, colorSpace:space)
                try ci.writePNGRepresentation(of:render, to:URL(fileURLWithPath:"\(output)/\(name)-\(tag)\(exposure).png"), format:.RGBA8, colorSpace:space)
            }
        }
        let errors = zip(ref,actual).map { abs($0-$1) }.sorted()
        let mean = Double(errors.reduce(0,+))/Double(errors.count)
        let p95 = errors[errors.count*95/100]
        let peak = errors.last!
        let response = zip(ref,base).map { abs($0-$1) }.max()!
        let delta = zip(actual,plain).map { abs($0-$1) }.max()!
        maxResponse = max(maxResponse, response)
        print(name,exposure,"level",level,"mean",mean,"p95",p95,"max",peak,"response CAM/Chart",response,delta)
        if level == 0 { passed = passed && actual == pixels(source) && actual == plain && peak == 0 }
        if mean > 1 || p95 > 3 || peak > 8 || (response >= 3 && delta == 0) { passed = false }
    }
}
precondition(maxResponse > 0, "No adaptive response for \(name)")
}
if !passed { exit(1) }
print("PASS")
