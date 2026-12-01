import GliffFiles
import GliffTransport
import SwiftUI
import UniformTypeIdentifiers

/// A host's Files window, "Files on omarchy", one per host: the sidebar, and the folder shown
/// or the host's Transfers list. Its toolbar: Back and Forward, the path menu, New Folder,
/// Upload…, Download and Transfers. Closing it while a transfer to the host runs asks first.
struct FilesWindow: View {
    let request: FilesWindowRequest
    @State private var model: FilesModel

    init(request: FilesWindowRequest) {
        self.request = request
        _model = State(initialValue: FilesModel(host: request.host))
    }

    var body: some View {
        NavigationSplitView {
            FilesSidebar(model: model)
        } detail: {
            detail
        }
        .frame(minWidth: 640, minHeight: 360)
        .navigationTitle("Files on \(request.host)")
        .toolbar { FilesWindowToolbar(model: model) }
        .focusedSceneValue(\.filesWindow, model)
        .onAppear { model.open() }
        .onChange(of: AppFiles.shared.showsTransfers.contains(request.host), initial: true) { _, asked in
            guard asked else { return }
            model.place = .transfers
            AppFiles.shared.showsTransfers.remove(request.host)
        }
        .onDisappear { model.close() }
        .sheet(item: $model.clash) { NameClashSheet(question: $0) }
        .alert(Text(model.actionFailure ?? ""), item: $model.actionFailure) { _ in
            Button("OK") {}
        }
        .signInSheet(model.signIn, shown: model.clash == nil)
        .background {
            AttentionTracker(question: model.signIn.current?.id) { [signIn = model.signIn] in
                signIn.windowReady = $0
            }
        }
        .background {
            WindowCloseGuard(question: { model.closeQuestion }, stop: { await model.stopTransfers() })
        }
    }

    @ViewBuilder private var detail: some View {
        if model.place == .transfers {
            TransfersList(host: request.host, files: model)
        } else {
            FilesTable(model: model)
                .opacity(model.failure?.isLinkLost == true ? 0.4 : 1)
                .disabled(model.failure != nil)
                .overlay { failureView }
                .safeAreaInset(edge: .bottom) {
                    if let note = model.listingNote {
                        Text(note).font(.callout).foregroundStyle(.secondary).padding(8)
                    }
                }
        }
    }

    @ViewBuilder private var failureView: some View {
        if let failure = model.failure {
            VStack(spacing: 12) {
                Text(failure.message(host: request.host)).multilineTextAlignment(.center)
                if failure.isLinkLost {
                    Button("Reconnect") { model.reconnect() }
                }
            }
            .padding(24)
        } else if model.folder == nil || (model.isLoading && model.rows.isEmpty) {
            ProgressView()
        }
    }
}

/// The Files window's toolbar.
private struct FilesWindowToolbar: ToolbarContent {
    let model: FilesModel

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button("Back", systemImage: "chevron.left") { model.goBack() }
                .keyboardShortcut("[")
                .disabled(model.history.back.isEmpty)
            Button("Forward", systemImage: "chevron.right") { model.goForward() }
                .keyboardShortcut("]")
                .disabled(model.history.forward.isEmpty)
            Button("Enclosing Folder", systemImage: "arrow.up") { model.goUp() }
                .keyboardShortcut(.upArrow)
                .disabled(model.folder?.components.isEmpty != false)
            Menu {
                ForEach((model.folder?.ancestors ?? []).reversed(), id: \.self) { path in
                    Button(path.shownName) { model.go(to: path) }
                }
            } label: {
                Label(model.folder?.shownName ?? "Files", systemImage: "folder")
            }
            .disabled(model.folder == nil)
        }
        ToolbarItemGroup {
            Button("New Folder", systemImage: "folder.badge.plus") { model.newFolder() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!model.showsFolder)
            UploadButton(model: model)
            Button("Download", systemImage: "arrow.down.circle") { model.download() }
                .disabled(!model.showsFolder || model.downloadable().isEmpty)
            Button("Transfers", systemImage: "arrow.up.arrow.down") { model.place = .transfers }
        }
    }
}

/// Upload…: an open panel for files and folders, uploaded into the folder shown.
private struct UploadButton: View {
    let model: FilesModel
    @State private var choosing = false

    var body: some View {
        Button("Upload…", systemImage: "arrow.up.circle") { choosing = true }
            .disabled(!model.showsFolder)
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.item], allowsMultipleSelection: true)
        {
            if case .success(let urls) = $0 { model.upload(urls) }
        }
    }
}

extension FocusedValues {
    /// The key Files window's model, for View ▸ Show Hidden Files.
    @Entry var filesWindow: FilesModel?
}
