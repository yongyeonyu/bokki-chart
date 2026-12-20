import Foundation

enum OC06ProfileCheck {
    typealias Packet = OC06ProfileHandoff
    static func verify(session: inout OC06MultiCamera, device: String, context: OC06Session.Context,
                       settings: OC06MultiCamera.Settings, output: URL) throws {
        let proposal = session.proposal!
        let source = UUID()
        func clip(_ state: Packet.Step.State, start: Int64 = 0,
                  input: Packet.Step.State = .unnecessary, look: Packet.Step.State = .pending) -> Packet.Clip {
            .init(source: source, startFrame: start, frameCount: 60, input: .init(input),
                  calibration: .init(state, identifier: proposal.id.uuidString, version: "OC-06"),
                  look: .init(look, identifier: "shotguide-golden_years_film", version: "1"),
                  lens: .init(.unnecessary))
        }
        func make(_ session: OC06MultiCamera, _ item: Packet.Clip) throws -> Packet {
            try Packet(session: session, device: device, context: context, destination: .filter, clip: item)
        }
        let pending = clip(.pending)
        precondition((try? make(session, pending)) == nil)
        precondition(session.decide(master: proposal.master, proposal: proposal.id, apply: true))
        let packet = try make(session, pending)
        let json = try JSONEncoder().encode(packet)
        try json.write(to: output, options: .atomic)
        let saved = try JSONDecoder().decode(Packet.self, from: Data(contentsOf: output))
        precondition(saved.action(for: .filter, expected: pending) == .previewOnly)
        precondition(saved.action(for: .cam, expected: pending) == .needsReview)
        precondition(saved.action(for: .filter, expected: clip(.pending, start: 60)) == .needsReview)
        precondition((try? make(session, clip(.pending, input: .unknown))) == nil)
        precondition((try? make(session, clip(.pending, look: .rendered))) == nil)
        precondition((try? make(session, clip(.rendered))) == nil)
        var broken = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        for (field, value) in [("schema", "future"), ("purpose", "photoPaletteSuggestion")] {
            let original = broken[field]
            broken[field] = value
            let data = try JSONSerialization.data(withJSONObject: broken)
            let foreign = try JSONDecoder().decode(Packet.self, from: data)
            precondition(foreign.action(for: .filter, expected: pending) == .needsReview)
            broken[field] = original
        }
        let attempt = session.beginApplication(proposal: proposal.id, device: device,
                                               context: context, settings: settings)!
        precondition((try? make(session, pending)) == nil)
        precondition(session.finishApplication(proposal: proposal.id, device: device, attempt: attempt, failure: nil))
        let rendered = try make(session, clip(.rendered))
        precondition(rendered.action(for: .filter, expected: clip(.rendered)) == .alreadyRendered)
        precondition((try? make(session, pending)) == nil)
        precondition(session.restart(master: proposal.master, devices: Set(proposal.cameras.keys)))
        precondition((try? make(session, pending)) == nil)
        print("PASS approved profile, review only, recipient/range/history conflicts, version/purpose, completed clip, restart")
    }
}
