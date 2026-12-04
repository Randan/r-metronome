import AppKit
import SwiftUI

/// Resizes the hosting window whenever the layout height changes.
///
/// SwiftUI's `.windowResizability(.contentSize)` no longer reliably follows
/// content that changes height at runtime on recent macOS releases. The
/// window limits still come from the view's `.frame(minHeight:maxHeight:)`;
/// this only moves the window to the new layout height, keeping the top edge
/// in place. Windows use a full-size content view, so the title bar inset
/// (`contentLayoutRect`) has to be added on top of the layout height.
struct WindowContentSizer: NSViewRepresentable {
    let height: CGFloat

    func makeNSView(context: Context) -> SizerView {
        SizerView()
    }

    func updateNSView(_ nsView: SizerView, context: Context) {
        nsView.update(height: height)
    }

    final class SizerView: NSView {
        private var height: CGFloat = 0
        private var appliedHeight: CGFloat?

        func update(height: CGFloat) {
            self.height = height
            apply()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        private func apply() {
            guard height > 0 else { return }

            // Resizing from inside a SwiftUI update pass is not allowed.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }

                // Only follow layout changes; do not undo a manual resize.
                guard self.appliedHeight != self.height else { return }
                self.appliedHeight = self.height

                let titleInset = window.frame.height - window.contentLayoutRect.height
                let targetFrameHeight = self.height + titleInset
                guard abs(window.frame.height - targetFrameHeight) > 0.5 else { return }

                var frame = window.frame
                frame.origin.y = window.frame.maxY - targetFrameHeight
                frame.size.height = targetFrameHeight
                window.setFrame(frame, display: true, animate: window.isVisible)
            }
        }
    }
}
