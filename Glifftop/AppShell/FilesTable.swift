import GliffFiles
import SwiftUI

/// The folder's items: Name (an icon by kind, a link by its target's), Size, Kind and Date
/// Modified, sortable. Double-click or ⌘↓ opens a folder; Rename edits a name in place. Mac
/// files dropped on a folder row upload there, on the rest of the list into the folder shown;
/// a row dragged out is a file promise. Hidden items show with View ▸ Show Hidden Files.
struct FilesTable: View {
    @Bindable var model: FilesModel
    @AppStorage(AppSettings.showsHiddenFilesKey) private var showsHidden = false

    var body: some View {
        Table(of: FilesRow.self, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("Name", value: \.name, comparator: .localizedStandard) { row in
                FilesNameCell(model: model, row: row, isRenaming: model.renaming == row.id)
            }
            .width(min: 180, ideal: 320)
            TableColumn("Size", value: \.sortSize) { row in
                Text(row.sizeText).foregroundStyle(.secondary).monospacedDigit()
            }
            .width(min: 60, ideal: 80)
            TableColumn("Kind", value: \.kindText) { row in
                Text(row.kindText).foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 120)
            TableColumn("Date Modified", value: \.sortModified) { row in
                Text(row.modified?.formatted(date: .abbreviated, time: .shortened) ?? "--")
                    .foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 160)
        } rows: {
            ForEach(model.shownRows) { row in
                TableRow(row)
                    .draggable(model.drag(row))
                    .dropDestination(for: URL.self) { urls in
                        model.upload(urls, into: row.isFolder ? row.path : nil)
                    }
            }
        }
        .contextMenu(forSelectionType: FilesRow.ID.self) { selected in
            if selected.count == 1, let id = selected.first {
                Button("Rename") { model.renaming = id }
            }
            Button("Download") { model.download(selected) }
                .disabled(model.downloadable(selected).isEmpty)
        } primaryAction: { selected in
            model.selection = selected
            model.openSelected()
        }
        .onKeyPress(.downArrow, phases: .down) { press in
            // An arrow key's event carries the numeric pad and function flags too.
            guard press.modifiers.intersection([.command, .shift, .option, .control]) == .command else {
                return .ignored
            }
            model.openSelected()
            return .handled
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.upload(urls)
            return true
        }
        .overlay {
            if model.shownRows.isEmpty, model.showsFolder, !model.isLoading {
                ContentUnavailableView("No Items", systemImage: "folder")
            }
        }
        .onChange(of: showsHidden, initial: true) { _, shows in model.showsHidden = shows }
    }
}

/// A row's name: its icon, and a field while it is renamed, its stem selected as Finder does.
private struct FilesNameCell: View {
    let model: FilesModel
    let row: FilesRow
    let isRenaming: Bool
    @State private var name = ""
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    var body: some View {
        Label {
            if isRenaming {
                TextField("Name", text: $name, selection: $selection)
                    .focused($focused)
                    .onSubmit { model.rename(row, to: name) }
                    .onExitCommand { model.renaming = nil }
                    .onAppear {
                        name = row.name
                        focused = true
                    }
                    .onChange(of: focused) { _, isFocused in
                        if isFocused {
                            // After the field's own select-all as it takes focus.
                            Task { selection = TextSelection(range: name.startIndex..<stem) }
                        } else if model.renaming == row.id {
                            model.rename(row, to: name)
                        }
                    }
            } else {
                Text(row.name).lineLimit(1).truncationMode(.middle)
            }
        } icon: {
            Image(systemName: row.symbol).foregroundStyle(row.entry.isSpecial ? .secondary : .primary)
        }
    }

    private var stem: String.Index { NameClash.stemEnd(of: name, isFolder: row.isFolder) }
}
