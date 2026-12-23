import SwiftUI

// MenuBarExtra can keep the view attached while hidden and restore an old frame.
// Track the window separately from SwiftUI's appearance callbacks.
struct MenuWindowFit: NSViewRepresentable {
    let onVisibilityChange: (Bool) -> Void

    func makeNSView(context: Context) -> SizingView { SizingView() }
    func updateNSView(_ view: SizingView, context: Context) { view.onVisibilityChange = onVisibilityChange }

    final class SizingView: NSView {
        var onVisibilityChange: ((Bool) -> Void)?
        private var visibility: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            visibility = window?.observe(\.isVisible, options: [.initial, .old, .new]) { [weak self] _, change in
                let visible = change.newValue == true
                let wasVisible = change.oldValue == true
                DispatchQueue.main.async {
                    if visible {
                        self?.onVisibilityChange?(true)
                        self?.fit()
                    } else if wasVisible {
                        // Don't restore a previous control's focus ring on the next click.
                        self?.window?.makeFirstResponder(nil)
                        self?.onVisibilityChange?(false)
                    }
                }
            }
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            // Let SwiftUI finish layout before adjusting the window around its top edge.
            DispatchQueue.main.async { [weak self] in self?.fit() }
        }

        private func fit() {
            guard let window, let content = window.contentView, bounds.height > 0 else { return }
            let delta = ceil(bounds.height) - content.bounds.height
            guard abs(delta) >= 1 else { return }
            var frame = window.frame
            frame.origin.y -= delta
            frame.size.height += delta
            window.setFrame(frame, display: true)
        }
    }
}
