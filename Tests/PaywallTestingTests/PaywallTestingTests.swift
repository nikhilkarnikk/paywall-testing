@testable import PaywallTesting
import SwiftUI
import XCTest

final class PaywallTests: XCTestCase {
    private var own: Paywall {
        var p = Paywall(title: "Go Pro", products: ["year", "month"])
        p.subtitle = "Everything"
        p.features = ["a"]
        return p
    }

    func testOnlyThePayloadsKeysChange() {
        let p = own.applying(["title": "Pay once", "layout": "single", "products": ["life"], "closeAfter": 2])
        XCTAssertEqual(p.title, "Pay once")
        XCTAssertEqual(p.layout, .single)
        XCTAssertEqual(p.products, ["life"])
        XCTAssertEqual(p.closeAfter, 2)
        XCTAssertEqual(p.features, ["a"])
        XCTAssertEqual(p.subtitle, "Everything")
    }

    func testNonsenseChangesNothing() {
        XCTAssertEqual(own.applying(["title": 3, "layout": "cube", "products": [], "button": " ", "terms": "http://x.y", "later": true]), own)
    }

    func testThereIsAlwaysAWayOut() {
        XCTAssertEqual(own.applying(["closeAfter": 9999]).closeAfter, 10)
        XCTAssertEqual(own.applying(["closeAfter": -1, "close": ""]).close, "Not now")
    }

    func testEmptyTakesAwayWhatIsOptional() {
        XCTAssertNil(own.applying(["subtitle": ""]).subtitle)
    }

    func testColours() {
        XCTAssertEqual(Color.parts("#FF0080")?.0, 1)
        XCTAssertNil(Color.parts("red"))
        XCTAssertNil(Color.parts("#12345"))
    }
}

final class PlanTests: XCTestCase {
    func testTermsSayWhatIsCharged() {
        var p = Plan(id: "y", name: "Yearly", price: "$39.99", period: .init(1, .year))
        XCTAssertEqual(p.terms, "$39.99 a year. Renews by itself until you cancel.")
        p.intro = .free(.init(7, .day))
        XCTAssertEqual(p.terms, "7 days free, then $39.99 a year. Renews by itself until you cancel.")
        p.intro = .paid("$1.99 a month", .init(3, .month))
        XCTAssertEqual(p.terms, "$1.99 a month for 3 months, then $39.99 a year. Renews by itself until you cancel.")
        XCTAssertEqual(Plan(id: "q", name: "", price: "$9", period: .init(3, .month)).cost, "$9 every 3 months")
        XCTAssertEqual(Plan(id: "l", name: "", price: "$59.99").terms, "One payment of $59.99. Yours to keep.")
    }
}

final class FlagsTests: XCTestCase {
    func testBothFormsOfTheAnswer() {
        let new = #"{"flags":{"upgrade-one":{"key":"upgrade-one","enabled":true,"variant":"b","metadata":{"payload":"{\"title\":\"T\"}"}},"off":{"enabled":false}}}"#
        let old = #"{"featureFlags":{"upgrade-one":"b","off":false},"featureFlagPayloads":{"upgrade-one":"{\"title\":\"T\"}"}}"#
        for answer in [new, old] {
            let f = Flags(Data(answer.utf8))
            XCTAssertEqual(f?.all.count, 1)
            XCTAssertEqual(f?.test(on: "upgrade")?.variant, "b")
            XCTAssertEqual(f?.test(on: "upgrade")?.payload["title"] as? String, "T")
        }
        XCTAssertNil(Flags(Data("<html>".utf8)))
        XCTAssertNil(Flags(Data("{}".utf8)))
    }

