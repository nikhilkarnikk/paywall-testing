import Foundation
import StoreKit

/// Plans from the App Store through StoreKit 2. For subscriptions and things bought once, not for consumables.
public struct AppStorePlans: PlanStore {
    public enum Failure: LocalizedError {
        case notFound, notVerified
        public var errorDescription: String? {
            switch self {
            case .notFound: return "This plan isn't available right now."
            case .notVerified: return "The App Store couldn't confirm this purchase."
            }
        }
    }

    public init() {}

    public func plans(_ ids: [String]) async throws -> [Plan] {
        let found = try await Product.products(for: ids)
        var plans: [Plan] = []
        for id in ids {
            guard let p = found.first(where: { $0.id == id }) else { continue }
            plans.append(await plan(p))
        }
        return plans
    }

    private func plan(_ p: Product) async -> Plan {
        var plan = Plan(id: p.id, name: p.displayName, price: p.displayPrice)
        guard let s = p.subscription else { return plan }
        plan.period = Plan.Period(s.subscriptionPeriod)
        let months = Decimal(s.subscriptionPeriod.value) * (s.subscriptionPeriod.unit == .year ? 12 : s.subscriptionPeriod.unit == .month ? 1 : 0)
        if months > 1 {
            // down, never up: a rounded-up yearly total would be more than is charged
            var each = p.price / months, down = Decimal()
            NSDecimalRound(&down, &each, 2, .down)
            plan.perMonth = down.formatted(p.priceFormatStyle)
        }
        if let intro = s.introductoryOffer, await s.isEligibleForIntroOffer {
            var time = Plan.Period(intro.period)
            time.count *= intro.periodCount
            switch intro.paymentMode {
            case .freeTrial: plan.intro = .free(time)
            case .payUpFront: plan.intro = .paid(intro.displayPrice, time)
            // charged every period: "$1.99 a month for 3 months"
            case .payAsYouGo: plan.intro = .paid("\(intro.displayPrice) a \(Plan.Period(intro.period).each)", time)
            default: break
            }
        }
        return plan
    }

    public func buy(_ id: String) async throws -> PurchaseResult {
        guard let p = try await Product.products(for: [id]).first else { throw Failure.notFound }
        switch try await p.purchase() {
        case .success(.verified(let t)):
            let paid = t.price ?? p.price
            await t.finish()
            let sale = Sale(
                productID: t.productID, price: paid.amount, currency: p.priceFormatStyle.currencyCode,
                trial: p.subscription != nil && paid == 0
            )
            return .bought(sale)
        case .success(.unverified): throw Failure.notVerified
        case .userCancelled: return .cancelled
        case .pending: return .pending
        @unknown default: return .cancelled
        }
    }

    public func restore() async throws -> Set<String> {
        try await AppStore.sync()
        return await owned()
    }

    /// What this person owns now, with no sign-in prompt.
    public func owned() async -> Set<String> {
        var ids: Set<String> = []
        for await case .verified(let t) in Transaction.currentEntitlements { ids.insert(t.productID) }
        return ids
    }
}

private extension Decimal {
    /// As a number for the results: 59.99, where the plain conversion can give 59.989999999999995.
    var amount: Double {
        var from = self, to = Decimal()
        NSDecimalRound(&to, &from, 4, .plain)
        return Double("\(to)") ?? NSDecimalNumber(decimal: to).doubleValue
    }
}

private extension Plan.Period {
    init(_ p: Product.SubscriptionPeriod) {
        switch p.unit {
        // the App Store gives a week as 7 days in places
        case .day where p.value % 7 == 0 && p.value > 7: self.init(p.value / 7, .week)
        case .day: self.init(p.value, .day)
        case .week: self.init(p.value, .week)
        case .month: self.init(p.value, .month)
        case .year: self.init(p.value, .year)
        @unknown default: self.init(p.value, .month)
        }
    }
}
