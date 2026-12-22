import AppKit
import SwiftUI

enum PopoverFrame {
    /// The window frame that fits the content and hangs from `top`. Without a measured content
    /// height the window keeps its own.
    static func fitted(_ window: NSRect, contentHeight: CGFloat, top: CGFloat) -> NSRect {
        let height = contentHeight > 0 ? contentHeight.rounded(.up) : window.height
        return NSRect(x: window.minX, y: top - height, width: window.width, height: height)
    }
}

/// Fits the `MenuBarExtra` window to the content, which that style does not do reliably. The top
/// hangs from the menu bar, not the current frame: the window is reused and may have drifted.
@MainActor
private final class TopPinningView: NSView {
    // Only ever mutated from main-actor-isolated methods during the view's lifetime, and read
    // exactly once more after that, from `deinit` — which itself runs nonisolated and so cannot
    // touch actor-isolated stored state, even read-only, without this escape hatch.
    nonisolated(unsafe) private var resizeObserver: NSObjectProtocol?
    nonisolated(unsafe) private var keyObserver: NSObjectProtocol?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeObservers()
        guard let window else { return }

        let refit: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.fit() }
        }
        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: window, queue: .main, using: refit
        )
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main, using: refit
        )
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        scheduleFit()
    }

    /// Deferred by a run-loop turn, so `MenuBarExtra`'s own resize lands first.
    private func scheduleFit() {
        Task { @MainActor [weak self] in self?.fit() }
    }

    private func fit() {
        guard let window, let top = window.screen?.visibleFrame.maxY else { return }
        let height = window.frameRect(forContentRect: bounds).height
        let frame = PopoverFrame.fitted(window.frame, contentHeight: height, top: top)
        guard frame != window.frame else { return }
        window.setFrame(frame, display: true)
    }

    private func removeObservers() {
        [resizeObserver, keyObserver].forEach { observer in
            observer.map(NotificationCenter.default.removeObserver)
        }
        resizeObserver = nil
        keyObserver = nil
    }

    deinit {
        // `removeObservers()` is main-actor isolated, but `deinit` runs nonisolated even for a
        // `@MainActor` class, so the tokens are removed directly via the thread-safe API.
        resizeObserver.map(NotificationCenter.default.removeObserver)
        keyObserver.map(NotificationCenter.default.removeObserver)
    }
}

/// Invisible view whose size is the content's size. Must stay a `.background` of the
/// `MenuBarExtra` content, a zero frame would disable the fitting.
struct MenuBarWindowTopPinner: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        TopPinningView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
