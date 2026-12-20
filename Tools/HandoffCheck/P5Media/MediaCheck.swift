import AVFoundation
import BOKKICore
import BokkiEncoderCore
import Foundation

@main struct MediaCheck {
    static let oc06TestKey = "mdta/com.bokki.test.oc06"
    static func item(_ id: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let result = AVMutableMetadataItem()
        result.identifier = id
        result.value = value as NSString
        result.dataType = kCMMetadataBaseDataType_UTF8 as String
        return result
    }
    static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw NSError(domain: message, code: 1) }
    }
    static func main() async throws {
        let work = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func movie(_ name: String) -> URL { work.appendingPathComponent(name + ".mov") }
        let capture = item(VideoEncoding.captureIdentifier, #"{"lutRecipeVersion":"1","lutScope":"full_frame","lutIdentifier":"shotguide-golden_years_film","lutIntensity":"0.8","lutApplied":"1","outputRole":"rendered"}"#)
        let pending = item(VideoEncoding.captureIdentifier, #"{"lutRecipeVersion":"1","lutScope":"full_frame","lutIdentifier":"shotguide-golden_years_film","lutIntensity":"0.8","lutApplied":"0","outputRole":"original","nativeOriginalPreserved":"1"}"#)
        let lens = item(VideoEncoding.referenceIdentifier, #"{"version":1,"matrix":[1,0,0,0,1,0,0,0,1],"appliedToPixels":true}"#)
        let lensPending = item(VideoEncoding.referenceIdentifier, #"{"version":1,"matrix":[1,0,0,0,1,0,0,0,1],"appliedToPixels":false}"#)
        let qr = item(VideoEncoding.lookIdentifier, "1")
        let oc06 = item(.init(rawValue: oc06TestKey), #"{"profileID":"synthetic","version":6,"appliedToPixels":true}"#)

        let untouched = await BokkiCapture.read([pending])
        try require(untouched.lookApplied == false && untouched.recipe != nil, "valid untouched look missing")
        for items in [[pending, qr], [qr, pending], [capture, pending], [pending, capture]] {
            let result = await BokkiCapture.read(items)
            try require(result.ambiguousLook && result.recipe == nil, "ambiguous look was offered again")
        }
        let cleaned = await VideoEncoding.renderedCameraMetadata([pending, lens, oc06])
        let cleanedState = await BokkiCapture.read(cleaned)
        try require(cleanedState.recipe == nil && cleanedState.calibrationApplied == true, "pending recipe survived render")
        let duplicate = await VideoEncoding.renderedCameraMetadata([capture,pending,lens,oc06])
        try require(!duplicate.contains { $0.identifier == VideoEncoding.captureIdentifier }, "duplicate capture survived")
        for items in [[lens,lensPending], [lensPending,lens]] {
            let result = await BokkiCapture.read(items)
            print("lens conflict ordered result", String(describing: result.calibrationApplied))
        }

        guard let mark = AVAssetExportSession(asset: AVURLAsset(url: movie("raw")), presetName: AVAssetExportPresetPassthrough) else {
            throw NSError(domain: "fixture exporter unavailable", code: 1)
        }
        mark.metadata = [capture,lens,qr,oc06]
        try await mark.export(to: movie("marked"), as: .mov)
        let marked = AVURLAsset(url: movie("marked"))
        let duration = try await marked.load(.duration)
        let video = try await marked.loadTracks(withMediaType: .video)[0]
        let range = try await video.load(.timeRange)
        try require(range.start == .zero && range.duration == duration, "fixture track durations differ")
        let segment = CutSegment(source: movie("marked"), start: RationalTime(.zero), end: RationalTime(duration))
        let plan = EditPlan(segments: [segment])
        var copy = ExportOptions()
        copy.copyOnly = true
        try await CutExporter.export(plan: plan, destination: movie("editor-copy"), options: copy) { _ in }
        try await LosslessCopy.copy(source: movie("editor-copy"), destination: movie("encoder-copy"), fileType: .mov,
                                    options: .init(copiesMetadataTracks: true, preservesOriginalContainer: true))
        try await CutExporter.export(plan: plan, destination: movie("editor-render"), options: ExportOptions(forceRender: [0])) { _ in }
        // Standalone exercise of the framework preset and sanitizer used by native Encoder HEVC.
        let intermediate = AVURLAsset(url: movie("editor-render"))
        guard let encoder = AVAssetExportSession(asset: intermediate, presetName: AVAssetExportPresetHEVCHighestQuality) else {
            throw NSError(domain: "Encoder native HEVC preset unavailable", code: 1)
        }
        encoder.metadata = try await VideoEncoding.renderedCameraMetadata(intermediate.load(.metadata))
        try await encoder.export(to: movie("encoder-render"), as: .mov)
        for name in ["marked","editor-copy","encoder-copy","editor-render","encoder-render"] {
            let records = try await AVURLAsset(url: movie(name)).load(.metadata)
            let parsed = await BokkiCapture.read(records)
            let hasTestTag = records.contains { $0.identifier?.rawValue == oc06TestKey }
            print(name, "look", String(describing: parsed.lookApplied), "recipe", parsed.recipe != nil,
                  "lens", String(describing: parsed.calibrationApplied), "qr", parsed.qrProcessed, "test OC06", hasTestTag)
            try require(parsed.lookApplied == true && parsed.recipe == nil && parsed.calibrationApplied == true && parsed.qrProcessed, "legacy state changed at " + name)
        }
        // Encoder software routes filter to three legacy keys in EncoderMovieMetadata.handoff.
        let recognized = [VideoEncoding.captureIdentifier, VideoEncoding.referenceIdentifier, VideoEncoding.lookIdentifier]
        let softwareRoute = await VideoEncoding.renderedCameraMetadata([capture,lens,qr,oc06].filter { $0.identifier.map(recognized.contains) ?? false })
        print("software route allow-list retains test OC06:", softwareRoute.contains { $0.identifier?.rawValue == oc06TestKey })
    }
}
