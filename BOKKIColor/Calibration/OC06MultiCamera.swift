import Foundation
import simd

/// A master-owned, serialized calibration session. Inputs are color-managed linear
/// sRGB observations, before any creative look or previous calibration is applied.
public struct OC06MultiCamera {
    public typealias DeviceID = String
    public typealias RGB = SIMD3<Double>

    public struct Policy {
        public let minimumOverlap, maximumClockUncertainty, maximumFrameGap: Double
        public init?(minimumOverlap: Double, maximumClockUncertainty: Double, maximumFrameGap: Double) {
            guard minimumOverlap.isFinite, minimumOverlap > 0,
                  maximumClockUncertainty.isFinite, maximumClockUncertainty >= 0,
                  maximumFrameGap.isFinite, maximumFrameGap > 0 else { return nil }
            self.minimumOverlap = minimumOverlap
            self.maximumClockUncertainty = maximumClockUncertainty
            self.maximumFrameGap = maximumFrameGap
        }
    }
    /// The capture adapter supplies actual sensor exposure bounds in its local
    /// monotonic clock, with a measured offset to a shared clock and bounded error
    /// at both endpoints. For rolling shutter use the conservative region bounds.
    /// File or presentation timestamps alone do not provide these measurements.
    public struct Exposure: Codable, Sendable {
        public let start, end, commonClockOffset, uncertainty: Double
        public let commonClockID: String
        public init(start: Double, end: Double, commonClockOffset: Double,
                    uncertainty: Double, commonClockID: String) {
            self.start = start; self.end = end; self.commonClockOffset = commonClockOffset
            self.uncertainty = uncertainty; self.commonClockID = commonClockID
        }
        fileprivate func guaranteedInterval(_ policy: Policy) -> ClosedRange<Double>? {
            guard [start, end, commonClockOffset, uncertainty].allSatisfy(\.isFinite),
                  uncertainty >= 0, uncertainty <= policy.maximumClockUncertainty,
                  !commonClockID.isEmpty else { return nil }
            let lower = start + commonClockOffset + uncertainty
            let upper = end + commonClockOffset - uncertainty
            guard lower.isFinite, upper.isFinite, upper - lower >= policy.minimumOverlap else { return nil }
            return lower...upper
        }
    }
    public struct Settings: Codable, Equatable, Sendable {
        public let iso: Double
        public let whiteBalanceGains: RGB
        public init(iso: Double, whiteBalanceGains: RGB) {
            self.iso = iso; self.whiteBalanceGains = whiteBalanceGains
        }
        fileprivate var valid: Bool {
            iso.isFinite && iso > 0 && (0..<3).allSatisfy { whiteBalanceGains[$0].isFinite && whiteBalanceGains[$0] > 0 }
        }
    }
    public struct Frame {
        public let round: UUID
        public let sequence: UInt64
        public let context: OC06Session.Context
        public let settings: Settings
        public let exposure: Exposure
        public let analysis: OC06Analysis
        public init(round: UUID, sequence: UInt64, context: OC06Session.Context,
                    settings: Settings, exposure: Exposure, analysis: OC06Analysis) {
            self.round = round; self.sequence = sequence; self.context = context
            self.settings = settings; self.exposure = exposure; self.analysis = analysis
        }
    }
    /// Measurements of the same corresponding regions in a separate scene, taken
    /// with the same camera configuration and without applying the proposal.
    public struct SceneFrame {
        public let round, sceneID: UUID
        public let sequence: UInt64
        public let context: OC06Session.Context
        public let settings: Settings
        public let exposure: Exposure
        public let regions: [String: RGB]
        public init(round: UUID, sceneID: UUID, sequence: UInt64, context: OC06Session.Context,
                    settings: Settings, exposure: Exposure, regions: [String: RGB]) {
            self.round = round; self.sceneID = sceneID; self.sequence = sequence
            self.context = context; self.settings = settings; self.exposure = exposure; self.regions = regions
        }
    }
    public enum Failure: Equatable {
        case chart(OC06Guidance), invalidSamples, invalidCapture, clock, unstable, noOverlap
        case timedOut, mismatchedConditions, relativeFit, independentScene
    }
    public enum Readiness: Equatable {
        case collecting, ready, waiting(Failure), requiresDecision(Failure), excluded
    }
    public enum Stage: Equatable { case collecting, needsReference, validating, comparison, approved, rejected }
    public enum Application: Equatable, Codable, Sendable {
        case pending, applying(UUID), applied(UUID), failed(UUID, String)
    }
    public struct RelativeTransform: Codable, Sendable {
        public let gains: RGB
        public let sourceTone, referenceTone: [Double]
        public let matrixRows: [RGB]
        public let strength: Double

