import Foundation

/// One digital coupon from Kroger's internal coupon API.
struct Coupon: Identifiable, Hashable {
    let id: String
    let title: String
    let value: Double
    let categories: [String]
    let onCard: Bool
    let isPoints: Bool
    let endDate: String?

    init?(_ j: [String: Any]) {
        guard let raw = j["id"] else { return nil }
        id = "\(raw)"
        title = (j["title"] as? String ?? j["shortDescription"] as? String ?? id)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        value = (j["value"] as? NSNumber)?.doubleValue ?? 0
        categories = j["categories"] as? [String] ?? []
        onCard = j["addedToCard"] as? Bool ?? false
        isPoints = (j["specialSavings"] as? [[String: Any]] ?? []).contains { $0["name"] as? String == "POINTS" }
        endDate = j["displayEndDate"] as? String
    }
}

/// The card totals from the API's meta block.
struct CardTotals: Equatable {
    var clipped = 0
    var unclipped = 0
    var savings = 0.0
    var expiring = 0

    init() {}
    init(meta j: [String: Any]?) {
        let s = ((j?["meta"] as? [String: Any])?["coupons"] as? [String: Any])
            .flatMap { ($0["userSavingsInfoByType"] as? [String: Any])?["standard"] as? [String: Any] } ?? [:]
        clipped = (s["clippedCount"] as? NSNumber)?.intValue ?? 0
        unclipped = (s["unclippedCount"] as? NSNumber)?.intValue ?? 0
        savings = (s["clippedSavingsTotalValue"] as? NSNumber)?.doubleValue ?? 0
        expiring = (s["expiringCount"] as? NSNumber)?.intValue ?? 0
    }
}

struct CardSnapshot: Equatable {
    var totals = CardTotals()
    var onCard: [Coupon] = []
    var available: [Coupon] = []

    var departments: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for c in available { for d in c.categories { counts[d, default: 0] += 1 } }
        return counts.map { ($0.key, $0.value) }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }
}

enum ClipError: LocalizedError {
    case notSignedIn, blocked, noHeaders, api(Int, String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: "You're signed out of the store."
        case .blocked: "The store's website refused the connection. Try again in a few minutes."
        case .noHeaders: "The coupons page didn't finish loading. Try again."
        case .api(let s, let b): "The coupon service answered \(s == 0 ? "with no response" : "\(s)"): \(b.prefix(160))"
        }
    }
}

/// Swift port of src/kroger_aio/coupons.py: list every coupon, then clip the best ones that fit under the
/// target, highest value first (points offers first, they have no dollar value).
@MainActor
final class CouponEngine {
    static let cardCap = 250
    static let base = "/atlas/v1/savings-coupons/v1"
    private let active = "filter.status=active"

    let web: WebSession
    private var headers: [String: String] = [:]

    init(web: WebSession) { self.web = web }

    func prepare() async throws {
        switch try await web.openCoupons() {
        case .signedOut: throw ClipError.notSignedIn
        case .blocked: throw ClipError.blocked
        case .unknown: throw ClipError.noHeaders
        case .signedIn: break
        }
        headers = await web.atlasHeaders()
        if headers.isEmpty { throw ClipError.noHeaders }
    }

    /// Every active coupon, paginated. `addedToCard` on each coupon is the truth; the server's
    /// unclipped filter returns the whole list anyway.
    func snapshot() async throws -> CardSnapshot {
        var all: [Coupon] = []
        var totals = CardTotals()
        var offset = 0
        let size = 100
        while true {
            let r = try await web.get("\(Self.base)/coupons?\(active)&page.size=\(size)&page.offset=\(offset)", headers: headers)
            guard r.status == 200, let j = r.json else {
                if r.status == 401 || r.status == 403 && offset == 0 { throw ClipError.notSignedIn }
                throw ClipError.api(r.status, r.body)
            }
            if j["meta"] != nil { totals = CardTotals(meta: j) }
            let batch = Self.batch(j).compactMap(Coupon.init)
            all += batch
            if batch.count < size { break }
            offset += size
            try await Task.sleep(for: .milliseconds(250))
        }
        var seen = Set<String>()
        all = all.filter { seen.insert($0.id).inserted }
        return CardSnapshot(totals: totals, onCard: all.filter(\.onCard), available: all.filter { !$0.onCard })
    }

    private static func batch(_ j: [String: Any]) -> [[String: Any]] {
        if let list = j["data"] as? [[String: Any]] { return list }
        if let d = j["data"] as? [String: Any] {
            for v in d.values { if let list = v as? [[String: Any]] { return list } }
        }
        return []
    }

    enum ClipResult { case ok, alreadyOn, cardFull, failed(Int, String) }

    func clip(_ id: String, unclip: Bool = false) async throws -> ClipResult {
        let r = try await web.post("\(Self.base)/clip-unclip", headers: headers,
                                   form: "action=\(unclip ? "UNCLIP" : "CLIP")&couponId=\(id)")
        if r.status == 200 { return .ok }
        let code = ((r.json?["errors"] as? [String: Any])?["code"] as? String) ?? String(r.body.prefix(120))
        if code.contains("TooManyCouponsOnCard") { return .cardFull }
        if r.status == 400 && !unclip { return .alreadyOn }
        return .failed(r.status, code)
    }

    static func order(_ a: Coupon, _ b: Coupon) -> Bool {
        if a.isPoints != b.isPoints { return a.isPoints }
        return a.value > b.value
    }
}
