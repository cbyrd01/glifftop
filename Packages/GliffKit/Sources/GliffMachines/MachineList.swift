public import Foundation
internal import GliffMacros

/// The saved machines, in the order the list shows them: favourites, then the most recently
/// connected, then by name. Each destination once (trimmed). Stored as JSON by the app: version
/// 1, this build's, is a bare list of machines, which builds from before the version read too;
/// a later version is an object with its `version` and the machines. An object entry it can't
/// read is kept in the list it stores, unshown; another value is dropped, and a destination
/// stored twice is skipped, so the next store drops it.
public struct MachineList: Equatable, Sendable {
    /// The format's version this build reads and stores.
    public static let version = 1

    /// Stored bytes this list doesn't hold: a later version's list, or bytes that aren't a
    /// list. The app keeps them before it stores over them.
    public struct Unreadable: Equatable, Sendable {
        /// How many copies of such bytes the app keeps.
        public static let copiesKept = 8
        public let data: Data
        /// The version the bytes say they are, if they say one.
        public let version: Int?

        /// The app's `copies` with these bytes added last unless already kept, the latest
        /// `copiesKept` of them.
        public func kept(in copies: [Data]) -> [Data] {
            copies.contains(data) ? copies : (copies + [data]).suffix(Self.copiesKept)
        }
    }

    public private(set) var machines: [Machine] = []
    /// Set when the stored bytes weren't read; the list is then empty.
    public private(set) var unreadable: Unreadable?
    /// The stored object entries that aren't machines this build reads, stored again.
    private var unread: [JSONValue] = []

    /// The list stored as `data`: none if nil, and none (`unreadable`) if it can't be read.
    public init(data: Data?) {
        guard let data else { return }
        let decoder = JSONDecoder()
        guard let entries = try? decoder.decode([StoredEntry].self, from: data) else {
            unreadable = Unreadable(
                data: data, version: try? decoder.decode(StoredVersion.self, from: data).version)
            return
        }
        for entry in entries {
            switch entry {
            case .machine(let machine) where self.machine(for: machine.destination) == nil:
                machines.append(Self.trimming(machine))
            case .machine, .dropped: break
            case .unread(let value): unread.append(value)
            }
        }
        sort()
    }

    /// The list to store: version 1's bare list, the machines and then the object entries this
    /// build didn't read.
    public func data() -> Data {
        let entries = machines.map(StoredEntry.machine) + unread.map(StoredEntry.unread)
        // Encoding plain values can't fail.
        return (try? JSONEncoder().encode(entries)) ?? Data("[]".utf8)
    }

    /// The machine with this destination, ignoring surrounding white space.
    public func machine(for destination: String) -> Machine? {
        let destination = Self.trimmed(destination)
        return machines.first { $0.destination == destination }
    }

    /// A connection to `destination` streamed: its machine, added (named for its destination)
    /// or found, now has these options and this date.
    @discardableResult public mutating func connected(
        _ destination: String, options: MachineOptions, at date: Date
    ) -> Machine {
        let destination = Self.trimmed(destination)
        var machine = machine(for: destination) ?? Machine(name: destination, destination: destination)
        machine.options = options
        machine.lastConnected = date
        save(machine)
        return machine
    }

    /// Adds the machine, or replaces the one with its id; its destination trimmed. Another
    /// machine with that destination is removed, so each destination is kept once, and its
    /// macros follow this machine's (`macrosAfterSave`). The macros kept are the first that
    /// fit, as a read keeps them: the sheet validates `macrosAfterSave` first.
    public mutating func save(_ machine: Machine) {
        var machine = Self.trimming(machine)
        machine.macros = Machine.fitting(macrosAfterSave(machine))
        machines.removeAll { $0.destination == machine.destination && $0.id != machine.id }
        if let index = machines.firstIndex(where: { $0.id == machine.id }) {
            machines[index] = machine
        } else {
            machines.append(machine)
        }
        sort()
    }

    /// The machine sheet saved `machine`, a copy taken when it opened: what the sheet doesn't
    /// show (the favourite, the last connection, the macros' approvals) stays as stored. A
    /// macro keeps its stored approval only while its script (byte for byte) and moment do,
    /// and `save` drops it when the destination changes.
    public mutating func saveEdit(_ machine: Machine) {
        var edited = machine
        let stored = machines.first { $0.id == machine.id }
        if let stored {
            (edited.isFavorite, edited.lastConnected) = (stored.isFavorite, stored.lastConnected)
        }
        for index in edited.macros.indices {
            let macro = edited.macros[index]
            let old = stored?.macros.first { $0.id == macro.id }
            edited.macros[index].approval = old.flatMap {
                $0.moment == macro.moment && $0.hasScript(macro.script) ? $0.approval : nil
            }
        }
        save(edited)
    }

    public mutating func remove(id: UUID) {
        machines.removeAll { $0.id == id }
    }

    private mutating func sort() {
        machines.sort { a, b in
            if a.isFavorite != b.isFavorite { return a.isFavorite }
            if a.lastConnected != b.lastConnected {
                return (a.lastConnected ?? .distantPast) > (b.lastConnected ?? .distantPast)
            }
            let byName = a.name.localizedStandardCompare(b.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return a.id.uuidString < b.id.uuidString
        }
    }

    private static func trimming(_ machine: Machine) -> Machine {
        var machine = machine
        machine.destination = trimmed(machine.destination)
        return machine
    }

    static func trimmed(_ destination: String) -> String {
        destination.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
