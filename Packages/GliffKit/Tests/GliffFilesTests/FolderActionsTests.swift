#if os(macOS)
    import Foundation
    import GliffSFTP
    import GliffTransport
    import Testing

    @testable import GliffFiles

    /// The Files window's New Folder and Rename, against the system's own `sftp-server`.
    @Suite struct FolderActionsTests {
        let folder: TemporaryFolder

        init() throws { folder = try TemporaryFolder() }

        var path: RemotePath {
            RemotePath(absolute: Array(folder.url.path(percentEncoded: false).utf8)) ?? .root
        }

        func isFolder(_ name: String) -> Bool {
            TemporaryFolder.status(folder.url.appending(path: name)).st_mode & S_IFMT == S_IFDIR
        }

        @Test func newFoldersCountUpPastTakenNames() async throws {
            defer { folder.remove() }
            try folder.file("untitled folder 2", "a file")
            let made = try await onSystemSFTPServer { session in
                [
                    try await FolderActions.newFolder(in: path, on: session),
                    try await FolderActions.newFolder(in: path, on: session),
                ]
            }
            #expect(made.map(\.shownName) == ["untitled folder", "untitled folder 3"])
            #expect(isFolder("untitled folder") && isFolder("untitled folder 3"))
        }

        @Test func aRenameMovesTheItem() async throws {
            defer { folder.remove() }
            try folder.file("draft.txt", "text")
            let renamed = try await onSystemSFTPServer { session in
                try await FolderActions.rename(
                    path.appending(RemoteName(uploading: "draft.txt")!), to: "final.txt", on: session)
            }
            #expect(renamed.shownName == "final.txt")
            #expect(try LocalFiles.names(in: folder.url) == ["final.txt"])
        }

        /// A taken name, even a link that leads nowhere, is never replaced.
        @Test func aRenameOntoATakenNameIsRefused() async throws {
            defer { folder.remove() }
            try folder.file("draft.txt", "text")
            try folder.file("final.txt", "keep")
            try FileManager.default.createDirectory(
                at: folder.url.appending(path: "photos"), withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(
                atPath: folder.url.appending(path: "gone").path(percentEncoded: false),
                withDestinationPath: "nowhere")
            try await onSystemSFTPServer { session in
                await #expect(throws: FilesError.nameTaken) {
                    try await FolderActions.rename(
                        path.appending(RemoteName(uploading: "draft.txt")!), to: "final.txt", on: session)
                }
                await #expect(throws: FilesError.nameTaken) {
                    try await FolderActions.rename(
                        path.appending(RemoteName(uploading: "photos")!), to: "gone", on: session)
                }
            }
            #expect(
                try String(contentsOf: folder.url.appending(path: "final.txt"), encoding: .utf8) == "keep")
            #expect(isFolder("photos"))
            #expect(
                FilesError.nameTaken.message(host: "omarchy")
                    == "An item with that name already exists on omarchy.")
        }

        @Test func aNameTheHostCantTakeIsRefused() async throws {
            defer { folder.remove() }
            try folder.file("draft.txt", "text")
            try await onSystemSFTPServer { session in
                await #expect(throws: FilesError.badName) {
                    try await FolderActions.rename(
                        path.appending(RemoteName(uploading: "draft.txt")!), to: "a/b", on: session)
                }
            }
            #expect(FilesError.badName.message(host: "omarchy") == "That name can't be used on omarchy.")
        }
    }
#endif
