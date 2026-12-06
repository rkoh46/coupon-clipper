import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: ClipperModel

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.phase {
                case .loading(let what): LoadingView(text: what).transition(.opacity)
                case .signedOut: SignedOutView().transition(.glassPart)
                case .failed(let why): FailedView(message: why).transition(.glassPart)
                case .ready, .clipping: CardView().transition(.glassPart)
                case .done: ReceiptView().transition(.glassPart)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(LiquidGlass.travel, value: model.screen)
            BottomBar()
        }
        .background(Color(nsColor: .windowBackgroundColor))
        // The working web view: 1 pt, inside the window so the page counts as visible and keeps running.
        .background(alignment: .topLeading) {
            WebHost(webView: model.web.webView, generation: model.showingSignIn || model.showingStorePage, fills: false)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Menu {
                    Picker("Store", selection: $model.store) {
                        ForEach(Store.all) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Label(model.store.name, systemImage: "storefront")
                        .labelStyle(.titleAndIcon)
                }
                .menuIndicator(.visible)
                .fixedSize()
                .disabled(model.isBusy)
                .help("Choose the store whose website Coupon Clipper uses")
            }
        }
        .navigationTitle("Coupon Clipper")
        .sheet(isPresented: $model.showingSignIn) { WebSheet(title: "Sign in to \(model.store.name)") { model.showingSignIn = false; model.refresh() } }
        .sheet(isPresented: $model.showingStorePage) { WebSheet(title: "Your coupons on \(model.store.domain)") { model.showingStorePage = false; model.refresh() } }
    }
}

// MARK: - Card

/// The loyalty card: what is on it, how much room is left, and what the next click will add.
struct CardView: View {
    @EnvironmentObject var model: ClipperModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                CardPanel()
                if model.phase == .clipping {
                    ProgressPanel().transition(.glassPart)
                } else {
                    Departments().transition(.glassPart)
                }
            }
            .padding(24)
        }
    }
}

struct CardPanel: View {
    @EnvironmentObject var model: ClipperModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("On your card").font(.callout).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(model.onCard)")
                            .font(.system(size: 44, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.identity)
                        Text("of \(model.target)").font(.title3).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Savings on card").font(.callout).foregroundStyle(.secondary)
                    Text(model.card.totals.savings, format: .currency(code: "USD"))
                        .font(.system(.title3, design: .monospaced))
                }
            }
            CardMeter(onCard: model.onCard, adding: model.phase == .clipping ? 0 : model.willClip,
                      target: model.target, cap: CouponEngine.cardCap)
            HStack {
                Text(roomText).foregroundStyle(.secondary)
                Spacer()
                if model.card.totals.expiring > 0 {
                    Text("\(model.card.totals.expiring) expiring soon").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .monospacedDigit()
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08)))
        .animation(LiquidGlass.travel, value: model.onCard)
        .animation(LiquidGlass.travel, value: model.willClip)
    }

    private var roomText: String {
        if model.room == 0 { return "Card is at your limit of \(model.target)" }
        return "Room for \(model.room) more"
    }
}

/// One bar for the whole card: clipped, about to be clipped, a tick at your limit, then the store's cap.
struct CardMeter: View {
    let onCard: Int
    let adding: Int
    let target: Int
    let cap: Int

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let x = { (n: Int) in w * CGFloat(min(n, cap)) / CGFloat(cap) }
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.08))
                Capsule().fill(Color.accentColor.opacity(0.3)).frame(width: x(onCard + adding))
                Capsule().fill(Color.accentColor).frame(width: x(onCard))
                Rectangle().fill(.primary.opacity(0.5)).frame(width: 2, height: 16).offset(x: x(target) - 1)
            }
            .frame(height: 8)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel("\(onCard) of \(target) coupons on your card")
    }
}

