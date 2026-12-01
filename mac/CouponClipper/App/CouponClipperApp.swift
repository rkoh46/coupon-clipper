import SwiftUI

@main
struct CouponClipperApp: App {
    @StateObject private var model = ClipperModel()

    var body: some Scene {
        Window("Coupon Clipper", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 480, idealWidth: 520, minHeight: 600, idealHeight: 680)
                .onAppear {
                    model.web.onNavigate = { _ in Task { await model.checkSignIn() } }
                    model.refresh()
                }
        }
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 520, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Coupons") {
                Button("Clip All") { model.clipAll() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.phase != .ready || model.willClip == 0)
                Button("Refresh") { model.refresh() }
                    .keyboardShortcut("r")
                    .disabled(model.isBusy)
                Divider()
                Button("View Coupons on \(model.store.domain)") { model.showStorePage() }
                Button("Sign Out of \(model.store.name)") { model.signOut() }
                    .disabled(model.isBusy)
            }
        }

        Settings {
            SettingsView().environmentObject(model)
        }
    }
}
