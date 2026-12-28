import Foundation

/// Paywalls whose words, plans and layout are set by an A/B test on your own server.
///
///     Paywalls.shared.start(key: "stm_...", host: URL(string: "https://app-analytics.you.workers.dev")!)
@MainActor
public final class Paywalls {
    public static let shared = Paywalls()

    /// Sells the plans. Set your own when another library handles purchases.
    public var store: any PlanStore = AppStorePlans()

    private var events: Events?
    private var flags: Flags?
    private var ask: (() async -> Void)?
    /// What has been on screen since launch, so nobody sees two versions in one sitting.
    private var shown: [String: Offer] = [:]
    private var id = ""
    private let defaults: UserDefaults
    private let folder: URL
    private let send: Events.Send

    private static let idKey = "paywall-testing.id", flagsKey = "paywall-testing.flags"

    init(
        defaults: UserDefaults = .standard,
        folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
        send: @escaping Events.Send = { try await URLSession.shared.data(for: $0) }
    ) {
        self.defaults = defaults
        self.folder = folder
        self.send = send
        flags = defaults.data(forKey: Self.flagsKey).flatMap(Flags.init)
    }

    /// Call once at launch. It never makes the app wait: until the first answer, paywalls are the app's own.
    /// - Parameters:
    ///   - key: The app's token. It can only send events and ask for its flags.
    ///   - host: Your server's address (github.com/nikhilkarnikk/app-analytics).
    ///   - distinctID: The id your analytics SDK uses, so both count one person. Made and kept here when nil. It should be
    ///     the install's anonymous id: a version is worked out from it, so it must not change when someone signs in.
    ///   - properties: What a test's rules can ask about, such as `["environment": "production"]`.
    public func start(key: String, host: URL, distinctID: String? = nil, properties: [String: String] = [:]) {
        if let distinctID {
            id = distinctID
        } else if let kept = defaults.string(forKey: Self.idKey) {
            id = kept
        } else {
            id = UUID().uuidString.lowercased()
            defaults.set(id, forKey: Self.idKey)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let events = Events(host: host, key: key, file: folder.appendingPathComponent("paywall-testing-events.json"), send: send)
        self.events = events

        var person = Self.about
        person.merge(properties) { $1 }
        let body = try? JSONSerialization.data(withJSONObject: [
            "api_key": key, "distinct_id": id, "$anon_distinct_id": id, "person_properties": person,
        ])
        var c = URLComponents(url: host.appendingPathComponent("flags/"), resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "v", value: "2")]
        guard let url = c?.url else { return }
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = body
        ask = { [weak self, send, r] in
            guard let (data, response) = try? await send(r), (response as? HTTPURLResponse)?.statusCode == 200,
                  let flags = Flags(data) else { return }
            self?.flags = flags
            self?.defaults.set(data, forKey: Self.flagsKey)
        }
        Task {
            await refresh()
            await events.flush()
        }
    }

    /// Asks the server again. `start` does it once; call it on coming to the foreground if the app stays open for days.
    public func refresh() async { await ask?() }

    /// The paywall for one place in the app, this install's version of it. Asking counts nothing: `seen` does.
    public func offer(_ placement: String, default own: Paywall) -> Offer {
        if let offer = shown[placement] { return offer }
        let test = flags?.test(on: placement)
        return Offer(placement: placement, test: test?.key, variant: test?.variant, paywall: test.map { own.applying($0.payload) } ?? own)
    }

    /// Say it is on screen. `PaywallView` does; call it yourself only from your own screen.
    public func seen(_ offer: Offer) {
        if shown[offer.placement] == nil { shown[offer.placement] = offer }
        if let test = offer.test, let variant = offer.variant {
            // what the results count people by
            track("$feature_flag_called", ["$feature_flag": test, "$feature_flag_response": variant])
        }
        if offer.paywall.show { track("paywall_shown", offer.labels) }
    }

    /// Sends an event of your own, for a test whose goal isn't a purchase.
    public func track(_ event: String, _ properties: [String: Any] = [:]) {
        guard let events else { return }
        var p: [String: Any] = Self.about
        p.merge(properties) { $1 }
        let e: [String: Any] = [
            "event": event, "distinct_id": id, "uuid": UUID().uuidString.lowercased(),
            "timestamp": ISO8601DateFormatter.precise.string(from: Date()), "properties": p,
        ]
        guard JSONSerialization.isValidJSONObject(e), let data = try? JSONSerialization.data(withJSONObject: e) else { return }
        Task { await events.add(data) }
    }

    private static let about: [String: String] = {
        let info = Bundle.main.infoDictionary ?? [:]
        let v = ProcessInfo.processInfo.operatingSystemVersion
        #if os(iOS)
        let os = "iOS"
        #else
        let os = "macOS"
        #endif
        return [
            "$lib": "paywall-testing", "$os": os, "$os_version": "\(v.majorVersion).\(v.minorVersion)",
            "$app_version": info["CFBundleShortVersionString"] as? String ?? "0",
            "$app_build": info["CFBundleVersion"] as? String ?? "0",
        ]
    }()
}

/// One install's version of one paywall.
public struct Offer: Equatable, Sendable {
    public let placement: String
    /// The test it is in, nil when there is none.
    public let test: String?
    public let variant: String?
    public let paywall: Paywall

    /// `Paywalls.offer` makes these. Make one yourself to look at a paywall outside any test.
    public init(placement: String, test: String? = nil, variant: String? = nil, paywall: Paywall) {
        self.placement = placement
        self.test = test
        self.variant = variant
        self.paywall = paywall
    }

    var labels: [String: Any] {
        var p: [String: Any] = ["paywall": placement]
        p["variant"] = variant
        return p
    }
}
