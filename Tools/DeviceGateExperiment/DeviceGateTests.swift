import XCTest
@testable import BOKKIColor
#if canImport(BOKKIBYOA)
extension LookWorkflowTests {
    func testDeviceGateValidationAndRetry() throws {
        let value = String(Int.random(in: 100000...899999))
        let other = String(Int.random(in: 900000...999999))
        XCTAssertFalse(ChartCredential.valid(String(value.dropLast())))
        XCTAssertFalse(ChartCredential.valid("abcdef"))
        XCTAssertThrowsError(try ChartCredential(value, repeatValue: other))
        var stored = try ChartCredential(value, repeatValue: value)
        let now = Date()
        for _ in 0..<5 { XCTAssertFalse(try stored.verify(other, now: now)) }
        var restored = try JSONDecoder().decode(ChartCredential.self, from: JSONEncoder().encode(stored))
        XCTAssertFalse(try restored.verify(value, now: now))
        XCTAssertTrue(try restored.verify(value, now: now.addingTimeInterval(31)))
        XCTAssertEqual(restored.failures, 0)
    }
}
#endif