struct Departments: View {
    @EnvironmentObject var model: ClipperModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.card.available.isEmpty ? "Nothing new to clip" : "Not on your card yet")
                    .font(.headline)
                Spacer()
                Text("\(model.card.available.count)").font(.callout.monospaced()).foregroundStyle(.secondary)
            }
            if model.card.available.isEmpty {
                Text("Every coupon \(model.store.name) has for you is already on your card. Check back in a few days.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    row(nil, "All departments", model.card.available.count)
                    ForEach(model.card.departments, id: \.name) { d in
                        Divider().padding(.leading, 12)
                        row(d.name, d.name, d.count)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08)))
                Text("Highest value first. Choose one or more departments to clip only those.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ value: String?, _ label: String, _ count: Int) -> some View {
        let selected = value.map { model.departments.contains($0) } ?? model.departments.isEmpty
        return Button {
            if let v = value {
                if model.departments.contains(v) { model.departments.remove(v) } else { model.departments.insert(v) }
            } else {
                model.departments = []
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .opacity(selected ? 1 : 0)
                    .scaleEffect(selected ? 1 : 0.4)
                    .animation(LiquidGlass.press, value: selected)
                    .frame(width: 16)
                Text(label)
                Spacer()
                Text("\(count)").font(.callout.monospaced()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ProgressPanel: View {
    @EnvironmentObject var model: ClipperModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Clipping \(min(model.runDone + 1, model.runTotal)) of \(model.runTotal)").font(.headline).monospacedDigit()
                Spacer()
                Text("\(model.clipped.count) added").font(.callout.monospaced()).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(model.runDone), total: Double(max(model.runTotal, 1)))
            Text(model.current ?? " ")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            if !model.clipped.isEmpty {
                VStack(spacing: 0) {
                    ForEach(model.clipped.reversed()) { item in
                        ReceiptLine(title: item.coupon.title,
                                    amount: item.coupon.amount)
                            .transition(.glassPart)
                    }
                }
                .padding(.top, 16)
                .animation(LiquidGlass.push, value: model.clipped.count)
            }
        }
    }
}

// MARK: - Receipt

/// After a run: what went on the card, like the bottom of a till receipt.
struct ReceiptView: View {
    @EnvironmentObject var model: ClipperModel
    @State private var noteShown = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.clipped.isEmpty ? "Nothing new clipped" : "Clipped \(model.clipped.count) coupon\(model.clipped.count == 1 ? "" : "s")")
                        .font(.title2.weight(.medium))
                    Text("\(model.onCard) on your \(model.store.name) card now")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let note = model.runNote, noteShown {
                    // A notice over the page: small, on glass, rising into place once the receipt is up.
                    Label(note, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .glass(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .transition(.glassRise)
                }
                if !model.clipped.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(model.clipped) { item in
                            ReceiptLine(title: item.coupon.title,
                                        amount: item.coupon.amount)
                        }
                        Divider().padding(.vertical, 8)
                        ReceiptLine(title: "Up to", amount: model.clippedValue.formatted(.currency(code: "USD")), strong: true)
                    }
                    .padding(20)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08)))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(LiquidGlass.rise) { noteShown = true }
        }
    }
}

struct ReceiptLine: View {
    let title: String
    let amount: String
    var strong = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
                .fontWeight(strong ? .medium : .regular)
            // Dotted leader, as on a receipt.
            Line().stroke(style: StrokeStyle(lineWidth: 1, dash: [1, 3]))
                .foregroundStyle(.tertiary)
                .frame(minWidth: 16, maxHeight: 1)
            Text(amount)
                .font(.system(.body, design: .monospaced))
                .fontWeight(strong ? .medium : .regular)
                .foregroundStyle(strong ? .primary : .secondary)
                .fixedSize()
                .layoutPriority(2)
        }
        .padding(.vertical, 4)
    }

    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

// MARK: - Other states

struct LoadingView: View {
    let text: String
    var body: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.regular)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

struct SignedOutView: View {
    @EnvironmentObject var model: ClipperModel
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            VStack(spacing: 8) {
                Text("Sign in to \(model.store.name)").font(.title2.weight(.medium))
                Text("Coupons go on the loyalty card of your \(model.store.name) account. You sign in once, on \(model.store.domain)'s own page; Coupon Clipper never sees your password.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 340)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Sign In") { model.signIn() }
                .glassButtonStyle(prominent: true)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(32)
    }
}

struct FailedView: View {
    @EnvironmentObject var model: ClipperModel
    let message: String
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.secondary)
            Text("Couldn't read your card").font(.title2.weight(.medium))
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("Show Store Page") { model.showStorePage() }
                    .glassButtonStyle()
                Button("Try Again") { model.refresh() }
                    .glassButtonStyle(prominent: true)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(32)
    }
}

// MARK: - Bottom bar

