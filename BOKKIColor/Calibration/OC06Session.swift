import Foundation

/// A camera owner keeps one session for the lifetime of the app, not one per clip.
/// Pass monotonic capture timestamps in seconds. All calls must be serialized.
public struct OC06Session {
    public enum Stage: Equatable { case idle, recordingIndicator, question, guiding(OC06Guidance), comparison, suppressed }
    public struct Context: Codable, Equatable, Sendable {
        public let device, lens, inputProfile, conditions: String
        public init(device: String, lens: String, inputProfile: String, conditions: String) {
            self.device = device
            self.lens = lens
            self.inputProfile = inputProfile
            self.conditions = conditions
        }
    }

    /// A saved proposal never implies that pixels in any particular clip were changed.
    public struct Profile: Codable, Sendable {
        public let id: UUID
        public let context: Context
        public let candidate: OC06Candidate
        public let observations: [OC06Sample]
        public let capturedAt: Date
    }

    public private(set) var stage: Stage = .idle
    public private(set) var pending: Profile?
    public private(set) var approved: Profile?
    private var collecting = false
    private var deferred = false
    private var recording = false
    private var waitForExit = false
    private var previous: (time: Double, context: Context, frame: OC06Analysis)?
    private var count = 0
    private var lastTime = -Double.infinity
    public init() {}

    private mutating func resetSamples() {
        previous = nil
        count = 0
    }

    /// Notify immediately on a recording boundary, even before the next analysis.
    public mutating func setRecording(_ value: Bool) {
        guard value != recording else { return }
        recording = value
        resetSamples()
        guard stage != .suppressed else { return }
        if value {
            deferred = stage == .question
            pending = nil
            stage = .idle
        } else {
            stage = deferred ? .question : (collecting ? .guiding(.align) : .idle)
            deferred = false
        }
    }

    public mutating func answer(start: Bool) {
        guard stage == .question, !recording else { return }
        collecting = start
        stage = start ? .guiding(.align) : .suppressed
        resetSamples()
    }

    public mutating func ingest(_ frame: OC06Analysis, time: Double, context: Context) {
        guard stage != .suppressed, time.isFinite, time > lastTime else { return }
        lastTime = time
        if let pending {
            guard pending.context != context else { return }
            self.pending = nil
            collecting = true
            resetSamples()
        }
        if waitForExit {
            if !frame.detected { waitForExit = false }
            return
        }
        if recording {
            deferred = deferred || (frame.detected && !collecting)
            stage = frame.detected ? .recordingIndicator : .idle
            return
        }
        guard collecting else {
            if frame.detected { stage = .question }
            return
        }
        guard frame.detected, frame.guidance == .ready, let candidate = frame.candidate,
              frame.corners.count == 4, frame.samples.count == 37 else {
            resetSamples()
            stage = .guiding(frame.detected ? frame.guidance : .align)
            return
        }

        // Provisional limits for sampled preview frames. Recheck on actual cameras.
        let stable = previous.map { old in
            old.context == context && time - old.time <= 0.6 &&
            zip(old.frame.corners, frame.corners).allSatisfy { a, b in
                hypot(a.x - b.x, a.y - b.y) <= 0.012
            } && zip(old.frame.samples, frame.samples).allSatisfy { a, b in
                a.index == b.index && abs(a.observed.x - b.observed.x) <= 0.035 &&
                abs(a.observed.y - b.observed.y) <= 0.035 && abs(a.observed.z - b.observed.z) <= 0.035
            }
        } ?? false
        count = stable ? count + 1 : 1
        previous = (time, context, frame)
        guard count >= 3 else { stage = .guiding(.align); return }
        pending = Profile(id: UUID(), context: context, candidate: candidate,
                          observations: frame.samples, capturedAt: Date())
        stage = .comparison
        resetSamples()
    }

    /// Reject a delayed tap on a comparison for a different lens or proposal.
    @discardableResult
    public mutating func decide(id: UUID, context: Context, apply: Bool) -> Bool {
        guard !recording, stage == .comparison, let pending, pending.id == id,
              pending.context == context else { return false }
        if apply { approved = pending }
        self.pending = nil
        collecting = false
        waitForExit = true
        stage = .idle
        return true
    }

    public func correction(for context: Context) -> OC06Candidate? {
        guard let profile = approved, profile.context == context else { return nil }
        return profile.candidate
    }

    /// Explicit save only. No automatic restore on relaunch or overwrite of prior profiles.
    @discardableResult
    public func saveApproved(in directory: URL) throws -> URL {
        guard let approved else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(approved.id.uuidString + ".json")
        try JSONEncoder().encode(approved).write(to: url, options: .withoutOverwriting)
        return url
    }
}
