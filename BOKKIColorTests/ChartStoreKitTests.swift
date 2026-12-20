#if targetEnvironment(simulator)
import StoreKit
import StoreKitTest
import XCTest
@testable import BOKKIColor

@MainActor
final class ChartStoreKitTests: XCTestCase {
    func testPurchaseRestoreAndRefund() async throws {
        let config = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/StoreKit/Chart.storekit")
        let session = try SKTestSession(contentsOf: config)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        defer { session.clearTransactions(); session.resetToDefaultState() }

        let buyer = ChartPurchase()
        await buyer.start()
        XCTAssertFalse(buyer.unlocked)
        let product = try XCTUnwrap(buyer.product)
        XCTAssertEqual(product.type, .nonConsumable)
        await buyer.buy()
        XCTAssertTrue(buyer.unlocked, buyer.notice ?? "Purchase failed")
        let transaction = try XCTUnwrap(session.allTransactions().first)
        await buyer.buy()
        XCTAssertEqual(session.allTransactions().count, 1)

        let relaunched = ChartPurchase()
        await relaunched.refresh()
        XCTAssertTrue(relaunched.unlocked)
        let restored = ChartPurchase()
        await restored.restore()
        XCTAssertNil(restored.notice)
        XCTAssertTrue(restored.unlocked)
        try session.refundTransaction(identifier: UInt(transaction.identifier))
        for _ in 0..<50 {
            if !buyer.unlocked { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertFalse(buyer.unlocked, "Transaction.updates must revoke PRO")
        await restored.refresh()
        XCTAssertFalse(restored.unlocked)
    }
}
#endif