        fileprivate func tone(_ value: RGB) -> RGB {
            let balanced = value * gains
            let y = OC06MultiCamera.luma(balanced)
            guard y > 1e-9 else { return .zero }
            let index = sourceTone.indices.dropLast().first { y < sourceTone[$0+1] } ?? sourceTone.count-2
            let fraction = (y-sourceTone[index])/(sourceTone[index+1]-sourceTone[index])
            let target = referenceTone[index] + fraction*(referenceTone[index+1]-referenceTone[index])
            return balanced * (target/y)
        }
        public func unclipped(_ value: RGB) -> RGB {
            guard matrixRows.count == 3, sourceTone.count >= 2, sourceTone.count == referenceTone.count,
                  zip(sourceTone, sourceTone.dropFirst()).allSatisfy({ $1 > $0 }),
                  (0...1).contains(strength) else { return value }
            let input = tone(value)
            let result = RGB(simd_dot(matrixRows[0], input), simd_dot(matrixRows[1], input), simd_dot(matrixRows[2], input))
            return value + strength * (result-value)
        }
        public func correct(_ value: RGB) -> RGB {
            simd_clamp(unclipped(value), .zero, RGB(repeating: 1))
        }
    }
    public struct Comparison: Codable, Sendable {
        public let context: OC06Session.Context
        public let settings: Settings
        public let transform: RelativeTransform
        public let validation: OC06Validation
        public let samples: [OC06Sample]
        public let chartConfidence: Double
        public let chartSequence: UInt64
        public let chartExposure: Exposure
        public let outOfGamutBefore, outOfGamutAfter: Int
        public let channelClippedBefore, channelClippedAfter: Int
    }
    public struct SceneComparison: Codable, Sendable {
        public let before, after: OC06ErrorMetrics
        public let outOfGamutBefore, outOfGamutAfter: Int
        public let channelClippedBefore, channelClippedAfter: Int
        public let sequence: UInt64
        public let exposure: Exposure
        public let regions: [String: RGB]
    }
    public struct Proposal: Codable, Sendable {
        public let id, round: UUID
        public let master, reference: DeviceID
        public let chartOverlap: ClosedRange<Double>
        public let cameras: [DeviceID: Comparison]
        public let referenceSceneID: UUID
        public let sceneOverlap: ClosedRange<Double>
        public let scenes: [DeviceID: SceneComparison]
    }
    public struct Approval: Codable, Sendable {
        public let proposal: Proposal
        public fileprivate(set) var applications: [DeviceID: Application]
    }

    public let master: DeviceID
    public let policy: Policy
    public private(set) var round = UUID()
    public private(set) var reference: DeviceID?
    public private(set) var readiness: [DeviceID: Readiness] = [:]
    public private(set) var stage: Stage = .collecting
    public private(set) var proposal: Proposal?
    public private(set) var approvals: [UUID: Approval] = [:]
    private var frames: [DeviceID: [Frame]] = [:]
    private var consecutive: [DeviceID: Int] = [:]
    private var sequences: [DeviceID: UInt64] = [:]
    private var comparisons: [DeviceID: Comparison] = [:]
    private var chartOverlap: ClosedRange<Double>?
    private var clockID: String?
    private var sceneID: UUID?
    private var scenes: [DeviceID: SceneFrame] = [:]

