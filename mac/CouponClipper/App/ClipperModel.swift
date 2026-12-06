import AppKit
import Foundation
import SwiftUI

/// Everything the window shows, and the one action that matters: clip every coupon that fits.
@MainActor
final class ClipperModel: ObservableObject {
    enum Phase: Equatable {
        case loading(String)
        case signedOut
        case ready
        case clipping
        case done
        case failed(String)
    }

    struct Clipped: Identifiable, Hashable {
        let coupon: Coupon
        var id: String { coupon.id }
    }

    @Published var phase: Phase = .loading("Opening the store")
    @Published var card = CardSnapshot()
    /// Departments to clip from; empty means all of them.
    @Published var departments: Set<String> = []
    @Published var target: Int {
        didSet { UserDefaults.standard.set(target, forKey: "target") }
    }
    @Published var store: Store {
        didSet {
            UserDefaults.standard.set(store.domain, forKey: "store")
            web.switchTo(store)
            refresh()
        }
    }
    @Published var showingSignIn = false
    @Published var showingStorePage = false

    // A run in progress or just finished.
    @Published var runTotal = 0
    @Published var runDone = 0
    @Published var current: String?
    @Published var clipped: [Clipped] = []
    @Published var runNote: String?
    @Published var lastRun: SharedState.LastRun?
    @Published var updatedAt: Date?

    let web: WebSession
    private lazy var engine = CouponEngine(web: web)
    private var task: Task<Void, Never>?

    init() {
        let saved = UserDefaults.standard.string(forKey: "store")
            ?? SharedState.lastRun()?.domain ?? "kroger.com"
        let s = Store.named(saved)
        store = s
        let t = UserDefaults.standard.integer(forKey: "target")
        target = t == 0 ? 239 : t
        web = WebSession(store: s)
        lastRun = SharedState.lastRun()
    }

    // MARK: What the window derives

    var pool: [Coupon] {
        let list = departments.isEmpty ? card.available : card.available.filter { !departments.isDisjoint(with: $0.categories) }
        return list.sorted(by: CouponEngine.order)
    }
    var onCard: Int { card.onCard.count }
    var room: Int { max(0, target - onCard) }
    var willClip: Int { min(room, pool.count) }
    var clippedValue: Double { clipped.reduce(0) { $0 + $1.coupon.dollars } }
    /// Which screen the window shows, for its transitions (a new loading message is not a new screen).
    var screen: String {
        switch phase {
        case .loading: return "loading"
        case .signedOut: return "signedOut"
        case .ready: return "ready"
        case .clipping: return "clipping"
        case .done: return "done"
        case .failed: return "failed"
        }
    }
    var isBusy: Bool {
        if case .loading = phase { return true }
        return phase == .clipping
    }

    // MARK: Actions

    func refresh() {
        task?.cancel()
        if let sample = ProcessInfo.processInfo.environment["CLIPPER_SAMPLE"] { return loadSample(sample) }
        task = Task { await load() }
    }

