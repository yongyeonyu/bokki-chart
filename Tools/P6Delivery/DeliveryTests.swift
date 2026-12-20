import CoreImage
import Foundation
import Testing
@testable import BOKKIBYOA

private struct Packet: Codable, Equatable, Sendable {
    let proposal: AgentProposal
    let result, ref: UUID
    let expiresAt: Int
    let type: String
    let data: Data

    var completed: AgentStatus {
        AgentStatus(proposal: proposal, phase: .completed, progress: 100, result: result)
    }
}

private func offer() -> AgentProposal {
    AgentProposal(conversation: UUID(), command: UUID(), target: UUID(),
                  options: UUID(), revision: 1, tool: "create_qr")
}

private func png(_ payload: String) throws -> Data {
    let qr = try #require(CIFilter(name: "CIQRCodeGenerator", parameters: [
        "inputMessage": Data(payload.utf8), "inputCorrectionLevel": "Q"
    ])?.outputImage)
    return try ChartDelivery.png(#require(CIContext().createCGImage(qr, from: qr.extent)))
}

private func temporaryStore() throws -> URL {
    let root = try #require(ProcessInfo.processInfo.environment["P6_DELIVERY_TMP"])
    let directory = URL(fileURLWithPath: root).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func packetURL(_ directory: URL, proposal: AgentProposal) -> URL {
    directory.appendingPathComponent(proposal.command.uuidString + ".json")
}

private func jsonResponse(_ request: URLRequest, data: Data = Data("{}".utf8), status: Int = 200) throws -> (Data, HTTPURLResponse) {
    let url = try #require(request.url)
    return (data, try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)))
}

private func mockHub(_ handler: @escaping BYOAHub.Transport) async throws -> BYOAHub {
    let connection = try #require(AgentConnection(host: "chart-delivery.invalid"))
    return try await BYOAHub.connect(to: connection, ticket: "synthetic-test") { request in
        #expect(request.url?.host == "chart-delivery.invalid")
        if request.url?.path == "/v1/app/connect" {
            #expect(request.httpMethod == "POST")
            let payload = try JSONSerialization.data(withJSONObject: [
                "token": String(repeating: "s", count: 43), "expires": 4102444800
            ])
            return try jsonResponse(request, data: payload, status: 201)
        }
        return try await handler(request)
    }
}