    public init?(master: DeviceID, devices: Set<DeviceID>, policy: Policy) {
        guard devices.count >= 2, devices.contains(master), devices.allSatisfy({ !$0.isEmpty }) else { return nil }
        self.master = master; self.policy = policy; self.reference = master
        readiness = Dictionary(uniqueKeysWithValues: devices.map { ($0, .collecting) })
    }
    private var participants: Set<DeviceID> { Set(readiness.keys.filter { readiness[$0] != .excluded }) }
    private var editable: Bool { stage != .approved && stage != .rejected }

    /// Start a new collection epoch. Earlier approvals and their application receipts
    /// remain addressable by ID; they cannot authorize any new participant.
    @discardableResult
    public mutating func restart(master actor: DeviceID, devices: Set<DeviceID>) -> Bool {
        guard actor == master, devices.count >= 2, devices.contains(master), devices.allSatisfy({ !$0.isEmpty }),
              approvals.values.allSatisfy({ !$0.applications.values.contains(where: {
                  if case .applying = $0 { return true }; return false
              }) }) else { return false }
        readiness = Dictionary(uniqueKeysWithValues: devices.map { ($0, .collecting) })
        reference = master
        resetCollection()
        return true
    }
    private mutating func resetCollection(preservingFailures: Bool = false) {
        let failures = preservingFailures ? readiness.filter {
            if case .requiresDecision = $0.value { return true }; return false
        } : [:]
        round = UUID(); proposal = nil; frames = [:]; consecutive = [:]; sequences = [:]
        comparisons = [:]; chartOverlap = nil; clockID = nil; sceneID = nil; scenes = [:]
        for id in participants { readiness[id] = failures[id] ?? .collecting }
        stage = reference == nil ? .needsReference : .collecting
    }
    @discardableResult
    public mutating func selectReference(master actor: DeviceID, device: DeviceID) -> Bool {
        guard editable, actor == master, participants.contains(device) else { return false }
        if reference != device { reference = device; resetCollection(preservingFailures: true) }
        return true
    }
    @discardableResult
    public mutating func exclude(master actor: DeviceID, device: DeviceID) -> Bool {
        guard editable, actor == master, participants.contains(device), participants.count > 2 else { return false }
        readiness[device] = .excluded
        if reference == device { reference = nil }
        resetCollection(preservingFailures: true)
        return true
    }
    @discardableResult
    public mutating func wait(master actor: DeviceID, device: DeviceID) -> Bool {
        guard actor == master, editable, case .requiresDecision(let reason) = readiness[device] else { return false }
        // Recollect the entire synchronized bundle so no pre-failure frame can be reused.
        resetCollection(preservingFailures: true)
        readiness[device] = .waiting(reason)
        return true
    }
    private mutating func fail(_ device: DeviceID, _ reason: Failure) {
        readiness[device] = .requiresDecision(reason)
        frames[device] = nil; consecutive[device] = nil; proposal = nil
    }
    /// Supply an explicit failure from the capture transport, including timeout.
    public mutating func timeout(round token: UUID, device: DeviceID) {
        guard token == round, participants.contains(device), stage == .collecting || stage == .validating else { return }
        if case .requiresDecision = readiness[device] { return }
        fail(device, readiness[device] == .ready ? .noOverlap : .timedOut)
    }
    public mutating func ingest(_ frame: Frame, device: DeviceID) {
        guard stage == .collecting, frame.round == round, participants.contains(device),
              sequences[device].map({ frame.sequence > $0 }) ?? true else { return }
        if case .requiresDecision = readiness[device] { return }
        sequences[device] = frame.sequence
        guard frame.context.device == device, frame.settings.valid, !frame.context.lens.isEmpty,
              !frame.context.inputProfile.isEmpty, !frame.context.conditions.isEmpty else { fail(device, .invalidCapture); return }
        guard frame.exposure.guaranteedInterval(policy) != nil,
              clockID == nil || clockID == frame.exposure.commonClockID else { fail(device, .clock); return }
        clockID = frame.exposure.commonClockID
        guard frame.analysis.detected, frame.analysis.guidance == .ready else { fail(device, .chart(frame.analysis.guidance)); return }
        guard let candidate = frame.analysis.candidate, candidate.chartVersion == "OC-06",
              (0...1).contains(candidate.confidence), candidate.confidence > 0,
              Self.validSamples(frame.analysis.samples), frame.analysis.corners.count == 4,
              frame.analysis.corners.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { fail(device, .invalidSamples); return }
        let previous = frames[device]?.last
        if let previous {
            let gap = frame.exposure.start - previous.exposure.start
            guard frame.context == previous.context, frame.settings == previous.settings,
                  Self.sameDuration(frame.exposure, previous.exposure),
                  gap > 0, gap <= policy.maximumFrameGap,
                  zip(frame.analysis.corners, previous.analysis.corners).allSatisfy({ hypot($0.x-$1.x, $0.y-$1.y) <= 0.012 }),
                  zip(frame.analysis.samples, previous.analysis.samples).allSatisfy({ simd_reduce_max(simd_abs($0.observed-$1.observed)) <= 0.035 }) else {
                fail(device, .unstable); return
            }
        }
        consecutive[device, default: 0] += 1
        frames[device, default: []].append(frame)
        if frames[device]!.count > 16 { frames[device]!.removeFirst() }
        readiness[device] = consecutive[device]! >= 3 ? .ready : .collecting
        prepareChart()
    }
    private static func validSamples(_ samples: [OC06Sample]) -> Bool {
        samples.count == 37 && samples.enumerated().allSatisfy { index, sample in
            sample.index == index && sample.target == OC06Calibration.targets[index] && validRGB(sample.observed)
                && sample.validPixelCount >= 30 && sample.spread.isFinite && (0...0.13).contains(sample.spread)
                && (0..<3).allSatisfy { sample.linearVariance[$0].isFinite && sample.linearVariance[$0] >= 0 }
        }
    }
    private static func sameDuration(_ lhs: Exposure, _ rhs: Exposure) -> Bool {
        let a = lhs.end-lhs.start, b = rhs.end-rhs.start
        return abs(a-b) <= max(0.000001, 0.01 * max(a,b))
    }
    private static func validRGB(_ value: RGB) -> Bool { (0..<3).allSatisfy { (0...1).contains(value[$0]) } }

