import Foundation
import ImageIO

@main
enum OC06SessionCheck {
    static func main() throws {
        let input = URL(fileURLWithPath: CommandLine.arguments[1])
        let directory = URL(fileURLWithPath: CommandLine.arguments[2])
        guard let src = CGImageSourceCreateWithURL(input as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw CocoaError(.fileReadCorruptFile) }
        let frame = OC06Calibration.analyze(image)
        guard frame.guidance == .ready, frame.candidate != nil else {
            print("Expected a usable OC-06 frame, got", frame.guidance)
            exit(1)
        }
        for file in CommandLine.arguments.dropFirst(3) {
            let url = URL(fileURLWithPath: file)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let negative = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let result = OC06Calibration.analyze(negative)
            print(url.lastPathComponent, result.guidance.rawValue)
            guard !result.detected, result.candidate == nil else { exit(2) }
        }
        let canvas = CGContext(data: nil, width: 1280, height: 960, bitsPerComponent: 8,
                               bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for angle in [0.0, Double.pi / 2, -Double.pi / 2, Double.pi / 12] {
            canvas.setFillColor(gray: 0.55, alpha: 1)
            canvas.fill(CGRect(x: 0, y: 0, width: 1280, height: 960))
            canvas.saveGState()
            canvas.translateBy(x: 640, y: 480)
            canvas.rotate(by: angle)
            canvas.draw(image, in: CGRect(x: -400, y: -225, width: 800, height: 450))
            canvas.restoreGState()
            let result = OC06Calibration.analyze(canvas.makeImage()!)
            print("embedded", angle, result.guidance.rawValue)
            guard result.detected, result.candidate != nil, let center = result.center,
                  hypot(center.x - 0.5, center.y - 0.5) < 0.01 else { exit(3) }
        }
        let camera = OC06Session.Context(device: "test", lens: "wide", inputProfile: "sRGB", conditions: "studio")
        let other = OC06Session.Context(device: "test", lens: "tele", inputProfile: "sRGB", conditions: "studio")
        let missing = OC06Analysis(detected: false, corners: [], center: nil,
                                   guidance: .notDetected, samples: [], candidate: nil)
        var session = OC06Session()
        session.setRecording(true)
        session.ingest(frame, time: 0, context: camera)
        precondition(session.stage == .recordingIndicator)
        session.ingest(missing, time: 0.1, context: camera)
        session.setRecording(false)
        precondition(session.stage == .question)
        session.answer(start: false)
        session.ingest(frame, time: 1, context: camera)
        precondition(session.stage == .suppressed)
        session = OC06Session()
        session.ingest(frame, time: 0, context: camera)
        precondition(session.stage == .question)
        session.answer(start: true)
        for t in [0.1,0.2] { session.ingest(frame, time: t, context: camera) }
        session.ingest(missing, time: 0.3, context: camera)
        for t in [0.4,0.5,0.5] { session.ingest(frame, time: t, context: camera) }
        precondition(session.pending == nil)
        session.ingest(frame, time: 0.6, context: camera)
        guard let proposal = session.pending else { throw CocoaError(.fileReadUnknown) }
        precondition(session.stage == .comparison && session.approved == nil)
        precondition(!session.decide(id: proposal.id, context: other, apply: true))
        precondition(!session.decide(id: UUID(), context: camera, apply: true))
        var declined = session
        precondition(declined.decide(id: proposal.id, context: camera, apply: false))
        precondition(declined.approved == nil && declined.pending == nil)
        precondition(session.decide(id: proposal.id, context: camera, apply: true))
        session.setRecording(true)
        session.setRecording(false)
        precondition(session.correction(for: camera) != nil && session.correction(for: other) == nil)
        let saved = try session.saveApproved(in: directory)
        let profile = try JSONDecoder().decode(OC06Session.Profile.self, from: Data(contentsOf: saved))
        precondition(profile.id == proposal.id && profile.observations.count == 37 && profile.context == camera)
        precondition(OC06Session().approved == nil)
        print("PASS recording/defer, suppression, stability, comparison, stale taps, approval, rejection, clip boundary, save/reload, relaunch")
    }
}
