import Foundation
import simd

@main
enum OC06MultiCameraCheck {
    typealias Pair = OC06MultiCamera
    typealias RGB = SIMD3<Double>
    static let policy = Pair.Policy(minimumOverlap: 0.003, maximumClockUncertainty: 0.002, maximumFrameGap: 0.2)!
    static let settings = Pair.Settings(iso: 80, whiteBalanceGains: RGB(1.2, 1, 1.1))
    static let devices: Set<String> = ["m", "a", "b"]
    static let scene: [String: RGB] = ["leaf": RGB(0.13,0.34,0.08), "cloth": RGB(0.52,0.11,0.28),
                                        "fruit": RGB(0.61,0.31,0.12), "wall": RGB(0.44,0.49,0.51),
                                        "skin": RGB(0.43,0.25,0.18), "sky": RGB(0.08,0.20,0.47)]

    static func response(_ rgb: RGB, camera: String) -> RGB {
        // Reference camera is deliberately different from nominal chart colors.
        switch camera {
        case "m": return rgb * RGB(0.78,0.75,0.80)
        case "a": return RGB(0.65*rgb.x+0.025*rgb.y, 0.81*rgb.y+0.012*rgb.z, 0.67*rgb.z+0.018*rgb.x)
        default: return RGB(0.86*rgb.x+0.015*rgb.z, 0.62*rgb.y+0.025*rgb.x, 0.71*rgb.z+0.012*rgb.y)
        }
    }
    static func context(_ id: String, lens: String = "wide", conditions: String = "fixture-light") -> OC06Session.Context {
        OC06Session.Context(device: id, lens: lens, inputProfile: "camera-\(id)-linear-sRGB", conditions: conditions)
    }
    static func analysis(_ id: String, good: Bool = true) -> OC06Analysis {
        let metrics = OC06ErrorMetrics(mean: 0, maximum: 0)
        let report = OC06Validation(before: metrics, after: metrics, skinBefore: metrics, skinAfter: metrics,
                                    naturalBefore: metrics, naturalAfter: metrics)
        let candidate = OC06Candidate(chartVersion: "OC-06", gains: RGB(repeating: 1), toneInput: [0,1], toneOutput: [0,1],
                                      matrixRows: [RGB(1,0,0), RGB(0,1,0), RGB(0,0,1)], strength: 0, validation: report, confidence: 0.95)
        let samples = OC06Calibration.targets.enumerated().map { index, target in
            OC06Sample(index: index, target: target, observed: response(target, camera: id),
                       validPixelCount: 200, spread: 0.01, linearVariance: RGB(repeating: 0.0001))
        }
        return OC06Analysis(detected: good, corners: [.init(x: 0.1,y: 0.1), .init(x: 0.9,y: 0.1),
                                                      .init(x: 0.9,y: 0.9), .init(x: 0.1,y: 0.9)],
                            center: .init(x: 0.5, y: 0.5), guidance: good ? .ready : .reduceGlare,
                            samples: samples, candidate: good ? candidate : nil)
    }
    static func exposure(_ id: String, time: Double, uncertainty: Double = 0.001,
                         late: Double = 0, clock: String = "flash-bench-clock") -> Pair.Exposure {
        let offset = id == "m" ? 0.0 : id == "a" ? 7.0 : -3.0
        let shift = id == "m" ? 0.0 : id == "a" ? 0.002 : 0.004
        let local = time - offset + shift + late
        return Pair.Exposure(start: local, end: local+0.012, commonClockOffset: offset,
                             uncertainty: uncertainty, commonClockID: clock)
    }
    static func frame(_ pair: Pair, _ id: String, _ seq: UInt64, good: Bool = true,
                      uncertainty: Double = 0.001, late: Double = 0, clock: String = "flash-bench-clock",
                      round: UUID? = nil, lens: String = "wide") -> Pair.Frame {
        Pair.Frame(round: round ?? pair.round, sequence: seq, context: context(id,lens: lens), settings: settings,
                   exposure: exposure(id,time: 10+Double(seq)*0.1,uncertainty: uncertainty,late: late,clock: clock),
                   analysis: analysis(id, good: good))
    }
    static func collect(_ pair: inout Pair, _ ids: Set<String>, noOverlap: Bool = false) {
        for seq in UInt64(0)...2 {
            for id in ids.sorted() { pair.ingest(frame(pair,id,seq,late: noOverlap && id == "b" ? 0.05 : 0), device: id) }
        }
    }
    static func validate(_ pair: inout Pair, _ ids: Set<String>, corrupt: String? = nil,
                         late: String? = nil, seq: UInt64 = 3, sceneID: UUID = UUID()) {
        for id in ids.sorted() {
            let colors = scene.mapValues { response(corrupt == id ? RGB($0.z,$0.x,$0.y) : $0, camera: id) }
            pair.ingestScene(Pair.SceneFrame(round: pair.round, sceneID: sceneID, sequence: seq, context: context(id),
                                            settings: settings, exposure: exposure(id,time: 20,late: late == id ? 0.05 : 0),
                                            regions: colors), device: id)
        }
    }
    static func fresh() -> Pair { Pair(master: "m", devices: devices, policy: policy)! }
    static func assert(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { print("FAIL", message); exit(1) }
    }