    func testAKeyBelongsToOnePaywall() {
        let f = Flags(Data(#"{"featureFlags":{"upgrade-b":"x","upgrade-a":"y","upgraded":"z"}}"#.utf8))
        XCTAssertEqual(f?.test(on: "upgrade")?.key, "upgrade-a")
        XCTAssertNil(f?.test(on: "up"))
        XCTAssertNil(f?.test(on: "settings"))
    }
}

/// A server that answers from memory.
final class FakeServer: @unchecked Sendable {
    private let lock = NSLock()
    private var _events: [[String: Any]] = []
    private var _asked: [[String: Any]] = []
    var flags = "{}"
    var status = 200
    var events: [[String: Any]] { lock.withLock { _events } }
    var asked: [[String: Any]] { lock.withLock { _asked } }

    func answer(_ r: URLRequest) throws -> (Data, URLResponse) {
        let o = try JSONSerialization.jsonObject(with: r.httpBody ?? Data()) as? [String: Any] ?? [:]
        let isFlags = r.url?.path.contains("flags") == true
        lock.withLock {
            if isFlags { _asked.append(o) } else if status == 200 { _events += o["batch"] as? [[String: Any]] ?? [] }
        }
        return (Data((isFlags ? flags : "{}").utf8), HTTPURLResponse(url: r.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
final class PaywallsTests: XCTestCase {
    private let host = URL(string: "https://stats.example")!
    private let own = Paywall(title: "Go Pro", products: ["year"])
    private var folder: URL!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defaults = UserDefaults(suiteName: folder.lastPathComponent)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        defaults.removePersistentDomain(forName: folder.lastPathComponent)
    }

    private func launch(_ s: FakeServer) -> Paywalls { Paywalls(defaults: defaults, folder: folder, send: { try s.answer($0) }) }
    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(done())
    }

    func testTheAppsOwnPaywallUntilThereIsAnAnswerAndTheAnswerIsKept() async throws {
        let s = FakeServer()
        s.flags = #"{"featureFlags":{"upgrade-x":"b"},"featureFlagPayloads":{"upgrade-x":"{\"title\":\"New\"}"}}"#
        let a = launch(s)
        XCTAssertEqual(a.offer("upgrade", default: own).paywall, own)
        a.start(key: "k", host: host, properties: ["environment": "production"])
        try await until { a.offer("upgrade", default: own).paywall.title == "New" }
        XCTAssertEqual((s.asked.first?["person_properties"] as? [String: Any])?["environment"] as? String, "production")
        // the next launch has it at once, also offline, and is the same person
        s.status = 500
        let b = launch(s)
        XCTAssertEqual(b.offer("upgrade", default: own).variant, "b")
        b.start(key: "k", host: host)
        try await until { s.asked.count > 1 }
        XCTAssertEqual(s.asked[0]["distinct_id"] as? String, s.asked.last?["distinct_id"] as? String)
    }

    func testSeenIsReportedAndDoesNotChangeInOneSitting() async throws {
        let s = FakeServer()
        s.flags = #"{"featureFlags":{"upgrade-x":"b"}}"#
        let a = launch(s)
        a.start(key: "k", host: host)
        try await until { a.offer("upgrade", default: own).variant == "b" }
        XCTAssertTrue(s.events.isEmpty, "asking must not count as seeing")
        a.seen(a.offer("upgrade", default: own))
        try await until { s.events.count == 2 }
        let called = s.events.first { $0["event"] as? String == "$feature_flag_called" }?["properties"] as? [String: Any]
        XCTAssertEqual(called?["$feature_flag"] as? String, "upgrade-x")
        XCTAssertEqual(called?["$feature_flag_response"] as? String, "b")
        s.flags = #"{"featureFlags":{"upgrade-x":"c"}}"#
        await a.refresh()
        XCTAssertEqual(a.offer("upgrade", default: own).variant, "b")
    }

    func testEventsWaitForTheServerAndSurviveAClosedApp() async throws {
        let s = FakeServer()
        s.status = 503
        launch(s).then { $0.start(key: "k", host: host); $0.track("one"); $0.track("two") }
        let file = folder.appendingPathComponent("paywall-testing-events.json")
        try await until { ((try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [Any])?.count == 2 }
        XCTAssertTrue(s.events.isEmpty)
        s.status = 200
        launch(s).start(key: "k", host: host)
        try await until { s.events.count == 2 }
        XCTAssertEqual(Set(s.events.compactMap { $0["uuid"] as? String }).count, 2)
    }

    func testNoTestIsNotReportedAsOne() async throws {
        let s = FakeServer()
        let a = launch(s)
        a.start(key: "k", host: host)
        a.seen(a.offer("upgrade", default: own))
        try await until { s.events.count == 1 }
        XCTAssertEqual(s.events.first?["event"] as? String, "paywall_shown")
    }
}

private extension Paywalls {
    func then(_ body: (Paywalls) -> Void) { body(self) }
}
