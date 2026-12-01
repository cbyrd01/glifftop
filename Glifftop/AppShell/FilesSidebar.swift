import GliffFiles
import SwiftUI

/// The Files window's sidebar: Home, Downloads, Desktop and Documents (those the host's folders
/// command found), `/`, the last five folders visited that aren't those; then Transfers, the
/// host's batches.
struct FilesSidebar: View {
    @Bindable var model: FilesModel

    var body: some View {
        let locations = locations
        let fixed = Set(locations.map(\.path))
        let recentShown = model.history.recent.filter { !fixed.contains($0) }
        List(selection: $model.place) {
            Section("Locations") {
                ForEach(locations, id: \.path) { location in
                    Label(location.title, systemImage: location.symbol)
                        .tag(FilesPlace.folder(location.path))
                }
            }
            if !recentShown.isEmpty {
                Section("Recent") {
                    ForEach(recentShown, id: \.self) { path in
                        Label(path.shownName, systemImage: "folder")
                            .tag(FilesPlace.folder(path))
                    }
                }
            }
            Section {
                Label("Transfers", systemImage: "arrow.up.arrow.down")
                    .tag(FilesPlace.transfers)
            }
        }
        .navigationSplitViewColumnWidth(min: 160, ideal: 180)
    }

    private struct Location {
        let title: String
        let symbol: String
        let path: RemotePath
    }

    private var locations: [Location] {
        guard let folders = model.folders else {
            return [Location(title: "/", symbol: "externaldrive", path: .root)]
        }
        let found: [Location?] = [
            Location(title: "Home", symbol: "house", path: folders.home),
            Location(title: "Downloads", symbol: "arrow.down.circle", path: folders.downloads),
            folders.desktop.map { Location(title: "Desktop", symbol: "menubar.dock.rectangle", path: $0) },
            folders.documents.map { Location(title: "Documents", symbol: "doc", path: $0) },
            Location(title: "/", symbol: "externaldrive", path: .root),
        ]
        // The same folder twice (a Downloads that is the home folder) shows once.
        var seen: Set<RemotePath> = []
        return found.compactMap(\.self).filter { seen.insert($0.path).inserted }
    }
}
