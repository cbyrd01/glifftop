import AppKit
import os

/// What a drop of files onto the picture does, from the session's side.
struct FileDrop {
    /// Whether a drop is taken now: while the session streams, and only then.
    var takes: Bool
    /// A drag of files came over the picture (true) or left it, dropped or not (false).
    var hovering: (Bool) -> Void
    /// The files dropped; `promises` is the folder the promised ones were received into.
    var dropped: (_ urls: [URL], _ promises: URL?) -> Void
    /// Gets a promise folder ready, recorded before it is made, for the drag over the picture.
    var preparePromiseFolder: () -> Void
    /// The folder made ready, taken, or nil while it isn't ready yet.
    var takePromiseFolder: () -> URL?
    /// A folder made now, for a drop that came before one was ready.
    var makePromiseFolder: () async -> URL?
}

/// The picture takes files dragged onto it, from Finder (file URLs) or from an app such as
/// Photos or Mail (file promises, received into a folder of their own first), while the session
/// streams. While a drag is over it, the overlay shows and no pointer event goes to the host.
extension VideoNSView {
    /// The kinds of drag the picture registers for.
    static var dropTypes: [NSPasteboard.PasteboardType] {
        [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard let fileDrop, fileDrop.takes, hasFiles(sender) else { return [] }
        receivesDrag = true
        if hasPromises(sender) { fileDrop.preparePromiseFolder() }
        fileDrop.hovering(true)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        receivesDrag && fileDrop?.takes == true ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { endDrag() }

    override func draggingEnded(_ sender: any NSDraggingInfo) { endDrag() }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        receivesDrag && fileDrop?.takes == true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        defer { endDrag() }
        guard let fileDrop, fileDrop.takes else { return false }
        let items =
            sender.draggingPasteboard.readObjects(
                forClasses: [NSFilePromiseReceiver.self, NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) ?? []
        let urls = items.compactMap { $0 as? URL }
        let promises = items.compactMap { $0 as? NSFilePromiseReceiver }
        guard !promises.isEmpty else {
            fileDrop.dropped(urls, nil)
            return !urls.isEmpty
        }
        if let folder = fileDrop.takePromiseFolder() {
            Self.receive(promises, into: folder) { fileDrop.dropped(urls + $0, folder) }
        } else {
            Task {
                guard let folder = await fileDrop.makePromiseFolder() else {
                    return fileDrop.dropped(urls, nil)
                }
                Self.receive(promises, into: folder) { fileDrop.dropped(urls + $0, folder) }
            }
        }
        return true
    }

    private func endDrag() {
        guard receivesDrag else { return }
        receivesDrag = false
        fileDrop?.hovering(false)
    }

    private func hasFiles(_ sender: any NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.canReadObject(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) || hasPromises(sender)
    }

    private func hasPromises(_ sender: any NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self])
    }

    /// Receives every promised file into `folder`, then hands the ones received to `done` on the
    /// main actor; one that failed is left out, and counted in the log. How many are coming is
    /// known only once each promise is called in (`fileNames` is empty before), so the count is
    /// read after that, and again at each arrival; a promise naming none still counts as one. A
    /// source that writes fewer than it named leaves the drop waiting, never handed on while a
    /// file may still be written; its folder goes at quit.
    private static func receive(
        _ promises: [NSFilePromiseReceiver], into folder: URL, done: @escaping @MainActor ([URL]) -> Void
    ) {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        let collected = PromisesReceived(promises, done: done)
        for promise in promises {
            promise.receivePromisedFiles(atDestination: folder, operationQueue: queue) { url, error in
                Task { @MainActor in collected.add(url, failed: error != nil) }
            }
        }
        collected.calledIn()
    }
}

/// The promised files of one drop as they arrive, handed on once all have.
@MainActor private final class PromisesReceived {
    private static let logger = Logger(subsystem: "io.github.cbyrd01.Glifftop", category: "drop")

    private let promises: [NSFilePromiseReceiver]
    private let done: @MainActor ([URL]) -> Void
    /// Every promise has been called in, and the drop isn't handed on yet.
    private var waiting = false
    private var received: [URL] = []
    private var failed = 0

    init(_ promises: [NSFilePromiseReceiver], done: @escaping @MainActor ([URL]) -> Void) {
        (self.promises, self.done) = (promises, done)
    }

    /// Every promise has been called in: their `fileNames` say how many files are coming.
    func calledIn() {
        waiting = true
        finishIfDone()
    }

    func add(_ url: URL, failed: Bool) {
        if failed { self.failed += 1 } else { received.append(url) }
        finishIfDone()
    }

    private func finishIfDone() {
        let expected = promises.reduce(0) { $0 + max(1, $1.fileNames.count) }
        guard waiting, received.count + failed >= expected else { return }
        waiting = false
        if failed > 0 { Self.logger.error("\(self.failed) promised files weren't received") }
        done(received)
    }
}
