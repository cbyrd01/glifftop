import Foundation
import GliffFiles
import GliffSFTP
import GliffTransport
import Observation
import SwiftUI

/// Where a Files window is: a host folder, or the host's Transfers list.
enum FilesPlace: Hashable {
    case folder(RemotePath)
    case transfers
}

/// One Files window's browsing of its host: a user of the host's `HostFiles` while open, asking
/// its sign-in questions in this window; the folder shown with its history (`FolderHistory`),
/// the listing, selection and sort. A lost link dims the list with Reconnect, which opens a new
/// session (and may ask again); any other failure is one sentence.
@Observable final class FilesModel {
    let host: String
    let signIn = SignInPrompter()

    /// The host's folders, read as its session opened.
    private(set) var folders: HostFolders?
    var place: FilesPlace? {
        didSet {
            if case .folder(let path) = place, path != folder { go(to: path) }
        }
    }
    private(set) var history = FolderHistory()
    /// The listing's rows, in its order.
    private(set) var rows: [FilesRow] = [] {
        didSet { sortRows() }
    }
    /// The rows the table shows: hidden ones only with Show Hidden Files, in the table's order.
    private(set) var shownRows: [FilesRow] = []
    /// What the listing left out (`RemoteListing.note`).
    private(set) var listingNote: String?
    private(set) var isLoading = false
    /// Shown in place of the list; a lost link (`isLinkLost`) dims it with Reconnect.
    private(set) var failure: FilesError?
    /// The last action's failure, shown as an alert.
    var actionFailure: String?

    var selection: Set<FilesRow.ID> = []
    var sortOrder = [KeyPathComparator(\FilesRow.name, comparator: .localizedStandard)] {
        didSet { sortRows() }
    }
    /// Show Hidden Files, as the View menu sets it; hiding them unselects them.
    var showsHidden = false {
        didSet {
            guard showsHidden != oldValue else { return }
            sortRows()
            if !showsHidden { selection = selection.filter { !$0.isHidden } }
        }
    }
    /// The row whose name is being edited.
    var renaming: FilesRow.ID?
    /// The upload's name clash this window asks about; the others wait their turn.
    var clash: ClashQuestion?
    /// The folder `rows` were listed from; observed, since the toolbar's state reads it.
    private var listed: RemotePath?

    /// The host's files, looked up when first used: SwiftUI may build a model it never shows.
    @ObservationIgnored private(set) lazy var files: HostFiles? = target.map(
        AppFiles.shared.registry.files(for:))
    @ObservationIgnored private let target: SSHTarget?
    @ObservationIgnored var user: FilesUser?
    /// Each opening's number: a join still on its way from an earlier one leaves at once.
    @ObservationIgnored private var opening = 0
    @ObservationIgnored var waitingClashes: [ClashQuestion] = []
    @ObservationIgnored private var rowIndex: [FilesRow.ID: Int] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var endPortsHold: (() -> Void)?

    init(host: String) {
        self.host = host
        target = try? SSHTarget(host)
    }

    /// Between `open()` and `close()`: only then are questions asked in this window.
    @ObservationIgnored private(set) var isOpen = false

    /// The folder shown, or last shown while Transfers is.
    var folder: RemotePath? { history.current }

    /// The window opened: joins the host's users, holds its ports as a window to the host does,
    /// and shows the home folder.
    func open() {
        guard let files, let target, !isOpen else { return }
        isOpen = true
        opening += 1
        let mine = opening
        endPortsHold = AppPorts.shared.filesHold(target)
        let asker = signIn.queue
        Task {
            let user = await files.join(asker: asker)
            guard opening == mine else { return await files.leave(user) }
            self.user = user
            await start()
        }
    }

    /// The window closed: its questions are answered Stop, and it leaves the users (the last
    /// one out closes the channel).
    func close() {
        opening += 1
        loading?.cancel()
        isOpen = false
        endPortsHold?()
        endPortsHold = nil
        stopAsking()
        guard let user, let files else { return }
        self.user = nil
        Task { await files.leave(user) }
    }

    /// Opens a session and shows the home folder (as the host's folders command found it).
    private func start() async {
        do throws(FilesError) {
            guard let files, let user else { throw .cancelled }
            _ = try await files.session(for: user)
            folders = await files.folders
            if let home = folders?.home {
                go(to: home, keepingPlace: true)
            } else {
                let path = try await files.rerunning(for: user) { session async throws(FilesError) in
                    try await session.realpath(Array(".".utf8))
                }
                go(to: RemotePath(absolute: path) ?? .root, keepingPlace: true)
            }
        } catch {
            fail(error)
        }
    }