    private mutating func prepareChart() {
        guard participants.count >= 2, let reference,
              participants.allSatisfy({ readiness[$0] == .ready }) else { return }
        // Every chosen frame must itself complete a stable three-frame run.
        var intervals: [DeviceID: [(Frame, ClosedRange<Double>)]] = [:]
        for id in participants {
            guard let cameraFrames = frames[id], let count = consecutive[id] else { return }
            let skip = max(0, cameraFrames.count - max(0, count-2))
            intervals[id] = cameraFrames.dropFirst(skip).compactMap { frame in
                frame.exposure.guaranteedInterval(policy).map { (frame, $0) }
            }
        }
        // Search every possible intersection start rather than relying on nearest
        // frame time. For a given start use the eligible frame with latest end.
        let starts = intervals.values.flatMap { $0.map { $0.1.lowerBound } }.sorted(by: >)
        for start in starts {
            var selected: [DeviceID: Frame] = [:]
            var end = Double.infinity
            for id in participants {
                guard let entry = intervals[id]?.filter({ $0.1.lowerBound <= start && $0.1.upperBound - start >= policy.minimumOverlap })
                    .max(by: { $0.1.upperBound < $1.1.upperBound }) else { continue }
                selected[id] = entry.0; end = min(end, entry.1.upperBound)
            }
            guard selected.count == participants.count, let base = selected[reference] else { continue }
            var result: [DeviceID: Comparison] = [:]
            for (id, frame) in selected {
                guard frame.context.conditions == base.context.conditions else { fail(id, .mismatchedConditions); continue }
                guard let comparison = Self.compare(frame, reference: base, identity: id == reference) else { fail(id, .relativeFit); continue }
                result[id] = comparison
            }
            guard result.count == participants.count else { return }
            comparisons = result; chartOverlap = start...end; stage = .validating
            for id in participants { readiness[id] = .collecting }
            return
        }
        // Keep buffering; a caller can report a timeout if no bundle becomes available.
    }

