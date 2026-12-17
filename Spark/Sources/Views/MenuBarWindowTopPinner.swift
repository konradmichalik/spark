import AppKit
import SwiftUI

/// Keeps the `MenuBarExtra`'s `.window`-style host window flush under the menu bar while it's
/// open. That style anchors the window at its bottom edge when the SwiftUI content grows or
/// shrinks, so a smaller screen (Antigravity next to Claude) leaves a gap above the header and a
/// taller one pushes the header off-screen. The window is also reused across openings, so a top
/// edge remembered from an earlier frame can already be drifted. The menu bar's lower edge
/// (`visibleFrame.maxY`) is the one fixed reference, so the top is re-asserted against it after
/// every resize and on every appearance, keeping the horizontal position AppKit chose.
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

        // `NotificationCenter`'s closure parameter is `@Sendable` regardless of the `queue:
        // .main` guarantee, so touching main-actor state here requires explicitly hopping onto
        // the actor. The hop also defers to the next run-loop turn, which wins against a later
        // positioning pass from AppKit's own layout that would overwrite an inline correction.
        let pin: @Sendable (Notification) -> Void = { [weak window] _ in
            Task { @MainActor in
                guard let window, let top = window.screen?.visibleFrame.maxY else { return }
                window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
            }
        }
        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: window, queue: .main, using: pin
        )
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main, using: pin
        )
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

/// Zero-size, invisible view that exists only to hook into `viewDidMoveToWindow` — see
/// `TopPinningView`. Add via `.background(MenuBarWindowTopPinner())` on the content passed to
/// `MenuBarExtra`.
struct MenuBarWindowTopPinner: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        TopPinningView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
