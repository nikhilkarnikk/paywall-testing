import Foundation

/// The server's last answer: which version of each test this install is in, and what that version changes.
struct Flags {
    struct Flag {
        var key: String
        var variant: String
        var payload: [String: Any]
    }

    private(set) var all: [Flag] = []

    /// The answer in its full form (`flags`) or its short one (`featureFlags`, `featureFlagPayloads`). Nil when it is neither.
    init?(_ data: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func object(_ any: Any?) -> [String: Any] {
            if let o = any as? [String: Any] { return o }
            guard let s = any as? String else { return [:] }
            return (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
        }
        if let flags = o["flags"] as? [String: Any], !flags.isEmpty || o["featureFlags"] == nil {
            for case let (key, f as [String: Any]) in flags where f["enabled"] as? Bool == true {
                let meta = f["metadata"] as? [String: Any]
                all.append(Flag(key: key, variant: f["variant"] as? String ?? "true", payload: object(meta?["payload"])))
            }
        } else if let values = o["featureFlags"] as? [String: Any] {
            let payloads = o["featureFlagPayloads"] as? [String: Any] ?? [:]
            for (key, value) in values {
                guard let variant = value as? String ?? (value as? Bool == true ? "true" : nil) else { continue }
                all.append(Flag(key: key, variant: variant, payload: object(payloads[key])))
            }
        } else {
            return nil
        }
        all.sort { $0.key < $1.key }
    }

    /// The test on one paywall: its key is the paywall's name, or starts with it and a dash. One at a time, the first by name.
    func test(on placement: String) -> Flag? {
        all.first { $0.key == placement || $0.key.hasPrefix(placement + "-") }
    }
}