    public mutating func ingestScene(_ frame: SceneFrame, device: DeviceID) {
        guard stage == .validating, frame.round == round, let camera = comparisons[device],
              sequences[device].map({ frame.sequence > $0 }) ?? true, let chartOverlap else { return }
        if case .requiresDecision = readiness[device] { return }
        sequences[device] = frame.sequence
        guard frame.context == camera.context, frame.settings == camera.settings,
              Self.sameDuration(frame.exposure, camera.chartExposure),
              frame.exposure.commonClockID == clockID,
              let interval = frame.exposure.guaranteedInterval(policy), interval.lowerBound > chartOverlap.upperBound,
              frame.exposure.start + frame.exposure.commonClockOffset - frame.exposure.uncertainty >
                  camera.chartExposure.end + camera.chartExposure.commonClockOffset + camera.chartExposure.uncertainty else {
            fail(device, .invalidCapture); return
        }
        guard frame.regions.count >= 3, frame.regions.keys.allSatisfy({ !$0.isEmpty }),
              frame.regions.values.allSatisfy(Self.validRGB) else { fail(device, .independentScene); return }
        guard sceneID == nil || sceneID == frame.sceneID else { fail(device, .independentScene); return }
        sceneID = frame.sceneID; scenes[device] = frame
        readiness[device] = .ready
        guard let reference, let base = scenes[reference], scenes.count == participants.count,
              participants.allSatisfy({ readiness[$0] == .ready }) else { return }
        let intervals = scenes.values.compactMap { $0.exposure.guaranteedInterval(policy) }
        guard let start = intervals.map(\.lowerBound).max(), let end = intervals.map(\.upperBound).min(),
              end - start >= policy.minimumOverlap else { return }
        let keys = base.regions.keys.sorted()
        var evaluations: [DeviceID: SceneComparison] = [:]
        for (id, scene) in scenes {
            guard scene.regions.keys.sorted() == keys, let comparison = comparisons[id] else { fail(id, .independentScene); continue }
            let input = keys.map { scene.regions[$0]! }, goal = keys.map { base.regions[$0]! }
            let before = Self.metrics(input, goal: goal)
            let after = Self.metrics(input.map(comparison.transform.correct), goal: goal)
            let output = input.map(comparison.transform.unclipped)
            let clippedBefore = input.filter(Self.outOfGamut).count
            let clippedAfter = output.filter(Self.outOfGamut).count
            let channelsBefore = input.filter(Self.channelClipped).count
            let channelsAfter = output.filter(Self.channelClipped).count
            guard Self.improved(before, after: after), after.maximum <= before.maximum + 0.00001,
                  clippedAfter <= clippedBefore, channelsAfter <= channelsBefore else { fail(id, .independentScene); continue }
            evaluations[id] = SceneComparison(before: before, after: after, outOfGamutBefore: clippedBefore,
                                              outOfGamutAfter: clippedAfter, channelClippedBefore: channelsBefore,
                                              channelClippedAfter: channelsAfter, sequence: scene.sequence,
                                              exposure: scene.exposure, regions: scene.regions)
        }
        guard evaluations.count == participants.count else { return }
        proposal = Proposal(id: UUID(), round: round, master: master, reference: reference,
                            chartOverlap: chartOverlap, cameras: comparisons, referenceSceneID: frame.sceneID,
                            sceneOverlap: start...end, scenes: evaluations)
        stage = .comparison
    }

