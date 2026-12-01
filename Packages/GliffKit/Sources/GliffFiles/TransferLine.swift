public import Foundation

/// A batch's one line, as a session window's status bar and the Transfers list show it, with
/// the button beside it.
public struct TransferLine: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case cancel
        case showInFiles
        case tryAgain
    }

    public let text: String
    public let action: Action

    public init(text: String, action: Action) { (self.text, self.action) = (text, action) }
}

extension TransferBatch {
    /// The line for this batch to `host`: queued or running with Cancel, finished with Show in
    /// Files, failed with Try Again; nil once cancelled. Sizes are written in `locale`.
    public func line(host: String, locale: Locale = .current) -> TransferLine? {
        let counts = progress.counts
        let place = place(host: host, into: counts.destination)
        switch counts.state {
        case .queued:
            return TransferLine(text: "Waiting to copy \(items) \(place)", action: .cancel)
        case .running:
            var text = "Copying \(items) \(place)"
            if counts.bytesTotal > 0 {
                let style = ByteCountFormatStyle(style: .file, locale: locale)
                text +=
                    " · \(style.format(Int64(clamping: counts.bytesDone))) of \(style.format(Int64(clamping: counts.bytesTotal)))"
            }
            return TransferLine(text: text, action: .cancel)
        case .finished:
            return TransferLine(text: "\(items) copied \(place)", action: .showInFiles)
        case .failed(let error):
            let text =
                if let name = counts.current, let reason = error.itemReason(host: host) {
                    "Couldn't copy \"\(name)\": \(reason)"
                } else {
                    error.message(host: host)
                }
            return TransferLine(text: text, action: .tryAgain)
        case .cancelled:
            return nil
        }
    }

    /// The top-level items: "3 items", or the one item's name in quotes.
    private var items: String {
        let (count, first): (Int, String?) =
            switch request {
            case .upload(let urls, _, _), .uploadToDownloads(let urls):
                (urls.count, urls.first?.lastPathComponent)
            case .download(let paths, _): (paths.count, paths.first?.shownName)
            }
        return if count == 1, let first { "\"\(first)\"" } else { "\(count) items" }
    }

    /// Where the items go: the folder a try found, else the one the request names.
    private func place(host: String, into found: String?) -> String {
        switch request {
        case .upload(_, let folder, _): "to \(found ?? folder.shownName) on \(host)"
        case .uploadToDownloads: "to \(found ?? "Downloads") on \(host)"
        case .download(_, let folder): "from \(host) to \(found ?? folder.lastPathComponent)"
        }
    }
}

extension FilesError {
    /// The few words after an item's name, for a failure that is that item's; nil for one that
    /// isn't (a lost link, a full disk), which `message(host:)` says alone.
    func itemReason(host: String) -> String? {
        switch self {
        case .permissionDenied, .local(.permissionDenied):
            "permission denied on \(self == .permissionDenied ? host : "this Mac")"
        case .noSuchFile, .local(.noSuchFile):
            "it no longer exists on \(self == .noSuchFile ? host : "this Mac")"
        case .failure: "\(host) refused the request"
        case .changedWhileCopying: "it changed while it was copied"
        default: nil
        }
    }
}