    /// `body` on the host's session, never run twice: a change of the connection setting
    /// closes no session under it.
    func once<T: Sendable>(_ body: @Sendable (SFTPSession) async throws(FilesError) -> T)
        async throws(FilesError)
        -> T
    {
        guard let files, let user else { throw .cancelled }
        return try await files.once(for: user, body)
    }

    // MARK: Moving around

    /// Shows `path`; the first folder shown `keepingPlace` leaves Transfers in front if it is.
    func go(to path: RemotePath, keepingPlace: Bool = false) {
        history.go(to: path)
        shown(keepingPlace: keepingPlace)
    }

    func goBack() { if history.goBack() != nil { shown() } }

    func goForward() { if history.goForward() != nil { shown() } }

    func goUp() { if history.goUp() != nil { shown() } }

    /// Opens the selected folder (one folder selected).
    func openSelected() {
        guard selection.count == 1, let row = selected().first, row.isFolder else { return }
        go(to: row.path)
    }

    /// The history moved: the sidebar follows, another folder's rows and rename go, and the
    /// folder is listed.
    private func shown(keepingPlace: Bool = false) {
        guard let folder else { return }
        if place != .folder(folder), !(keepingPlace && place == .transfers) { place = .folder(folder) }
        renaming = nil
        if folder != listed {
            (rows, rowIndex, selection, listingNote, listed) = ([], [:], [], nil, nil)
        }
        reload()
    }

    /// Lists the folder shown again, then looks up its links.
    func reload(selecting name: RemoteName? = nil) {
        guard let folder else { return }
        loading?.cancel()
        isLoading = true
        loading = Task {
            defer { if !Task.isCancelled { isLoading = false } }
            do throws(FilesError) {
                guard let files, let user else { throw .cancelled }
                // Each request reruns on a new session when a change of the connection setting
                // closed its own under it.
                let listing = try await files.rerunning(for: user) { session async throws(FilesError) in
                    try await RemoteListing.read(folder, on: session)
                }
                guard !Task.isCancelled else { return }
                apply(listing, selecting: name)
                guard listing.entries.contains(where: { $0.kind == .link }) else { return }
                let looked = try await files.rerunning(for: user) { session async throws(FilesError) in
                    var looked = listing
                    try await looked.lookUpLinks(on: session)
                    return looked
                }
                guard !Task.isCancelled else { return }
                apply(looked, selecting: nil)
            } catch .cancelled {
            } catch {
                guard !Task.isCancelled else { return }
                fail(error)
            }
        }
    }

    private func apply(_ listing: RemoteListing, selecting name: RemoteName?) {
        failure = nil
        listed = listing.folder
        rows = listing.entries.map { FilesRow(entry: $0, path: listing.folder.appending($0.name)) }
        rowIndex = Dictionary(rows.indices.map { (rows[$0].id, $0) }) { first, _ in first }
        selection = name.map { [$0] } ?? selection.filter { rowIndex[$0] != nil }
        listingNote = listing.note
    }

    private func sortRows() {
        let kept = showsHidden ? rows : rows.filter { !$0.entry.name.isHidden }
        shownRows = kept.sorted(using: sortOrder)
    }

    /// Shows `error` in place of the list.
    func fail(_ error: FilesError) {
        guard error != .cancelled else { return }
        failure = error
    }

    /// Opens a new session and lists the folder again (or starts over without one).
    func reconnect() {
        failure = nil
        if folder == nil {
            Task { await start() }
        } else {
            reload()
        }
    }

    /// The rows of `ids` (the selection by default) that the listing still has.
    func selected(_ ids: Set<FilesRow.ID>? = nil) -> [FilesRow] {
        (ids ?? selection).compactMap { rowIndex[$0].map { rows[$0] } }
    }

    /// Whether the folder's actions (New Folder, Upload…, Download) apply: a folder listed and
    /// in front.
    var showsFolder: Bool { place != .transfers && listed != nil && failure == nil }

    /// The rows of `ids` (the selection by default) that can be downloaded.
    func downloadable(_ ids: Set<FilesRow.ID>? = nil) -> [FilesRow] {
        selected(ids).filter(\.entry.canDownload)
    }
}

/// An upload's name clash, asked in the window: "An item named "x" already exists in "y"."
struct ClashQuestion: Identifiable {
    var id = UUID()
    let name: String
    let folder: String
    let canReplace: Bool
    let answer: (ClashAnswer) -> Void
}
