// Built in a separate development-only bundle. No Photos, Files, camera or network access.
import AVFoundation
import SwiftUI
import BokkiEncoderCore

@main
struct DeviceCheck: App {
    var body: some Scene {
        WindowGroup {
            ProgressView("BOKKI Chart · QR Test")
                .task {
                    do {
                        try await Probe.run()
                        print("CHART_QA PASS")
                        fflush(stdout)
                        exit(0)
                    } catch {
                        print("CHART_QA FAIL", error.localizedDescription)
                        fflush(stdout)
                        exit(1)
                    }
                }
        }
    }
}

enum Probe {
    static let rome = "shotguide-golden_years_film"
    static func check(_ ok: Bool, _ why: String) throws {
        if !ok { throw NSError(domain: "ChartQA", code: 1, userInfo: [NSLocalizedDescriptionKey: why]) }
    }

    static func run() async throws {
        var codes = Set<String>()
        var failures = [String]()
        func inspectOne(_ name: String, shot: LookHandoff, marked: Bool) async {
            do { try await inspect(name, shot: shot, marked: marked) }
            catch {
                failures.append(name)
                print("CHART_QA ERROR", name, error.localizedDescription)
                fflush(stdout)
            }
        }
        for camera in Osmo.allCases {
            for log in [true, false] {
                for city in CityLook.library {
                    for level in 0...10 {
                        let recipe = LookRecipe(camera: camera, log: log, city: city.id, level: level)
                        guard let shot = LookHandoff(recipe), let slate = OsmoSlate(shot.id) else {
                            throw CocoaError(.fileReadCorruptFile)
                        }
                        try check(slate.payload == shot.id && codes.insert(shot.id).inserted, "round trip")
                    }
                }
            }
        }
        try check(codes.count == 2508, "catalogue size")
        print("CHART_QA codes", codes.count)
        for camera in Osmo.allCases {
            for log in [true, false] {
                for level in [0, 8, 10] {
                    let recipe = LookRecipe(camera: camera, log: log, city: rome, level: level)
                    guard let shot = LookHandoff(recipe), shot.qrImage() != nil else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let name = log && level == 8 ? camera.rawValue + "-input" : recipe.id.replacingOccurrences(of: ":", with: "-")
                    await inspectOne(name, shot: shot, marked: false)
                    if log && level == 8 {
                        for suffix in ["filter", "editor", "encoder"] {
                            await inspectOne(camera.rawValue + "-" + suffix, shot: shot, marked: true)
                        }
                        if camera == .action {
                            for suffix in ["input", "editor", "encoder"] {
                                await inspectOne("reordered-" + suffix, shot: shot, marked: false)
                            }
                        }
                    }
                }
            }
        }
        try check(failures.isEmpty, "failed clips: " + String(failures.count))
    }

    static func inspect(_ name: String, shot: LookHandoff, marked: Bool) async throws {
        guard let source = Bundle.main.url(forResource: name, withExtension: "mov") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: destination) }
        try await LosslessCopy.copy(source: source, destination: destination, fileType: .mov,
                                    options: .init(copiesMetadataTracks: true, preservesOriginalContainer: true))
        try check(FileManager.default.contentsEqual(atPath: source.path, andPath: destination.path), name + " bytes")
        let asset = AVURLAsset(url: destination)
        let items = try await asset.load(.metadata)
        try check(OsmoSlate.permitsScan(items) == !marked, name + " scan gate")
        let flags = items.filter { $0.identifier == VideoEncoding.lookIdentifier }
        let refs = items.filter { $0.identifier == VideoEncoding.referenceIdentifier }
        try check(flags.count == (marked ? 1 : 0) && refs.count == flags.count, name + " tags")
        if marked {
            let flag = try await flags[0].load(.stringValue)
            let ref = try await refs[0].load(.stringValue) ?? ""
            let json = try JSONSerialization.jsonObject(with: Data(ref.utf8)) as? [String: Any]
            try check(flag == "1" && json?["appliedToPixels"] as? Bool == true, name + " tag values")
        }
        let found = await OsmoSlate.read(destination, start: .zero)
        try check(marked ? found == nil : found?.payload == shot.id, name + " scan")
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              let desc = try await track.load(.formatDescriptions).first else { throw CocoaError(.fileReadCorruptFile) }
        let matrix = shot.camera == .pocket ? kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2 : kCMFormatDescriptionYCbCrMatrix_ITU_R_601_4
        for (key, value) in [(kCMFormatDescriptionExtension_YCbCrMatrix, matrix),
                             (kCMFormatDescriptionExtension_ColorPrimaries, kCMFormatDescriptionColorPrimaries_ITU_R_709_2),
                             (kCMFormatDescriptionExtension_TransferFunction, kCMFormatDescriptionTransferFunction_ITU_R_709_2)] {
            let field = CMFormatDescriptionGetExtension(desc, extensionKey: key) as? String
            try check(field == (value as String), name + " " + (key as String) + " " + (field ?? "missing"))
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        try check(reader.canAdd(output), name + " output")
        reader.add(output)
        try check(reader.startReading(), name + " start")
        var pts = [CMTime]()
        var buffers = 0
        // A compressed buffer may contain several samples. Inspect each entry.
        while let buffer = output.copyNextSampleBuffer() {
            buffers += 1
            for index in 0..<CMSampleBufferGetNumSamples(buffer) {
                var timing = CMSampleTimingInfo()
                let status = CMSampleBufferGetSampleTimingInfo(buffer, at: index, timingInfoOut: &timing)
                try check(status == noErr && timing.presentationTimeStamp.isNumeric, name + " timing")
                pts.append(timing.presentationTimeStamp)
            }
        }
        let detail = "\(name) buffers=\(buffers) samples=\(pts.count) status=\(reader.status.rawValue)"
        try check(reader.status == .completed && pts.count == 60, detail + " " + (reader.error?.localizedDescription ?? ""))
        try check((pts != pts.sorted()) == name.hasPrefix("reordered-"), name + " B frames")
        let sorted = pts.sorted()
        let step = CMTime(value: 1001, timescale: 30000)
        try check(zip(sorted.dropFirst(), sorted).allSatisfy { CMTimeSubtract($0, $1) == step }, name + " PTS")
        print("CHART_QA", detail, marked ? "skipped" : "decoded", matrix, "60/60 30000/1001 bytes OK")
        fflush(stdout)
    }
}
