import SwiftUI
import WebKit

/// A Hairline line drawing that answers the pointer. The sources are in mac/Design.
struct HairlineFigure: NSViewRepresentable {
    enum Name: String { case sleeves, tin }
    let name: Name

    func makeNSView(context: Context) -> WKWebView {
        let view = QuietWebView()
        view.underPageBackgroundColor = NSColor(Theme.canvas)
        view.setAccessibilityElement(false)
        if let url = Bundle.main.url(forResource: name.rawValue, withExtension: "html") {
            view.loadFileURL(url, allowingReadAccessTo: url)
        }
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {}

    /// It is a picture, so it takes no focus, scrolling, menu or dropped files.
    private final class QuietWebView: WKWebView {
        override var acceptsFirstResponder: Bool { false }
        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
        override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) { menu.removeAllItems() }
        override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {}
    }
}