    /// The master authorizes one immutable comparison set. Approval records do not
    /// assert that remote rendering succeeded. Each target reports its own attempt.
    @discardableResult
    public mutating func decide(master actor: DeviceID, proposal id: UUID, apply: Bool) -> Bool {
        guard stage == .comparison, actor == master, let proposal, proposal.id == id,
              proposal.round == round, participants == Set(proposal.cameras.keys) else { return false }
        if apply {
            approvals[id] = Approval(proposal: proposal, applications: proposal.cameras.mapValues { _ in .pending })
            stage = .approved
        } else { self.proposal = nil; stage = .rejected }
        return true
    }
    /// Only a current approved proposal is eligible to begin (or retry) applying.
    /// A retry uses a fresh attempt identifier and the same approved transform.
    public mutating func beginApplication(proposal id: UUID, device: DeviceID,
                                          context: OC06Session.Context, settings: Settings) -> UUID? {
        guard stage == .approved, proposal?.id == id, let approval = approvals[id],
              approval.proposal.cameras[device]?.context == context,
              approval.proposal.cameras[device]?.settings == settings,
              let state = approval.applications[device] else { return nil }
        switch state {
        case .pending, .failed:
            let attempt = UUID()
            approvals[id]?.applications[device] = .applying(attempt)
            return attempt
        case .applying, .applied: return nil
        }
    }
    public mutating func finishApplication(proposal id: UUID, device: DeviceID, attempt: UUID,
                                           failure: String?) -> Bool {
        guard let approval = approvals[id], approval.applications[device] == .applying(attempt) else { return false }
        if let failure {
            guard !failure.isEmpty else { return false }
            approvals[id]?.applications[device] = .failed(attempt, failure)
        } else { approvals[id]?.applications[device] = .applied(attempt) }
        return true
    }

