import Foundation

/// Events on their way to the server. Kept in a file until it has them, so nothing is lost offline or when the app is closed.
actor Events {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let url: URL
    private let key: String
    private let file: URL
    private let send: Send
    private var waiting: [[String: Any]]
    private var sending = false

    static let most = 1000, atOnce = 100

    init(host: URL, key: String, file: URL, send: @escaping Send) {
        url = host.appendingPathComponent("batch/")
        self.key = key
        self.file = file
        self.send = send
        let kept = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        waiting = kept as? [[String: Any]] ?? []
    }

    var count: Int { waiting.count }

    /// `event` is a JSON object.
    func add(_ event: Data) async {
        guard let e = try? JSONSerialization.jsonObject(with: event) as? [String: Any] else { return }
        waiting.append(e)
        waiting.removeFirst(max(0, waiting.count - Self.most))
        save()
        await flush()
    }

    func flush() async {
        guard !sending else { return }
        sending = true
        defer { sending = false }
        while !waiting.isEmpty {
            let batch = Array(waiting.prefix(Self.atOnce))
            let body: [String: Any] = ["api_key": key, "sent_at": ISO8601DateFormatter.precise.string(from: Date()), "batch": batch]
            var r = URLRequest(url: url, timeoutInterval: 20)
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let status = (try? await send(r))?.1 as? HTTPURLResponse else { return }
            switch status.statusCode {
            // 400 and 413: it will never be taken, and would hold up the rest
            case 200..<300, 400, 413: break
            default: return
            }
            let done = Set(batch.compactMap { $0["uuid"] as? String })
            waiting.removeAll { done.contains($0["uuid"] as? String ?? "") }
            save()
        }
    }

    private func save() {
        try? JSONSerialization.data(withJSONObject: waiting).write(to: file, options: .atomic)
    }
}

extension ISO8601DateFormatter {
    static var precise: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }
}
