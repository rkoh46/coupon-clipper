import Foundation

/// The files in ~/.kroger-aio that the CLI also reads and writes, so the app and `kroger-aio` agree on
/// which coupons this tool clipped (it never unclips coupons you clipped by hand) and on the last run.
enum SharedState {
    static let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".kroger-aio")
    static let ledgerURL = dir.appendingPathComponent("clipped_coupons.json")
    static let lastRunURL = dir.appendingPathComponent("last_run.json")

    static func timestamp(_ d: Date = Date()) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: d)
    }

    // MARK: Ledger

    static func loadLedger() -> [String: [String: String]] {
        guard let d = try? Data(contentsOf: ledgerURL),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return j["clipped"] as? [String: [String: String]] ?? [:]
    }

    static func saveLedger(_ ledger: [String: [String: String]]) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: ["clipped": ledger], options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: ledgerURL, options: .atomic)
        }
    }

    // MARK: Last run

    struct LastRun { let domain: String; let at: Date?; let newCount: Int }

    static func lastRun() -> LastRun? {
        guard let d = try? Data(contentsOf: lastRunURL),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let domain = j["domain"] as? String else { return nil }
        let at = (j["at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        let new = ((j["result"] as? [String: Any])?["new"] as? [Any])?.count ?? 0
        return LastRun(domain: domain, at: at, newCount: new)
    }

    static func writeLastRun(domain: String, result: [String: Any]) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let j: [String: Any] = ["domain": domain, "at": timestamp(), "result": result, "via": "Coupon Clipper"]
        if let d = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: lastRunURL, options: .atomic)
        }
    }
}
