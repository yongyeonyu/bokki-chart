import Foundation

/// One P4 device profile for review. No camera name, other participants' observations,
/// authorization tokens, source media or absolute paths are included in the packet.
public struct OC06ProfileHandoff: Codable {
    public enum Destination: String, Codable { case cam, filter }
    public enum Action: Equatable { case previewOnly, alreadyRendered, needsReview }
    public enum Failure: Error { case unavailable, mismatch }
    public struct Step: Codable, Equatable {
        public enum State: String, Codable { case unnecessary, pending, rendered, unknown }
        public let state: State
        public let identifier: String
        public let version: String
        public init(_ state: State, identifier: String = "", version: String = "") {
            self.state = state; self.identifier = identifier; self.version = version
        }
        fileprivate var complete: Bool {
            switch state {
            case .unnecessary: return identifier.isEmpty && version.isEmpty
            case .pending, .rendered: return !identifier.isEmpty && !version.isEmpty
            case .unknown: return false
            }
        }
    }

    /// Each record covers exactly one source range. A composite cannot inherit
    /// one of its inputs' calibration as a global movie-level flag.
    public struct Clip: Codable, Equatable {
        public let source: UUID
        public let startFrame, frameCount: Int64
        public let input, calibration, look, lens: Step
        public init(source: UUID, startFrame: Int64, frameCount: Int64, input: Step,
                    calibration: Step, look: Step, lens: Step) {
            self.source = source; self.startFrame = startFrame; self.frameCount = frameCount
            self.input = input; self.calibration = calibration; self.look = look; self.lens = lens
        }
    }

    public let schema, purpose, chartVersion, workingSpace: String
    public let request, proposal: UUID
    public let destination: Destination
    public let clip: Clip
    public let adjustment: OC06MultiCamera.RelativeTransform
    public let confidence: Double
    public let validation: OC06Validation

    /// Only the active in-memory P4 session can originate a new handoff.
    /// A rendered step additionally requires a successful per-device attempt.
    public init(session: OC06MultiCamera, device: String, context: OC06Session.Context,
                destination: Destination, clip: Clip) throws {
        guard session.stage == .approved, let current = session.proposal,
              current.reference != device, let approval = session.approvals[current.id],
              let camera = approval.proposal.cameras[device], camera.context == context,
              let state = approval.applications[device] else { throw Failure.unavailable }
        switch (state, clip.calibration.state) {
        case (.applied, .rendered), (.pending, .pending): break
        default: throw Failure.mismatch
        }
        schema = "bokki.chart.profile/1"
        purpose = "observedChartCalibration"
        chartVersion = "OC-06"
        workingSpace = "linear-sRGB"
        self.destination = destination
        request = UUID()
        proposal = current.id
        self.clip = clip
        adjustment = camera.transform
        confidence = camera.chartConfidence
        validation = camera.validation
        guard action(for: destination, expected: clip) != .needsReview else { throw Failure.mismatch }
    }

    /// 'expected' must come from the receiving clip's own verified history.
    /// A decoded packet is never permission to render, including after relaunch.
    public func action(for recipient: Destination, expected: Clip) -> Action {
        guard schema == "bokki.chart.profile/1", purpose == "observedChartCalibration",
              chartVersion == "OC-06", workingSpace == "linear-sRGB",
              destination == recipient, clip == expected, clip.startFrame >= 0,
              clip.frameCount > 0, clip.startFrame <= Int64.max - clip.frameCount,
              [clip.input, clip.calibration, clip.look, clip.lens].allSatisfy(\.complete),
              clip.input.state == .rendered || clip.input.state == .unnecessary,
              clip.calibration.identifier == proposal.uuidString,
              clip.calibration.version == chartVersion, (0...1).contains(confidence),
              adjustment.matrixRows.count == 3, adjustment.sourceTone.count >= 2,
              adjustment.sourceTone.count == adjustment.referenceTone.count,
              (0...1).contains(adjustment.strength),
              [adjustment.sourceTone, adjustment.referenceTone].allSatisfy({ curve in
                  zip(curve, curve.dropFirst()).allSatisfy { $0 < $1 }
              }) else { return .needsReview }
        if clip.calibration.state == .rendered { return .alreadyRendered }
        guard clip.calibration.state == .pending, clip.look.state != .rendered,
              clip.lens.state != .rendered else { return .needsReview }
        return .previewOnly
    }
}
