// Cross-check P4 against the synthetic PNGs emitted by OC06ImageCheck, not prebuilt patch arrays.
import Foundation
import ImageIO

@main
enum OC06MultiImageCheck {
    typealias Match = OC06MultiCamera
    typealias RGB = SIMD3<Double>

    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let ids = ["tinted", "reference", "dim"]
        let offsets = ["tinted": 0.0, "reference": 0.21, "dim": -0.12]
        let policy = Match.Policy(minimumOverlap: 0.004, maximumClockUncertainty: 0.001,
                                 maximumFrameGap: 0.15)!
        var session = Match(master: ids[0], devices: Set(ids), policy: policy)!
        let settings = Match.Settings(iso: 100, whiteBalanceGains: RGB(repeating: 1))
        func context(_ id: String) -> OC06Session.Context {
            .init(device: id, lens: "main", inputProfile: "sRGB", conditions: "studio")
        }
        func exposure(_ id: String, _ time: Double) -> Match.Exposure {
            let offset = offsets[id]!
            return .init(start: time - offset, end: time - offset + 0.012,
                         commonClockOffset: offset, uncertainty: 0.0005, commonClockID: "master-clock")
        }
        for id in ids {
            let url = directory.appendingPathComponent(id + ".png")
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let analysis = OC06Calibration.analyze(image)
            for seq in 1...3 {
                let frame = Match.Frame(round: session.round, sequence: UInt64(seq), context: context(id),
                                        settings: settings, exposure: exposure(id, 10 + Double(seq) / 30),
                                        analysis: analysis)
                session.ingest(frame, device: id)
            }
        }
        guard session.stage == .validating else {
            print("chart bundle failed", session.readiness)
            exit(1)
        }
        // Scene points not used by the OC-06 fit. Apply the same sRGB gains as the image check.
        let scene = UUID()
        let points = [RGB(0.30,0.22,0.17),RGB(0.82,0.58,0.41),RGB(0.4,0.32,0.55),RGB(0.2,0.53,0.31),
                      RGB(0.66,0.7,0.69),RGB(0.81,0.73,0.72),RGB(0.24,0.38,0.77),RGB(0.54,0.61,0.45)]
        func linear(_ code: Double) -> Double {
            let v = (code * 255).rounded() / 255
            return v <= 0.04045 ? v/12.92 : pow((v+0.055)/1.055, 2.4)
        }
        for id in ids {
            let gains = id == "tinted" ? RGB(0.90,0.78,0.82) : RGB(repeating: id == "dim" ? 0.7 : 1)
            var regions: [String: RGB] = [:]
            for (i, point) in points.enumerated() {
                let v = point * gains
                regions["p\(i)"] = RGB(linear(v.x), linear(v.y), linear(v.z))
            }
            let sceneFrame = Match.SceneFrame(round: session.round, sceneID: scene, sequence: 4,
                                              context: context(id), settings: settings,
                                              exposure: exposure(id, 11), regions: regions)
            session.ingestScene(sceneFrame, device: id)
        }
        guard let proposal = session.proposal, proposal.reference == "tinted" else {
            print("scene failed", session.stage, session.readiness)
            exit(2)
        }
        for id in ids {
            let report = proposal.scenes[id]!
            print(id, "independent scene mean ΔE00", report.before.mean, "->", report.after.mean)
            if id == "tinted" {
                precondition(report.after.maximum == 0)
            } else {
                precondition(report.after.mean < report.before.mean)
            }
        }
        #if P5_PROFILE
        try OC06ProfileCheck.verify(session: &session, device: "dim", context: context("dim"),
                                    settings: settings, output: URL(fileURLWithPath: CommandLine.arguments[2]))
        #endif
        print("PASS three PNG inputs, non-neutral reference, independent scene")
    }
}
