import AppKit
import SwiftUI

/// Reports whether the window that holds this view can currently be seen.
struct VisibilityReader: NSViewRepresentable {
    let changed: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> Probe { Probe(changed: changed) }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        private let changed: @MainActor (Bool) -> Void

        init(changed: @escaping @MainActor (Bool) -> Void) {
            self.changed = changed
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            if let window {
                for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification] {
                    center.addObserver(self, selector: #selector(windowChanged), name: name, object: window)
                }
            }
            report()
        }

        @objc private func windowChanged(_ notification: Notification) {
            if notification.name == NSWindow.willCloseNotification {
                changed(false)
            } else {
                report()
            }
        }

        private func report() {
            // Deferred so that state is not changed in the middle of a view update.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                changed(window?.occlusionState.contains(.visible) ?? false)
            }
        }
    }
}