    private static func luma(_ value: RGB) -> Double { simd_dot(value, RGB(0.2126, 0.7152, 0.0722)) }
    private static let identityRows = [RGB(1,0,0), RGB(0,1,0), RGB(0,0,1)]
    private static func outOfGamut(_ value: RGB) -> Bool { simd_reduce_min(value) < -0.00001 || simd_reduce_max(value) > 1.00001 }
    private static func channelClipped(_ value: RGB) -> Bool { simd_reduce_min(value) <= 0.00001 || simd_reduce_max(value) >= 0.99999 }
    private static func metrics(_ input: [RGB], goal: [RGB]) -> OC06ErrorMetrics {
        let errors = zip(input, goal).map { OC06Calibration.deltaE2000($0, $1) }
        return OC06ErrorMetrics(mean: errors.reduce(0,+)/Double(errors.count), maximum: errors.max() ?? 0)
    }
    private static func improved(_ before: OC06ErrorMetrics, after: OC06ErrorMetrics) -> Bool {
        before.mean <= 0.10 ? after.mean <= before.mean + 0.00001 : after.mean < before.mean - 0.00001
    }
    private static func compare(_ frame: Frame, reference: Frame, identity: Bool) -> Comparison? {
        let samples = frame.analysis.samples, target = reference.analysis.samples.map(\.observed)
        let input = samples.map(\.observed)
        let skin = Array(16..<24), natural = [25,26,27,28,30,31]
        func report(_ transform: RelativeTransform) -> OC06Validation {
            let output = input.map(transform.correct)
            func measure(_ values: [RGB], indices: [Int]) -> OC06ErrorMetrics {
                metrics(indices.map { values[$0] }, goal: indices.map { target[$0] })
            }
            return OC06Validation(before: metrics(input, goal: target), after: metrics(output, goal: target),
                                  skinBefore: measure(input, indices: skin), skinAfter: measure(output, indices: skin),
                                  naturalBefore: measure(input, indices: natural), naturalAfter: measure(output, indices: natural))
        }
        let unchanged = RelativeTransform(gains: RGB(repeating: 1), sourceTone: [0,1], referenceTone: [0,1],
                                          matrixRows: identityRows, strength: 0)
        let before = report(unchanged)
        func comparison(_ transform: RelativeTransform, _ validation: OC06Validation) -> Comparison {
            Comparison(context: frame.context, settings: frame.settings, transform: transform, validation: validation,
                       samples: samples, chartConfidence: frame.analysis.candidate!.confidence,
                       chartSequence: frame.sequence, chartExposure: frame.exposure,
                       outOfGamutBefore: input.filter(outOfGamut).count,
                       outOfGamutAfter: input.map(transform.unclipped).filter(outOfGamut).count,
                       channelClippedBefore: input.filter(channelClipped).count,
                       channelClippedAfter: input.map(transform.unclipped).filter(channelClipped).count)
        }
        if identity || before.before.mean <= 0.10 { return comparison(unchanged, before) }
        guard simd_reduce_min(input[34]) > 0.025 else { return nil }
        let gains = target[34]/input[34]
        guard simd_reduce_min(gains) > 0.35, simd_reduce_max(gains) < 3 else { return nil }
        let sourceTone = [0.0] + (8..<16).map { luma(input[$0]*gains) }
        let referenceTone = [0.0] + (8..<16).map { luma(target[$0]) }
        guard zip(sourceTone, sourceTone.dropFirst()).allSatisfy({ $1-$0 > 0.0001 }),
              zip(referenceTone, referenceTone.dropFirst()).allSatisfy({ $1-$0 > 0.0001 }) else { return nil }
        let preliminary = RelativeTransform(gains: gains, sourceTone: sourceTone, referenceTone: referenceTone,
                                            matrixRows: identityRows, strength: 1)
        // Extrapolate the final gray interval. Hold every skin and six natural
        // regions out of fitting, along with central ring endpoints.
        let training = Array(0..<8) + [24,29]
        let values = training.map { preliminary.tone(input[$0]) }
        let regularization = 0.0001
        var rows: [RGB] = []
        for channel in 0..<3 {
            var system = Array(repeating: Array(repeating: 0.0, count: 4), count: 3)
            for i in 0..<3 {
                for j in 0..<3 {
                    system[i][j] = (i == j ? regularization : 0) + values.reduce(0) { $0+$1[i]*$1[j] }
                }
                system[i][3] = (i == channel ? regularization : 0) + zip(values,training).reduce(0) { $0+$1.0[i]*target[$1.1][channel] }
            }
            guard let row = solve(system), simd_reduce_min(row) > -0.60, simd_reduce_max(row) < 1.75 else { return nil }
            rows.append(row)
        }
        var best: Comparison?
        for strength in [1.0, 0.75, 0.5, 0.25] {
            let transform = RelativeTransform(gains: gains, sourceTone: sourceTone, referenceTone: referenceTone,
                                              matrixRows: rows, strength: strength)
            let validation = report(transform)
            let orderedSkin = [16,20].allSatisfy { start in
                let levels = (start..<start+4).map { luma(transform.correct(input[$0])) }
                return zip(levels, levels.dropFirst()).allSatisfy { $1 > $0 }
            }
            guard orderedSkin, improved(validation.before, after: validation.after),
                  validation.skinAfter.mean <= validation.skinBefore.mean + 0.00001,
                  validation.skinAfter.maximum <= validation.skinBefore.maximum + 0.00001,
                  validation.naturalAfter.mean <= validation.naturalBefore.mean + 0.00001,
                  validation.naturalAfter.maximum <= validation.naturalBefore.maximum + 0.00001 else { continue }
            let result = comparison(transform, validation)
            // Saturation at display black/white is a legitimate endpoint, but
            // record any out-of-gamut output and avoid clipping the holdouts.
            guard (skin+natural).allSatisfy({ !outOfGamut(transform.unclipped(input[$0])) }) else { continue }
            if best == nil || validation.after.mean < best!.validation.after.mean { best = result }
        }
        return best
    }
    private static func solve(_ system: [[Double]]) -> RGB? {
        var matrix = system
        for i in 0..<3 {
            let pivot = (i..<3).max { abs(matrix[$0][i]) < abs(matrix[$1][i]) }!
            guard abs(matrix[pivot][i]) > 1e-9 else { return nil }
            matrix.swapAt(i,pivot)
            let scale = matrix[i][i]
            for j in i...3 { matrix[i][j] /= scale }
            for j in 0..<3 where j != i {
                let factor = matrix[j][i]
                for k in i...3 { matrix[j][k] -= factor*matrix[i][k] }
            }
        }
        let result = RGB(matrix[0][3], matrix[1][3], matrix[2][3])
        return (0..<3).allSatisfy { result[$0].isFinite } ? result : nil
    }
}
