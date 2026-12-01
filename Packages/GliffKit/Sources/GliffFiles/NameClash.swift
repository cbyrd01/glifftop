import Foundation

/// Finder's way with a name already taken, and the Mac's sense of when two names are the same.
public enum NameClash {
    static let maxTries = 1_000

    /// The first of `name`, "name 2", "name 3"… that `exists` says is free, the number going
    /// before the last extension (not for a folder or a name whose only dot leads), the stem
    /// cut so the name fits 255 bytes; nil after 1,000 tries. A name already known to be
    /// taken (`nameTaken`) isn't asked about again.
    public static func nextFree<Failure: Error>(
        _ name: String, isFolder: Bool, nameTaken: Bool = false,
        exists: (String) async throws(Failure) -> Bool
    ) async throws(Failure) -> String? {
        if !nameTaken, try await !exists(name) { return name }
        for number in 2...maxTries {
            let candidate = numbered(name, number, isFolder: isFolder)
            if try await !exists(candidate) { return candidate }
        }
        return nil
    }

    /// Where `name`'s stem ends, as Finder sees it: at the last extension's dot, or at the end
    /// for a folder, a name without one, or a name whose only dot leads.
    public static func stemEnd(of name: String, isFolder: Bool) -> String.Index {
        guard !isFolder, let dot = name.lastIndex(of: "."), dot != name.startIndex else {
            return name.endIndex
        }
        return dot
    }

    static func numbered(_ name: String, _ number: Int, isFolder: Bool) -> String {
        var stem = Substring(name)
        var suffix = " \(number)"
        let dot = stemEnd(of: name, isFolder: isFolder)
        if dot != name.endIndex, name[dot...].utf8.count + suffix.utf8.count < 255 {
            stem = name[..<dot]
            suffix += name[dot...]
        }
        while stem.utf8.count + suffix.utf8.count > 255 { stem.removeLast() }
        return stem + suffix
    }

    /// The form under which this Mac's file system takes two names as one: case folded and
    /// canonically decomposed, so `Makefile` and `makefile` collide, as do NFC and NFD forms.
    public static func caseFolded(_ name: String) -> String {
        name.folding(options: .caseInsensitive, locale: nil).decomposedStringWithCanonicalMapping
    }
}
