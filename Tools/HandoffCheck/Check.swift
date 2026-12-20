import AVFoundation
import CoreImage
import ImageIO
import CameraLUTRender
import BOKKICore
import BokkiEncoderCore

/// Exercise the production handoff paths without access to an account or photo library.
/// The test marks a processed clip explicitly. It does not simulate DJI colour grading.
@main
struct HandoffCheck {
    static let adaptiveOnly = CommandLine.arguments.contains("--adaptive-only")
    static let rome = "shotguide-golden_years_film"
    static let context = CIContext(options: [.cacheIntermediates: false])

    static func require(_ value: Bool, _ reason: String) throws {
        if !value { throw NSError(domain: "Handoff", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]) }
    }

    static func file(_ name: String) -> URL { URL(fileURLWithPath: name + ".mov") }

    static func checkPayloads() throws {
        try require(LookHandoff.filterURL.absoluteString == "bokkifilter://chart", "Wrong picker URL")
        let source = try JSONDecoder().decode([CityLook].self, from: Data(contentsOf: URL(fileURLWithPath: "LookPalette.json")))
        try require(!source.isEmpty && source.map(\.id) == CityLook.library.map(\.id), "Missing bundled looks")
        var codes = Set<String>()
        for camera in Osmo.allCases {
            guard let receiver = OsmoSlate.Camera(rawValue: camera.rawValue) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            for item in Osmo.allCases {
                for name in [item.downloadName, item.file] {
                    try require(receiver.accepts(name) == (camera == item), "LUT match failed: " + name)
                    try require(!receiver.accepts("copy-" + name), "Loose LUT filename match")
                }
            }
            for log in (adaptiveOnly ? [false] : [false, true]) {
                for look in CityLook.library {
                    for level in 0...10 {
                        guard let shot = LookHandoff(.init(camera: camera, log: log, city: look.id, level: level)),
                              let received = OsmoSlate(shot.id),
                              received.camera == receiver, received.isLog == log, received.city == look.id,
                              received.strength == level, received.payload == shot.id, codes.insert(shot.id).inserted else {
                            throw NSError(domain: "Invalid Chart to Filter payload " + look.id, code: level)
                        }
                    }
                }
            }
        }
        for camera in Osmo.allCases {
            for city in CityLook.adaptiveIDs {
                for level in 1...10 {
                    let recipe = LookRecipe(camera: camera, log: false, city: city, level: level)
                    guard let shot = LookHandoff(recipe, adaptive: true), shot.adaptive,
                          let parsed = OsmoSlate(shot.id), parsed.payload == shot.id,
                          parsed.city == city, parsed.strength == level, codes.insert(shot.id).inserted
                    else { throw NSError(domain: "Adaptive QR mismatch " + city, code: level) }
                }
            }
        }
        for (old, new) in CityLook.previousIDs {
            let saved = LookRecipe(camera: .action, log: !adaptiveOnly, city: old, level: 8)
            try require(CameraLUTPresets.currentIdentifier(old) == new && saved.look?.id == new &&
                        OsmoSlate((adaptiveOnly ? "BOKKI:1:A6:N:8:" : "BOKKI:1:A6:M:8:") + old)?.city == new, "Stale alias: " + old)
        }
        print("Checked \(codes.count) payloads, \(CityLook.previousIDs.count) previous IDs and both LUT name pairs")
    }

    // Keep primaries and transfer fixed while exercising both matrix tags independently.
    static func matrix(_ camera: Osmo) -> String { camera == .pocket ? "bt709" : "smpte170m" }

    static func makeClip(_ shot: LookHandoff, to url: URL, reorder: Bool = false) throws {
        guard let qr = shot.qrImage() else { throw CocoaError(.fileReadCorruptFile) }
        let module = 8
        let card = CIImage(cgImage: qr).transformed(by: CGAffineTransform(scaleX: CGFloat(module), y: CGFloat(module)))
        let bounds = card.extent.insetBy(dx: -40, dy: -40)
        let image = card.composited(over: CIImage(color: .white)).cropped(to: bounds)
        let png = URL(fileURLWithPath: "card.png")
        try context.writePNGRepresentation(of: image, to: png, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        // Explicitly convert the sRGB PNG. Output metadata alone can leave its
        // transfer function in the H.264 stream. Test both with and without reordering.
        let filters = "pad=640:480:(ow-iw)/2:(oh-ih)/2:gray,scale=640:480:out_color_matrix=bt709,format=yuv444p,"
            + "colorspace=ispace=bt709:iprimaries=bt709:itrc=iec61966-2-1:space=" + matrix(shot.camera)
            + ":primaries=bt709:trc=bt709:format=yuv420p"
        process.arguments = ["ffmpeg","-v","error","-nostdin","-loop","1","-framerate","30000/1001","-i",png.path,
                             "-filter_threads","1","-vf",filters,"-frames:v","60","-c:v","libx264","-bf",reorder ? "3" : "0",
                             "-threads","1","-pix_fmt","yuv420p","-color_primaries","bt709","-color_trc","bt709",
                             "-colorspace",matrix(shot.camera),"-video_track_timescale","30000",url.path]
        try process.run()
        process.waitUntilExit()
        try require(process.terminationStatus == 0, "Failed to encode test card")
    }

    static func checkClips() async throws {
        for camera in Osmo.allCases {
            for city in CityLook.adaptiveIDs.sorted() {
                let recipe = LookRecipe(camera: camera, log: false, city: city, level: 8)
                guard let shot = LookHandoff(recipe, adaptive: true) else { throw CocoaError(.fileReadCorruptFile) }
                let url = file("adaptive-" + camera.rawValue + "-" + city)
                try makeClip(shot, to: url, reorder: camera == .action)
                let found = await OsmoSlate.read(url, start: .zero)
                try require(shot.adaptive && found?.payload == shot.id, "Failed adaptive scan " + shot.id)
                print("QR decoded: " + shot.id)
            }
            for log in (adaptiveOnly ? [false] : [false, true]) {
                for level in [0, 8, 10] {
                    let recipe = LookRecipe(camera: camera, log: log, city: rome, level: level)
                    guard let shot = LookHandoff(recipe) else { throw CocoaError(.fileReadCorruptFile) }
                    let url = file(log && level == 8 ? camera.rawValue + "-input" : recipe.id.replacingOccurrences(of: ":", with: "-"))
                    try makeClip(shot, to: url)
                    let found = await OsmoSlate.read(url, start: .zero)
                    try require(found?.camera.rawValue == camera.rawValue && found?.isLog == log &&
                                found?.city == recipe.city && found?.strength == level, "Failed to scan " + shot.id)
                    print("QR decoded: " + shot.id)
                }
            }
        }
    }

    static func tag(_ name: String, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = AVMetadataIdentifier(rawValue: "mdta/" + name)
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        item.value = value as NSString
        return item
    }

    static func checkTags(_ url: URL) async throws {
        let metadata = try await AVURLAsset(url: url).load(.metadata)
        let info = await BokkiCapture.read(metadata)
        try require(info.qrProcessed && info.calibrationApplied == true, "Lost marker in " + url.lastPathComponent)
        let received = await OsmoSlate.read(url, start: .zero)
        try require(received == nil, "Repeated QR on " + url.lastPathComponent)
    }

    static func checkHandoff() async throws {
        let ref = tag("com.bokki.colorreference", #"{"version":1,"matrix":[1,0,0,0,1,0,0,0,1],"appliedToPixels":true}"#)
        let items = OsmoSlate.markConsumed([ref])
        let onlyRef = await BokkiCapture.read([ref])
        let onlyQR = await BokkiCapture.read(OsmoSlate.markConsumed([]))
        let conflicting = tag("com.bokki.look.applied", "0")
        try require(OsmoSlate.permitsScan([ref]) && !OsmoSlate.permitsScan([conflicting] + items)
                    && !OsmoSlate.permitsScan(items + [conflicting]), "Marker order changed the QR policy")
        let normalized = OsmoSlate.markConsumed([conflicting] + items)
        try require(normalized.filter { $0.identifier == VideoEncoding.lookIdentifier }.count == 1,
                    "A repeat save must write only one QR marker")
        try require(!onlyRef.qrProcessed && onlyRef.calibrationApplied == true &&
                    onlyQR.qrProcessed && onlyQR.calibrationApplied == nil, "Conflated QR and lens correction")
        let capture = tag("com.taption.shotguide.capture", #"{"lutRecipeVersion":"1","lutApplied":"0","lutIdentifier":"shotguide-golden_years_film","lutIntensity":"0.8","outputRole":"original","nativeOriginalPreserved":"1"}"#)
        try require(!OsmoSlate.permitsScan([capture]), "A CAM recipe must not trigger a second look")
        let cleaned = await VideoEncoding.renderedCameraMetadata(items + [capture])
        let flags = await BokkiCapture.read(cleaned)
        try require(flags.qrProcessed && flags.calibrationApplied == true, "Render lost independent flags")
        let records = cleaned.filter { $0.identifier == VideoEncoding.captureIdentifier }
        guard records.count == 1, let text = try await records.first?.load(.stringValue),
              let fields = VideoEncoding.captureFields(text) else { throw CocoaError(.fileReadCorruptFile) }
        try require(fields["lutApplied"] == nil && fields["lutRecipeVersion"] == nil &&
                    fields["outputRole"] == nil && fields["nativeOriginalPreserved"] == nil,
                    "Inherited unprocessed capture flags")
        try require(fields["lutIdentifier"] == rome && fields["lutIntensity"] == "0.8", "Lost the chosen look")
        let duplicate = await VideoEncoding.renderedCameraMetadata(items + [capture, capture])
        try require(!duplicate.contains { $0.identifier == VideoEncoding.captureIdentifier },
                    "Kept an ambiguous CAM capture")
        for camera in Osmo.allCases {
            if adaptiveOnly {
                guard let shot = LookHandoff(.init(camera: camera, log: false, city: rome, level: 8), adaptive: true)
                else { throw CocoaError(.fileReadCorruptFile) }
                try makeClip(shot, to: file(camera.rawValue+"-input"))
            }
            try await checkCopy(camera.rawValue, metadata: items)
        }
        guard let shot = LookHandoff(.init(camera: .action, log: !adaptiveOnly, city: rome, level: 8), adaptive: adaptiveOnly)
        else { throw CocoaError(.fileReadCorruptFile) }
        try makeClip(shot, to: file("reordered-input"), reorder: true)
        try await checkCopy("reordered", metadata: nil)
    }

    static func checkCopy(_ prefix: String, metadata: [AVMetadataItem]?) async throws {
        func clip(_ stage: String) -> URL { file(prefix + "-" + stage) }
        func verify(_ url: URL) async throws {
            if metadata != nil { return try await checkTags(url) }
            let found = await OsmoSlate.read(url, start: .zero)
            try require(found?.payload == (adaptiveOnly ? "BOKKI:2:A6:N:8:" : "BOKKI:1:A6:M:8:") + rome, "Lost the unprocessed QR")
        }

        // Use the system exporter only to prepare marked fixtures. A separate
        // unprocessed control keeps its original decode order and should still scan.
        let source: URL
        if let metadata {
            guard let session = AVAssetExportSession(asset: AVURLAsset(url: clip("input")), presetName: AVAssetExportPresetPassthrough)
            else { throw CocoaError(.fileReadUnknown) }
            session.metadata = metadata
            source = clip("filter")
            try await session.export(to: source, as: .mov)
        } else {
            source = clip("input")
        }
        try await verify(source)
        let duration = try await AVURLAsset(url: source).load(.duration)
        let segment = CutSegment(source: source, start: RationalTime(.zero), end: RationalTime(duration))
        var options = ExportOptions()
        options.copyOnly = true
        try await CutExporter.export(plan: EditPlan(segments: [segment]), destination: clip("editor"), options: options) { _ in }
        try await verify(clip("editor"))
        try await LosslessCopy.copy(source: clip("editor"), destination: clip("encoder"), fileType: .mov,
                                    options: .init(copiesMetadataTracks: true, preservesOriginalContainer: true))
        try await verify(clip("encoder"))
        print(prefix, "QR policy after Editor → Encoder → Filter OK")
    }

    static func main() async {
        do {
            try checkPayloads()
            try await checkClips()
            try await checkHandoff()
        } catch {
            print("Handoff failed:", error)
            exit(1)
        }
    }
}
