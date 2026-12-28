import Foundation

/// What a paywall says and sells. The app passes its own; a test's payload is the same thing as JSON, and only the keys it
/// has replace the app's. Unknown keys and values of the wrong kind are ignored, so an old app version never breaks.
public struct Paywall: Equatable, Sendable {
    public enum Layout: String, Sendable, CaseIterable {
        /// Plans under each other.
        case list
        /// Plans side by side.
        case compare
        /// The selected plan alone, the others behind "See all plans".
        case single
    }

    /// False shows no paywall at all, to test whether one belongs here. It counts as seen.
    public var show = true
    public var layout = Layout.list
    public var title: String
    public var subtitle: String?
    /// An image in the app's asset catalog, or an https address.
    public var image: String?
    public var features: [String] = []
    /// App Store product ids, in order.
    public var products: [String]
    /// The one picked first. The first product when nil.
    public var selected: String?
    /// Product id to a short label, such as "Best value".
    public var badges: [String: String] = [:]
    public var button = "Continue"
    public var close = "Not now"
    /// Seconds before the way out can be used.
    public var closeAfter: Double = 0
    /// "#RRGGBB". The app's tint when nil.
    public var accent: String?
    /// The App Store wants both on a subscription's paywall.
    public var terms: URL?
    public var privacy: URL?

    public init(title: String, products: [String]) {
        self.title = title
        self.products = products
    }

    /// This paywall with a payload's keys on top.
    public func applying(_ json: [String: Any]) -> Paywall {
        func text(_ key: String) -> String? {
            guard let s = (json[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
            return s
        }
        func texts(_ key: String) -> [String]? { (json[key] as? [Any])?.compactMap { $0 as? String } }
        func link(_ key: String) -> URL? { text(key).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil } }

        var p = self
        p.show = json["show"] as? Bool ?? show
        p.layout = text("layout").flatMap(Layout.init(rawValue:)) ?? layout
        p.title = text("title") ?? title
        // "" takes these away
        if let s = json["subtitle"] as? String { p.subtitle = s.isEmpty ? nil : s }
        if let s = json["image"] as? String { p.image = s.isEmpty ? nil : s }
        p.features = texts("features") ?? features
        if let ids = texts("products"), !ids.isEmpty { p.products = ids }
        p.selected = text("selected") ?? selected
        p.badges = (json["badges"] as? [String: Any])?.compactMapValues { $0 as? String } ?? badges
        p.button = text("button") ?? button
        p.close = text("close") ?? close
        // a paywall nobody can leave is refused by App Review
        if let n = (json["closeAfter"] as? NSNumber)?.doubleValue { p.closeAfter = min(max(n, 0), 10) }
        p.accent = text("accent") ?? accent
        p.terms = link("terms") ?? terms
        p.privacy = link("privacy") ?? privacy
        return p
    }
}
