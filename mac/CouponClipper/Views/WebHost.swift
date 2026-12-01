import SwiftUI
import WebKit

/// Puts the app's one WKWebView into a SwiftUI view. The same web view moves between the hidden 1 pt
/// host in the main window (where it does its work, still counted as visible so the page keeps running)
/// and the sign-in sheet; whichever host was updated last takes it.
struct WebHost: NSViewRepresentable {
    let webView: WKWebView
    /// Changes whenever the sheet opens or closes, so the main window's host reclaims the view.
    var generation: Bool = false
    var fills = true

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        adopt(into: v)
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        if webView.superview !== v { adopt(into: v) }
    }

    private func adopt(into v: NSView) {
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = true
        if fills {
            webView.frame = v.bounds
            webView.autoresizingMask = [.width, .height]
        } else {
            // Lay the page out at a desktop size even though the host is tiny.
            webView.frame = NSRect(x: 0, y: 0, width: 1100, height: 800)
            webView.autoresizingMask = []
        }
        v.addSubview(webView)
    }
}
