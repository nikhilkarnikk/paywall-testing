import Foundation

/// A product as the paywall shows it. Every amount is the App Store's own text, in the buyer's currency.
public struct Plan: Identifiable, Equatable, Sendable {
    public enum Unit: String, Sendable { case day, week, month, year }
    public struct Period: Equatable, Sendable {
        public var count: Int
        public var unit: Unit
        public init(_ count: Int, _ unit: Unit) { self.count = count; self.unit = unit }

        /// "7 days", "1 month"
        var long: String { "\(count) \(unit.rawValue)\(count == 1 ? "" : "s")" }
        /// "year", "3 months"
        var each: String { count == 1 ? unit.rawValue : long }
    }
    /// What the first period costs a new subscriber. Only when this person can still get it.
    public enum Intro: Equatable, Sendable {
        case free(Period)
        /// The price once, for the whole time.
        case paid(String, Period)
    }

    public var id: String
    public var name: String
    public var price: String
    /// Nil for something bought once.
    public var period: Period?
    public var intro: Intro?
    /// "$3.33", for a plan longer than a month.
    public var perMonth: String?

    public init(id: String, name: String, price: String, period: Period? = nil, intro: Intro? = nil, perMonth: String? = nil) {
        self.id = id
        self.name = name
        self.price = price
        self.period = period
        self.intro = intro
        self.perMonth = perMonth
    }

    /// "$39.99 a year"
    public var cost: String { period.map { $0.count == 1 ? "\(price) a \($0.each)" : "\(price) every \($0.each)" } ?? price }

    /// Under the button, always: what will be charged and when. App Review looks for it, and no payload can take it away.
    public var terms: String {
        guard period != nil else { return "One payment of \(price). Yours to keep." }
        let end = "Renews by itself until you cancel."
        switch intro {
        case .free(let time): return "\(time.long) free, then \(cost). \(end)"
        case .paid(let first, let time): return "\(first) for \(time.long), then \(cost). \(end)"
        case nil: return "\(cost). \(end)"
        }
    }
}

public struct Sale: Equatable, Sendable {
    public var productID: String
    /// What was paid now: 0 for a free trial.
    public var price: Double
    public var currency: String
    public var trial: Bool
    public init(productID: String, price: Double, currency: String, trial: Bool = false) {
        self.productID = productID
        self.price = price
        self.currency = currency
        self.trial = trial
    }
}

public enum PurchaseResult: Equatable, Sendable {
    case bought(Sale)
    case cancelled
    /// Waiting for a parent or the bank. It can still arrive later.
    case pending
}

/// Where plans come from and how they are bought. `AppStorePlans` uses StoreKit; write one for RevenueCat or your own code.
public protocol PlanStore: Sendable {
    /// In the order asked for, without those the store doesn't know.
    func plans(_ ids: [String]) async throws -> [Plan]
    func buy(_ id: String) async throws -> PurchaseResult
    /// The product ids this person already owns.
    func restore() async throws -> Set<String>
}
