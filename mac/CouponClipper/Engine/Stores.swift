import Foundation

/// A Kroger-family store website. Brand sites mount the coupons app under /savings; kroger.com does not
/// (verified live in 2026, same table as src/kroger_aio/config.py).
struct Store: Hashable, Identifiable {
    let domain: String
    let name: String
    var id: String { domain }

    var hasSavingsPrefix: Bool { domain != "kroger.com" }
    var base: URL { URL(string: "https://www.\(domain)")! }
    var couponsPath: String { (hasSavingsPrefix ? "/savings" : "") + "/cl/coupons" }
    var couponsURL: URL { URL(string: "https://www.\(domain)\(couponsPath)")! }
    var signInURL: URL {
        var c = URLComponents(string: "https://www.\(domain)/signin")!
        c.queryItems = [URLQueryItem(name: "redirectUrl", value: couponsPath)]
        return c.url!
    }

    static let all: [Store] = [
        Store(domain: "kroger.com", name: "Kroger"),
        Store(domain: "ralphs.com", name: "Ralphs"),
        Store(domain: "fredmeyer.com", name: "Fred Meyer"),
        Store(domain: "frysfood.com", name: "Fry's"),
        Store(domain: "kingsoopers.com", name: "King Soopers"),
        Store(domain: "smithsfoodanddrug.com", name: "Smith's"),
        Store(domain: "dillons.com", name: "Dillons"),
        Store(domain: "qfc.com", name: "QFC"),
        Store(domain: "food4less.com", name: "Food 4 Less"),
        Store(domain: "marianos.com", name: "Mariano's"),
        Store(domain: "picknsave.com", name: "Pick 'n Save"),
        Store(domain: "metromarket.net", name: "Metro Market"),
        Store(domain: "bakersplus.com", name: "Baker's"),
        Store(domain: "citymarket.com", name: "City Market"),
    ]

    static func named(_ domain: String) -> Store {
        all.first { $0.domain == domain.lowercased() } ?? all[0]
    }
}