    private func load() async {
        phase = .loading("Opening \(store.name)")
        do {
            try await engine.prepare()
            if let out = ProcessInfo.processInfo.environment["CLIPPER_DEBUG_LOG"] {
                try? await Task.sleep(for: .seconds(8))
                var text = await web.requestLog()
                if let file = ProcessInfo.processInfo.environment["CLIPPER_DEBUG_EVAL"],
                   let js = try? String(contentsOfFile: file, encoding: .utf8) {
                    text = await web.debugEval(js)
                }
                try? text.write(toFile: out, atomically: true, encoding: .utf8)
            }
            phase = .loading("Reading your card")
            card = try await engine.snapshot()
            updatedAt = Date()
            departments.formIntersection(card.departments.map(\.name))
            phase = .ready
        } catch is CancellationError {
        } catch ClipError.notSignedIn {
            phase = .signedOut
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Opens the store's own coupons page in the app (where you are signed in) to double-check.
    func showStorePage() {
        task?.cancel()
        web.load(store.couponsURL)
        showingStorePage = true
    }

    func signIn() {
        showingSignIn = true
        web.load(store.signInURL)
    }

    /// Called while the sign-in sheet is open; closes it once the coupons page shows you signed in.
    func checkSignIn() async {
        guard showingSignIn, web.currentURL?.path.hasSuffix("/cl/coupons") == true else { return }
        for _ in 0..<20 {
            if await web.signInState() == .signedIn {
                showingSignIn = false
                refresh()
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    func signOut() {
        task?.cancel()
        task = Task {
            await web.signOut()
            card = CardSnapshot()
            phase = .signedOut
        }
    }

    func clipAll() {
        guard phase == .ready, willClip > 0 else { return }
        task?.cancel()
        task = Task { await run() }
    }

    func stop() { task?.cancel() }

    func finish() {
        clipped = []
        runNote = nil
        phase = .ready
    }

    private func run() async {
        let candidates = Array(pool.prefix(room))
        runTotal = candidates.count
        runDone = 0
        clipped = []
        runNote = nil
        phase = .clipping
        var ledger = SharedState.loadLedger()
        let before = Set(card.onCard.map(\.id))
        // Drop ledger entries the server says are not on the card (expired or never accepted).
        for id in ledger.keys where !before.contains(id) { ledger.removeValue(forKey: id) }
        var failed = 0
        var full = false

        do {
            for c in candidates {
                try Task.checkCancellation()
                current = c.title
                switch try await engine.clip(c.id) {
                case .ok:
                    ledger[c.id] = ["name": c.title, "clipped_at": SharedState.timestamp()]
                    SharedState.saveLedger(ledger)
                    clipped.append(Clipped(coupon: c))
                    move(c)
                case .alreadyOn:
                    move(c)
                case .cardFull:
                    full = true
                case .failed:
                    failed += 1
                }
                runDone += 1
                if full || failed >= 5 { break }
                try await Task.sleep(for: .milliseconds(400))
            }
        } catch {
            runNote = "Stopped. \(clipped.count) clipped before you stopped."
        }
        current = nil
        if full { runNote = "Your card is full. Old coupons expire weekly and make room again." }
        else if failed >= 5 { runNote = "The store refused \(failed) coupons in a row, so Coupon Clipper stopped." }
        else if failed > 0 { runNote = "\(failed) coupon\(failed == 1 ? "" : "s") couldn't be clipped." }

        // Server truth for the totals, and the shared files the CLI reads.
        if let fresh = try? await engine.snapshot() { card = fresh; updatedAt = Date() }
        SharedState.writeLastRun(domain: store.domain, result: [
            "clipped": clipped.count, "failed": failed, "new": clipped.map(\.coupon.title),
            "capacity_reached": full, "target": target, "target_reached": onCard >= target,
            "total_available": card.available.count, "domain": store.domain,
            "clipped_now_total": card.totals.clipped, "clipped_savings_total": card.totals.savings,
        ])
        lastRun = SharedState.lastRun()
        phase = .done
        if !NSApp.isActive && !clipped.isEmpty { NSApp.requestUserAttention(.informationalRequest) }
    }

    private func move(_ c: Coupon) {
        card.available.removeAll { $0.id == c.id }
        if !card.onCard.contains(where: { $0.id == c.id }) { card.onCard.append(c) }
    }
}

// MARK: - Sample data for screenshots (CLIPPER_SAMPLE=ready|clipping|done|signedout); touches no website.

extension ClipperModel {
    fileprivate func loadSample(_ which: String) {
        func c(_ i: Int, _ t: String, _ v: Double, _ d: String, on: Bool = false) -> Coupon {
            Coupon(["id": "\(i)", "title": t, "value": v, "categories": [d], "addedToCard": on])!
        }
        let available = [
            c(1, "Save $3.00 on Tide Pods, 42 ct or larger", 3, "Household"),
            c(2, "Save $2.00 on any two Chobani Greek Yogurt multipacks", 2, "Dairy"),
            c(3, "Save $1.50 on Simple Truth Organic Strawberries, 1 lb", 1.5, "Produce"),
            c(4, "Save $1.25 on Sargento Shredded Cheese, 8 oz", 1.25, "Dairy"),
            c(5, "Save $1.00 on Private Selection Ground Coffee", 1, "Beverages"),
            c(6, "Save $0.75 on Barilla Pasta, any 2", 0.75, "Pantry"),
            c(7, "Save $2.50 on Kroger Boneless Chicken Breast, family pack", 2.5, "Meat & Seafood"),
            c(8, "Save $1.00 on Dave's Killer Bread", 1, "Bakery"),
        ] + (9...62).map { c($0, "Save $0.50 on item \($0)", 0.5, ["Pantry", "Beverages", "Snacks", "Frozen", "Personal Care"][$0 % 5]) }
        card = CardSnapshot(totals: { var t = CardTotals(); t.savings = 412.80; t.expiring = 9; return t }(),
                            onCard: (100...283).map { c($0, "On card \($0)", 1, "Pantry", on: true) },
                            available: available)
        updatedAt = Date().addingTimeInterval(-120)
        switch which {
        case "signedout": phase = .signedOut
        case "clipping":
            phase = .clipping; runTotal = 55; runDone = 12; current = available[3].title
            clipped = available.prefix(3).map { Clipped(coupon: $0) }
        case "done":
            clipped = available.prefix(8).map { Clipped(coupon: $0) }
            runNote = "2 coupons couldn't be clipped."
            phase = .done
        case "failed": phase = .failed(ClipError.blocked.localizedDescription)
        default: phase = .ready
        }
    }
}
