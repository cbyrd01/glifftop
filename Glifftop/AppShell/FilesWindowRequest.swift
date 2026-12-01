/// What a Files window is opened for: one host, as typed, so opening it again brings that
/// host's window forward.
struct FilesWindowRequest: Codable, Hashable {
    var host: String
}
