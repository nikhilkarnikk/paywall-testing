import PaywallTesting
import SwiftUI

@main
struct ExampleApp: App {
    init() {
        // set both in the scheme (Product > Scheme > Edit Scheme > Run > Arguments); without them it is the app's own paywall
        let env = ProcessInfo.processInfo.environment
        if let key = env["PAYWALL_KEY"], !key.isEmpty, let host = env["PAYWALL_HOST"].flatMap(URL.init(string:)) {
            Paywalls.shared.start(key: key, host: host, properties: ["environment": "development"])
        }
        // plans without the App Store, for a simulator started from the command line
        if env["PAYWALL_SAMPLE_PLANS"] != nil { Paywalls.shared.store = SamplePlans() }
    }

    var body: some Scene { WindowGroup { Home() } }
}

/// What the app shows when no test says otherwise.
let upgrade: Paywall = {
    var p = Paywall(title: "Read without limits", products: ["pro_year", "pro_month", "pro_life"])
    p.subtitle = "Every book, on every device."
    p.features = ["The whole library", "Offline reading", "Notes that follow you"]
    p.badges = ["pro_year": "Best value"]
    p.terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
    p.privacy = URL(string: "https://www.apple.com/legal/privacy/")
    return p
}()

struct Home: View {
    @State private var showing = ProcessInfo.processInfo.environment["PAYWALL_OPEN"] != nil
    @State private var last = "Nothing yet"

    var body: some View {
        NavigationStack {
            List {
                Section { Button("Show the paywall") { showing = true } }
                Section("What happened") { Text(last) }
                Section("Try each layout") {
                    ForEach(Paywall.Layout.allCases, id: \.self) { layout in
                        NavigationLink(layout.rawValue.capitalized) {
                            var p = upgrade
                            let _ = p.layout = layout
                            PaywallView(Offer(placement: "example", paywall: p)) { last = "\($0)" }
                        }
                    }
                }
            }
            .navigationTitle("Paywalls")
        }
        .paywall("upgrade", isPresented: $showing, default: upgrade) { last = "\($0)" }
    }
}

struct SamplePlans: PlanStore {
    static let all = [
        Plan(id: "pro_year", name: "Yearly", price: "$39.99", period: .init(1, .year), intro: .free(.init(7, .day)), perMonth: "$3.33"),
        Plan(id: "pro_month", name: "Monthly", price: "$5.99", period: .init(1, .month)),
        Plan(id: "pro_life", name: "Lifetime", price: "$59.99"),
    ]
    func plans(_ ids: [String]) async throws -> [Plan] { ids.compactMap { id in Self.all.first { $0.id == id } } }
    func buy(_ id: String) async throws -> PurchaseResult {
        let prices: [String: Double] = ["pro_month": 5.99, "pro_life": 59.99]
        return .bought(Sale(productID: id, price: prices[id] ?? 0, currency: "USD", trial: id == "pro_year"))
    }
    func restore() async throws -> Set<String> { [] }
}
