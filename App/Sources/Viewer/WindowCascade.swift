#if os(macOS)
import AppKit
import SwiftUI

/// Steps each new document window down and to the right of the last one,
/// as Mac document apps do, instead of stacking them exactly.
struct WindowCascade: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { CascadingView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    @MainActor
    private final class CascadingView: NSView {
        /// Where the next window's top-left corner goes.
        private static var next = NSPoint.zero
        private var placed = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !placed else { return }
            placed = true
            // Once SwiftUI has given the window its size and place.
            DispatchQueue.main.async {
                let others = NSApp.windows.contains {
                    $0 !== window && $0.isVisible && $0.styleMask.contains(.titled) && !($0 is NSPanel)
                }
                // The first window stays where it opened; .zero leaves it put.
                Self.next = window.cascadeTopLeft(from: others ? Self.next : .zero)
            }
        }
    }
}
#endif
