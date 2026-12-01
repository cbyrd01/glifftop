import AppKit
import SwiftUI

/// Asks before its window closes while `question` gives a sentence: a sheet with Stop and Close
/// and Cancel; Stop and Close awaits `stop`, then closes the window. With no question the
/// window closes as it would.
///
/// It stands in as the window's delegate, passing every other call to the one SwiftUI set.
struct WindowCloseGuard: NSViewRepresentable {
    let question: () -> String?
    let stop: () async -> Void

    func makeNSView(context: Context) -> CloseGuardView { CloseGuardView() }

    func updateNSView(_ view: CloseGuardView, context: Context) {
        (view.question, view.stop) = (question, stop)
    }
}

final class CloseGuardView: NSView {
    var question: () -> String? = { nil }
    var stop: () async -> Void = {}
    private var proxy: CloseDelegateProxy?
    private var asking = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, proxy == nil else { return }
        let proxy = CloseDelegateProxy(original: window.delegate) { [weak self] window in
            self?.shouldClose(window) ?? true
        }
        self.proxy = proxy
        window.delegate = proxy
    }

    private func shouldClose(_ window: NSWindow) -> Bool {
        guard let question = question() else { return true }
        guard !asking else { return false }
        asking = true
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = "Closing this window stops it."
        alert.addButton(withTitle: "Stop and Close")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self, weak window] response in
            guard let self else { return }
            guard response == .alertFirstButtonReturn else {
                asking = false
                return
            }
            let stop = stop
            Task { @MainActor in
                await stop()
                self.asking = false
                window?.close()
            }
        }
        return false
    }
}

/// The window's delegate while a `CloseGuardView` is in it: `windowShouldClose` asks the guard
/// first, then SwiftUI's own delegate; everything else goes to SwiftUI's.
private final class CloseDelegateProxy: NSObject, NSWindowDelegate {
    // Set once, in `init`; a weak reference reads safely from any thread, as the runtime may
    // ask `responds(to:)` off the main one.
    private nonisolated(unsafe) weak var original: (any NSWindowDelegate)?
    private let shouldClose: (NSWindow) -> Bool

    init(original: (any NSWindowDelegate)?, shouldClose: @escaping (NSWindow) -> Bool) {
        (self.original, self.shouldClose) = (original, shouldClose)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard shouldClose(sender) else { return false }
        return original?.windowShouldClose?(sender) ?? true
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || original?.responds(to: selector) == true
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
        let original = original
        return original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
    }
}