struct BottomBar: View {
    @EnvironmentObject var model: ClipperModel

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                Text(status).font(.callout).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                if !model.isBusy && model.phase != .signedOut {
                    Button { model.refresh() } label: { GlassIconLabel(systemImage: "arrow.clockwise") }
                        .buttonStyle(GlassPressStyle(swell: 1.08))
                        .help("Read your card again (⌘R)")
                        .accessibilityLabel("Refresh")
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
                if model.phase == .ready || model.phase == .done || model.phase == .signedOut {
                    Button("View on \(model.store.domain)") { model.showStorePage() }
                        .buttonStyle(.link)
                        .font(.callout)
                        .help("Open your coupons page on the store's website to double-check")
                        .padding(.leading, 4)
                }
                Spacer(minLength: 12)
                if model.phase == .ready || model.phase == .clipping || model.phase == .done {
                    ClipAction()
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 64)
            .animation(LiquidGlass.travel, value: model.screen)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var status: String {
        switch model.phase {
        case .clipping: return "Keep this window open"
        case .signedOut, .loading, .failed: return model.store.domain
        default:
            if let at = model.updatedAt {
                return "Updated \(at.formatted(.relative(presentation: .named)))"
            }
            if let last = model.lastRun, let at = last.at {
                return "Last clipped \(at.formatted(.relative(presentation: .named)))"
            }
            return model.store.domain
        }
    }
}

/// The screen's one main action. It is one glass capsule that keeps its place through the whole run:
/// "Clip 55 Coupons", then "Clipping…" with a spinner (Stop rises beside it), then "Clipped" with a tick,
/// settling to "Done".
struct ClipAction: View {
    @EnvironmentObject var model: ClipperModel
    @State private var justClipped = false
    /// In a window in the background the accent leaves the glass, as with any default button on the Mac.
    @Environment(\.controlActiveState) private var active
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            if model.phase == .clipping {
                Button { model.stop() } label: {
                    Text("Stop")
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .glass(Capsule(), interactive: true)
                }
                .buttonStyle(GlassPressStyle())
                .keyboardShortcut(.cancelAction)
                .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            }
            Button(action: run) {
                HStack(spacing: 6) {
                    if model.phase == .clipping {
                        ProgressView().controlSize(.small).colorScheme(active == .inactive ? colorScheme : .dark)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                    if model.phase == .done && justClipped {
                        Image(systemName: "checkmark").fontWeight(.semibold)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                    Text(title).contentTransition(.interpolate)
                }
                .fontWeight(.medium)
                .foregroundStyle(active == .inactive ? Color.primary : .white)
                .monospacedDigit()
                .padding(.horizontal, 18)
                .frame(height: 32)
                .glass(Capsule(), tint: Color.accentColor.opacity(0.9), interactive: model.phase != .clipping)
            }
            .buttonStyle(GlassPressStyle())
            .keyboardShortcut(.defaultAction)
            .disabled(model.phase == .ready && model.willClip == 0)
            .allowsHitTesting(model.phase != .clipping)
            .fixedSize()
        }
        .animation(LiquidGlass.travel, value: model.phase)
        .animation(LiquidGlass.travel, value: justClipped)
        .task(id: model.phase) {
            guard model.phase == .done, !model.clipped.isEmpty else { justClipped = false; return }
            justClipped = true
            try? await Task.sleep(for: .seconds(1.6))
            justClipped = false
        }
    }

    private func run() {
        switch model.phase {
        case .ready: model.clipAll()
        case .done: model.finish()
        default: break
        }
    }

    private var title: String {
        switch model.phase {
        case .clipping: return "Clipping…"
        case .done: return justClipped ? "Clipped" : "Done"
        default:
            let n = model.willClip
            if n == 0 { return model.room == 0 ? "Card Full" : "Nothing to Clip" }
            return "Clip \(n) Coupon\(n == 1 ? "" : "s")"
        }
    }
}

// MARK: - Sign-in / store page sheet

struct WebSheet: View {
    @EnvironmentObject var model: ClipperModel
    let title: String
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("Done", action: close)
                    .glassButtonStyle()
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            Divider()
            WebHost(webView: model.web.webView)
        }
        .frame(minWidth: 820, idealWidth: 960, minHeight: 640, idealHeight: 760)
    }
}
