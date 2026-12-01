import XCTest
import StoreKitTest
@testable import WReader

final class LifetimeTests: XCTestCase {
    @MainActor
    func testPurchaseAndRelaunchWithoutReaderAccount() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource:"WReader",withExtension:"storekit"))
        let session = try SKTestSession(contentsOf:url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let store = LifetimeStore()
        await store.start()
        XCTAssertEqual(store.product?.price, Decimal(string:"2.99"))
        XCTAssertFalse(store.active)
        await store.buy()
        XCTAssertTrue(store.active)
        let relaunched = LifetimeStore()
        await relaunched.start()
        XCTAssertTrue(relaunched.active)
    }
}