    static func main() throws {
        assert(Pair.Policy(minimumOverlap: 0, maximumClockUncertainty: 0, maximumFrameGap: 0.2) == nil, "explicit overlap policy")
        var pair = fresh()
        assert(pair.reference == "m", "master default")
        collect(&pair, devices)
        assert(pair.stage == .validating && pair.proposal == nil, "chart only cannot approve")
        validate(&pair, devices)
        assert(pair.stage == .comparison, "three-device comparison")
        guard let proposal = pair.proposal else { exit(2) }
        assert(abs(proposal.chartOverlap.lowerBound-10.205) < 1e-7 && abs(proposal.chartOverlap.upperBound-10.211) < 1e-7,
               "clock corrected conservative overlap")
        assert(proposal.cameras.values.allSatisfy { $0.chartSequence == 2 }, "selected stable frames")
        assert(proposal.cameras["m"]!.transform.strength == 0, "reference identity")
        for id in ["a","b"] {
            let comparison = proposal.cameras[id]!, v = comparison.validation, s = proposal.scenes[id]!
            assert(v.after.mean < v.before.mean && v.skinAfter.mean < v.skinBefore.mean && v.naturalAfter.mean < v.naturalBefore.mean,
                   "relative chart and holdouts improved")
            assert(s.after.mean < s.before.mean && s.after.maximum < s.before.maximum, "untrained scene improved")
            print(id, "chart", v.before.mean, v.after.mean, "skin", v.skinBefore.mean, v.skinAfter.mean,
                  "natural", v.naturalBefore.mean, v.naturalAfter.mean, "scene", s.before.mean, s.after.mean)
        }
        let x = RGB(0.25,0.4,0.3)
        assert(proposal.cameras["m"]!.transform.correct(x) == x, "reference pixels unchanged")
        assert(!pair.decide(master: "a", proposal: proposal.id, apply: true), "non-master forbidden")
        var declined = pair
        assert(declined.decide(master: "m", proposal: proposal.id, apply: false) && declined.approvals.isEmpty && declined.proposal == nil, "master rejection")
        assert(pair.decide(master: "m", proposal: proposal.id, apply: true), "master approval")
        assert(pair.approvals[proposal.id]!.applications.values.allSatisfy { $0 == .pending }, "approval is separate from application")
        assert(pair.beginApplication(proposal: proposal.id, device: "a", context: context("a",lens: "tele"), settings: settings) == nil,
               "wrong lens blocked")
        let differentSettings = Pair.Settings(iso: 100, whiteBalanceGains: settings.whiteBalanceGains)
        assert(pair.beginApplication(proposal: proposal.id, device: "a", context: context("a"), settings: differentSettings) == nil,
               "wrong settings blocked")
        let first = pair.beginApplication(proposal: proposal.id, device: "a", context: context("a"), settings: settings)!
        let second = pair.beginApplication(proposal: proposal.id, device: "b", context: context("b"), settings: settings)!
        assert(!pair.restart(master: "m",devices: devices), "active attempts block restart")
        assert(pair.finishApplication(proposal: proposal.id, device: "a", attempt: first, failure: nil), "first applied")
        assert(pair.finishApplication(proposal: proposal.id, device: "b", attempt: second, failure: "network"), "partial failure")
        assert(pair.approvals[proposal.id]!.applications["a"] == .applied(first), "partial failure preserves success")
        let retry = pair.beginApplication(proposal: proposal.id, device: "b", context: context("b"), settings: settings)!
        assert(retry != second && !pair.finishApplication(proposal: proposal.id, device: "b", attempt: second, failure: nil), "stale attempt blocked")
        assert(pair.finishApplication(proposal: proposal.id, device: "b", attempt: retry, failure: nil), "retry success")
        let encoded = try JSONEncoder().encode(pair.approvals[proposal.id]!)
        let decoded = try JSONDecoder().decode(Pair.Approval.self, from: encoded)
        assert(decoded.applications["b"] == .applied(retry), "receipt roundtrip")
        assert(pair.restart(master: "m",devices: ["m","a","c"]), "new membership")
        assert(pair.beginApplication(proposal: proposal.id, device: "m", context: context("m"), settings: settings) == nil,
               "old pending cannot apply after restart")
        assert(pair.approvals[proposal.id] != nil && !pair.decide(master: "m", proposal: proposal.id, apply: true), "history kept, old approval blocked")
        print("PASS approval, rejection, partial application, retry, serialization and new membership")

        pair = fresh()
        pair.ingest(frame(pair,"b",0,good:false), device:"b")
        assert(pair.readiness["b"] == .requiresDecision(.chart(.reduceGlare)), "guidance failure visible")
        let obsolete = pair.round
        pair.ingest(frame(pair,"b",1),device:"b")
        assert(pair.readiness["b"] == .requiresDecision(.chart(.reduceGlare)), "no implicit wait or exclusion")
        assert(!pair.wait(master:"a",device:"b") && pair.wait(master:"m",device:"b"), "explicit master wait")
        pair.ingest(frame(pair,"b",2,round:obsolete),device:"b")
        assert(pair.readiness["b"] == .waiting(.chart(.reduceGlare)), "stale frame ignored")
        collect(&pair, devices)
        assert(pair.stage == .validating, "wait recollects full bundle")
        let obsolete2 = pair.round
        assert(pair.exclude(master:"m",device:"m") && pair.stage == .needsReference, "excluding basis requires reselect")
        assert(!pair.exclude(master:"m",device:"b"), "cannot calibrate only one camera")
        assert(!pair.selectReference(master:"a",device:"a") && pair.selectReference(master:"m",device:"a"), "master chooses basis")
        pair.ingest(frame(pair,"a",100,round:obsolete2),device:"a")
        collect(&pair,["a","b"])
        validate(&pair,["a","b"])
        assert(pair.proposal?.reference == "a" && pair.proposal?.cameras["m"] == nil, "excluded camera absent")
        assert(pair.proposal?.cameras["a"]?.transform.strength == 0, "changed basis identity")
        print("PASS explicit wait, exclusion, master reference reselection and stale frames")

        pair = fresh()
        pair.ingest(frame(pair,"b",0,uncertainty:.infinity),device:"b")
        assert(pair.readiness["b"] == .requiresDecision(.clock), "unknown uncertainty rejected")
        pair.ingest(frame(pair,"a",0,uncertainty:0.003),device:"a")
        assert(pair.readiness["a"] == .requiresDecision(.clock), "excessive uncertainty rejected")
        assert(pair.wait(master:"m",device:"b") && pair.readiness["a"] == .requiresDecision(.clock), "wait preserves other decisions")
        assert(pair.wait(master:"m",device:"a"), "second wait")
        pair.ingest(frame(pair,"m",0),device:"m")
        pair.ingest(frame(pair,"a",0,clock:"other"),device:"a")
        assert(pair.readiness["a"] == .requiresDecision(.clock), "independent clocks rejected")
        pair = fresh()
        collect(&pair,devices,noOverlap:true)
        assert(pair.stage == .collecting && pair.proposal == nil, "nonoverlapping exposure blocked")
        pair.timeout(round:pair.round,device:"b")
        assert(pair.readiness["b"] == .requiresDecision(.noOverlap), "sync timeout reason")
        pair = fresh()
        pair.timeout(round:pair.round,device:"b")
        assert(pair.readiness["b"] == .requiresDecision(.timedOut), "missing camera timeout reason")
        pair = fresh()
        pair.ingest(frame(pair,"b",0),device:"b")
        pair.ingest(frame(pair,"b",1,lens:"tele"),device:"b")
        assert(pair.readiness["b"] == .requiresDecision(.unstable), "changed camera context resets stable run")
        pair = fresh()
        collect(&pair,devices)
        pair.timeout(round:pair.round,device:"b")
        assert(pair.readiness["b"] == .requiresDecision(.timedOut), "missing independent scene timeout")
        pair = fresh()
        collect(&pair,devices)
        validate(&pair,devices,late:"b")
        assert(pair.proposal == nil, "independent scene overlap required")
        pair.timeout(round:pair.round,device:"b")
        assert(pair.readiness["b"] == .requiresDecision(.noOverlap), "independent scene timeout")
        pair = fresh()
        collect(&pair,devices)
        validate(&pair,devices,corrupt:"b")
        assert(pair.proposal == nil && pair.readiness["b"] == .requiresDecision(.independentScene), "independent scene degradation blocks approval")
        print("PASS unknown/excessive clock error, different clocks, exposure and scene nonoverlap, timeout, instability, and independent scene failure")
    }
}
