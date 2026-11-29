import Testing

@testable import GliffFiles

@Suite struct FolderHistoryTests {
    func path(_ text: String) -> RemotePath { RemotePath(absolute: Array(text.utf8))! }

    /// Back and Forward as a browser keeps them: going somewhere new clears Forward, and going
    /// to the folder shown changes neither.
    @Test func backAndForwardFollowTheWay() {
        var history = FolderHistory()
        history.go(to: path("/a"))
        history.go(to: path("/b"))
        history.go(to: path("/c"))
        #expect(history.goBack() == path("/b"))
        #expect(history.goBack() == path("/a"))
        #expect(history.goBack() == nil)
        #expect(history.current == path("/a"))
        #expect(history.goForward() == path("/b"))
        history.go(to: path("/d"))
        #expect(history.forward.isEmpty)
        #expect(history.back == [path("/a"), path("/b")])
        history.go(to: path("/d"))
        #expect(history.back == [path("/a"), path("/b")])
    }

    /// Up goes to the enclosing folder, through the history, and nowhere from `/`.
    @Test func upGoesToTheEnclosingFolder() {
        var history = FolderHistory()
        history.go(to: path("/home/person"))
        #expect(history.goUp() == path("/home"))
        #expect(history.back == [path("/home/person")])
        history.go(to: .root)
        #expect(history.goUp() == nil)
    }

    /// The last five folders shown, newest first, each once.
    @Test func recentKeepsTheLastFive() {
        var history = FolderHistory()
        for name in ["/1", "/2", "/3", "/4", "/5", "/6", "/3"] { history.go(to: path(name)) }
        #expect(history.recent == ["/3", "/6", "/5", "/4", "/2"].map(path))
    }
}
