import PaywallTesting
import StoreKitTest
import XCTest

/// Real StoreKit against Plans.storekit: what the paywall says about a plan, and what a purchase reports.
final class AppStoreTests: XCTestCase {
    /// One for all the tests: a second session in the same process leaves purchases asking for a real Apple Account.
    private static let session = Result {
        try SKTestSession(contentsOf: XCTUnwrap(Bundle(for: AppStoreTests.self).url(forResource: "Plans", withExtension: "storekit")))
    }

    override func setUp() async throws {
        let session = try Self.session.get()
        session.disableDialogs = true
        session.clearTransactions()
    }

    func testPlansAsTheAppStoreHasThem() async throws {
        let plans = try await AppStorePlans().plans(["pro_life", "nothing", "pro_year", "pro_month"])
        XCTAssertEqual(plans.map(\.id), ["pro_life", "pro_year", "pro_month"])
        XCTAssertEqual(plans[0].terms, "One payment of $59.99. Yours to keep.")
        XCTAssertEqual(plans[1].cost, "$39.99 a year")
        XCTAssertEqual(plans[1].perMonth, "$3.33")
        XCTAssertNil(plans[2].perMonth)
    }

    func testATrialIsNotASaleAndIsOfferedOnce() async throws {
        let store = AppStorePlans()
        let before = try await store.plans(["pro_year"])
        XCTAssertNotNil(before.first?.intro)
        let result = try await store.buy("pro_year")
        XCTAssertEqual(result, .bought(Sale(productID: "pro_year", price: 0, currency: "USD", trial: true)))
        let owned = await store.owned()
        XCTAssertEqual(owned, ["pro_year"])
        let again = try await store.plans(["pro_year"])
        XCTAssertNil(again.first?.intro)
    }

    func testBoughtOnce() async throws {
        let result = try await AppStorePlans().buy("pro_life")
        XCTAssertEqual(result, .bought(Sale(productID: "pro_life", price: 59.99, currency: "USD", trial: false)))
    }
}
