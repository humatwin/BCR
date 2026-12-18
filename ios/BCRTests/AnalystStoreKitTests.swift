import XCTest
import StoreKit
import StoreKitTest
@testable import BCR

/// Catalogue canadien isolé dans la cible de tests. Aucun appel au serveur BCR.
final class AnalystStoreKitTests: XCTestCase {
    @MainActor
    func testCanadianStoreAndPurchases() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Analyste", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        session.storefront = "CAN"
        session.disableDialogs = true
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }

        let products = try await Product.products(for: AnalystWallet.offers)
        XCTAssertEqual(Set(products.filter(AnalystWallet.matchesCatalog).map(\.id)), Set(AnalystWallet.offers))
        let unit = try XCTUnwrap(products.first { $0.id == AnalystWallet.single })
        let monthly = try XCTUnwrap(products.first { $0.id == AnalystWallet.monthly })
        let coach = try XCTUnwrap(products.first { $0.id == AnalystWallet.coach })
        XCTAssertEqual(unit.price, Decimal(999) / 100)
        XCTAssertEqual(monthly.price, Decimal(1099) / 100)
        XCTAssertEqual(coach.price, Decimal(2999) / 100)
        XCTAssertEqual(monthly.subscription?.subscriptionGroupID, coach.subscription?.subscriptionGroupID)
        XCTAssertEqual(monthly.subscription?.groupLevel, 2)
        XCTAssertEqual(coach.subscription?.groupLevel, 1)

        let token = UUID()
        for product in [unit, monthly, coach] {
            let transaction = try await session.buyProduct(identifier: product.id, options: [.appAccountToken(token)])
            XCTAssertEqual(transaction.environment, .xcode)
            XCTAssertEqual(transaction.productID, product.id)
            XCTAssertEqual(transaction.appAccountToken, token)
            XCTAssertEqual(transaction.expirationDate != nil, product.type == .autoRenewable)
            await transaction.finish()
            if product.id == monthly.id {
                try session.forceRenewalOfSubscription(productIdentifier: monthly.id)
                let periods = session.allTransactions().filter { $0.productIdentifier == monthly.id }
                XCTAssertEqual(Set(periods.map(\.identifier)).count, 2)
            }
        }
        try session.expireSubscription(productIdentifier: coach.id)
        let last = try XCTUnwrap(session.allTransactions().last { $0.productIdentifier == coach.id })
        XCTAssertLessThanOrEqual(try XCTUnwrap(last.expirationDate), Date())
    }
}