private actor MockDeliveryServer {
    private(set) var submissions: [Packet] = []
    private(set) var jobQueries = 0
    private(set) var packet: Packet?

    func handle(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        if request.url?.path == "/v1/app/delivery" {
            #expect(request.httpMethod == "POST")
            let received = try JSONDecoder().decode(Packet.self, from: #require(request.httpBody))
            submissions.append(received)
            if let packet {
                guard packet == received else { return try jsonResponse(request, status: 409) }
            } else {
                packet = received
                // The server saved the request but its response did not reach Chart.
                throw URLError(.networkConnectionLost)
            }
            return try jsonResponse(request, data: JSONEncoder().encode(received.completed))
        }
        let saved = try #require(packet)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/v1/app/jobs/" + saved.proposal.command.uuidString.lowercased())
        jobQueries += 1
        return try jsonResponse(request, data: JSONEncoder().encode(saved.completed))
    }
}

@Suite("P6a ChartDelivery synthetic integration")
struct P6ChartDelivery {
    @Test func restartRecoveryAndDuplicate() async throws {
        let directory = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let proposal = offer()
        let running = AgentStatus(proposal: proposal, phase: .running)
        let payload = "BOKKI:1:P3:N:8:shotguide-golden_years_film"
        let image = try png(payload)
        let detector = try #require(CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let qr = try #require(CIImage(data: image))
        let feature = try #require(detector.features(in: qr).first as? CIQRCodeFeature)
        #expect(feature.messageString == payload)
        #expect(image.count <= 524288)
        #expect(qr.extent.width <= 1280)

        let server = MockDeliveryServer()
        let client = try await mockHub { try await server.handle($0) }
        let first = try ChartDelivery(directory: directory)
        try await first.stage(running, png: image, expiresAt: Date().addingTimeInterval(600))
        let original = try Data(contentsOf: packetURL(directory, proposal: proposal))
        await #expect(throws: URLError.self) { try await first.send(proposal, via: client) }

        let restored = try ChartDelivery(directory: directory)
        // Staging the same request, even with a later expiration, must preserve the packet.
        try await restored.stage(running, png: image, expiresAt: Date().addingTimeInterval(1200))
        #expect(try Data(contentsOf: packetURL(directory, proposal: proposal)) == original)
        let recovered = try await restored.recover(proposal, via: client)
        async let duplicate1 = restored.send(proposal, via: client)
        async let duplicate2 = restored.send(proposal, via: client)
        let statuses = try await [duplicate1, duplicate2]
        #expect(statuses == [recovered, recovered])

        let packet = try JSONDecoder().decode(Packet.self, from: original)
        #expect(packet.type == "image/png")
        #expect(packet.data == image)
        #expect(recovered.result == packet.result)
        #expect(await server.submissions == [packet, packet, packet])
        #expect(await server.jobQueries == 1)
    }

    @Test func approvalAndConflictingStage() async throws {
        let directory = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let proposal = offer()
        let image = try png("BOKKI:1:P3:M:8:demo")
        let revised = AgentProposal(conversation: proposal.conversation, command: proposal.command,
                                    target: proposal.target, options: UUID(), revision: 2,
                                    tool: proposal.tool)
        let pending = AgentStatus(proposal: proposal, phase: .pending)
        let running = AgentStatus(proposal: proposal, phase: .running)
        let store = try ChartDelivery(directory: directory)
        let expiration = Date().addingTimeInterval(600)
        let path = packetURL(directory, proposal: proposal)

        await #expect(throws: BYOAHub.Failure.invalidResponse) {
            try await store.stage(pending, png: image, expiresAt: expiration)
        }
        #expect(!FileManager.default.fileExists(atPath: path.path))
        try await store.stage(running, png: image, expiresAt: expiration)
        let original = try Data(contentsOf: path)
        let changedImage = try png("BOKKI:1:P3:M:9:demo")
        await #expect(throws: AgentFailure.conflict) {
            try await store.stage(running, png: changedImage, expiresAt: expiration)
        }
        await #expect(throws: AgentFailure.conflict) {
            try await store.stage(AgentStatus(proposal: revised, phase: .running),
                                  png: image, expiresAt: expiration)
        }
        #expect(try Data(contentsOf: path) == original)
        let client = try await mockHub { _ in
            Issue.record("Conflicting proposal caused a transport request")
            throw BYOAHub.Failure.invalidResponse
        }
        await #expect(throws: AgentFailure.conflict) { try await store.send(revised, via: client) }
        await #expect(throws: AgentFailure.conflict) { try await store.recover(revised, via: client) }
    }

    @Test(arguments: ["result", "progress", "proposal"])
    func rejectInconsistentReceipt(field: String) async throws {
        let directory = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let proposal = offer()
        let store = try ChartDelivery(directory: directory)
        try await store.stage(AgentStatus(proposal: proposal, phase: .running),
                              png: png("BOKKI:1:P3:N:8:demo"),
                              expiresAt: Date().addingTimeInterval(60))
        let raw = try Data(contentsOf: packetURL(directory, proposal: proposal))
        let packet = try JSONDecoder().decode(Packet.self, from: raw)
        let incorrect = AgentStatus(
            proposal: field == "proposal" ? offer() : proposal,
            phase: .completed,
            progress: field == "progress" ? 99 : 100,
            result: field == "result" ? UUID() : packet.result)
        let client = try await mockHub { request in
            try jsonResponse(request, data: JSONEncoder().encode(incorrect))
        }
        await #expect(throws: BYOAHub.Failure.invalidResponse) { try await store.send(proposal, via: client) }
        await #expect(throws: BYOAHub.Failure.invalidResponse) { try await store.recover(proposal, via: client) }
        #expect(try Data(contentsOf: packetURL(directory, proposal: proposal)) == raw)
    }

    @Test(arguments: [true, false])
    func revokedSession(local: Bool) async throws {
        let directory = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let proposal = offer()
        let store = try ChartDelivery(directory: directory)
        try await store.stage(AgentStatus(proposal: proposal, phase: .running),
                              png: png("BOKKI:1:P3:N:8:demo"),
                              expiresAt: Date().addingTimeInterval(600))
        let client = try await mockHub { request in
            let expectedPath = local ? "/v1/app/session" : "/v1/app/delivery"
            #expect(request.url?.path == expectedPath)
            #expect(request.httpMethod == (local ? "DELETE" : "POST"))
            return try jsonResponse(request, status: local ? 200 : 401)
        }
        if local {
            try await client.revoke()
        } else {
            await #expect(throws: BYOAHub.Failure.server(401)) {
                try await store.send(proposal, via: client)
            }
        }
        // A succeeding send or recovery could leak a staged file after authorization withdrawal.
        await #expect(throws: BYOAHub.Failure.expired) { try await store.send(proposal, via: client) }
        await #expect(throws: BYOAHub.Failure.expired) { try await store.recover(proposal, via: client) }
        try await store.discard(proposal.command)
        #expect(!FileManager.default.fileExists(atPath: packetURL(directory, proposal: proposal).path))
    }

    @Test func expiredDeliveryAndPurge() async throws {
        let directory = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let proposal = offer()
        let store = try ChartDelivery(directory: directory)
        let running = AgentStatus(proposal: proposal, phase: .running)
        let image = try png("BOKKI:1:P3:N:8:demo")
        await #expect(throws: BYOAHub.Failure.invalidResponse) {
            try await store.stage(running, png: image, expiresAt: Date().addingTimeInterval(-10))
        }
        try await store.stage(running, png: image, expiresAt: Date().addingTimeInterval(3))
        let fresh = offer()
        try await store.stage(AgentStatus(proposal: fresh, phase: .running), png: image,
                              expiresAt: Date().addingTimeInterval(300))
        try await Task.sleep(for: .seconds(4))
        let client = try await mockHub { _ in
            Issue.record("Expired or purged PNG reached transport")
            throw BYOAHub.Failure.invalidResponse
        }
        await #expect(throws: BYOAHub.Failure.expired) { try await store.send(proposal, via: client) }
        try await store.purgeExpired()
        #expect(!FileManager.default.fileExists(atPath: packetURL(directory, proposal: proposal).path))
        #expect(FileManager.default.fileExists(atPath: packetURL(directory, proposal: fresh).path))
        await #expect(throws: CocoaError.self) { try await store.send(proposal, via: client) }
    }
}
