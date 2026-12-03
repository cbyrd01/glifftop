import Foundation
import GliffTransport
import Testing

@testable import GliffMachines

/// The stored list's format: version 1 is a bare list of machines; a later version is an
/// object with its version and the machines. What this build can't read is kept: an entry in
/// the list it stores, a whole list handed to the app to keep aside.
@Suite struct MachineListFormatTests {
    private let day = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func entries(_ data: Data) throws -> [Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [Any])
    }

    @Test func aBareListLoads() throws {
        let machine = Machine(name: "Desk", destination: "omarchy", lastConnected: day)
        let list = MachineList(data: try JSONEncoder().encode([machine]))
        #expect(list.machines == [machine])
        #expect(list.unreadable == nil)
    }

    /// Version 1 is stored as a bare list, which builds from before the version still read.
    @Test func versionOneIsStoredAsABareList() throws {
        #expect(MachineList.version == 1)
        var list = MachineList(data: nil)
        list.connected("omarchy", options: MachineOptions(screen: .virtual), at: day)
        list.save(Machine(name: "Work", destination: "work"))
        #expect(try entries(list.data()).count == 2)
        #expect(MachineList(data: list.data()).unreadable == nil)
    }

    @Test func noDataIsAnEmptyList() {
        let list = MachineList(data: nil)
        #expect(list.machines.isEmpty)
        #expect(list.unreadable == nil)
    }

    /// A newer build's list isn't read, so the app keeps its bytes before storing over them.
    @Test func aNewerVersionIsKeptAside() throws {
        let machine = try JSONEncoder().encode(Machine(name: "Desk", destination: "omarchy"))
        let data =
            Data(#"{"version": \#(MachineList.version + 1), "machines": ["#.utf8) + machine + Data("]}".utf8)
        let list = MachineList(data: data)
        #expect(list.machines.isEmpty)
        #expect(list.unreadable == MachineList.Unreadable(data: data, version: MachineList.version + 1))
    }

    @Test func bytesThatAreNoListAreKeptAside() {
        for text in [#"{}"#, #""machines""#, #"{"version": 1}"#, #"{"version": "1", "machines": []}"#] {
            let data = Data(text.utf8)
            let list = MachineList(data: data)
            #expect(list.machines.isEmpty)
            #expect(list.unreadable?.data == data)
        }
        let bytes = Data([0xff, 0x00])
        #expect(MachineList(data: bytes).unreadable == MachineList.Unreadable(data: bytes, version: nil))
        #expect(MachineList(data: Data(#"{"version": 1}"#.utf8)).unreadable?.version == 1)
    }

    /// An entry no JSON value holds (a number past a double's range) is dropped, and the rest
    /// read.
    @Test func anEntryNoValueHoldsIsDropped() throws {
        let machine = try JSONEncoder().encode(Machine(name: "Desk", destination: "omarchy"))
        let data = Data(#"[{"id": "x", "size": 1e400}, "#.utf8) + machine + Data("]".utf8)
        let list = MachineList(data: data)
        #expect(list.unreadable == nil)
        #expect(list.machines.map(\.destination) == ["omarchy"])
        #expect(try entries(list.data()).count == 1)
    }

    /// Only an object can be a machine of some version: another value is dropped.
    @Test func anEntryThatIsNoObjectIsDropped() throws {
        let machine = try JSONEncoder().encode(Machine(name: "Desk", destination: "omarchy"))
        let data = Data(#"[5, "omarchy", [1], null, "#.utf8) + machine + Data("]".utf8)
        #expect(try entries(MachineList(data: data).data()).count == 1)
    }

    /// The app's copies of unreadable lists: each new one added, the latest kept.
    @Test func copiesKeepEachNewOneAndTheLatest() {
        let copies = (0..<MachineList.Unreadable.copiesKept).map { Data([UInt8($0)]) }
        let first = MachineList.Unreadable(data: copies[0], version: nil)
        #expect(first.kept(in: []) == [copies[0]])
        #expect(first.kept(in: copies) == copies)
        let new = MachineList.Unreadable(data: Data([0xff]), version: 2)
        #expect(new.kept(in: copies) == Array(copies.dropFirst()) + [Data([0xff])])
    }

    /// An entry this build can't read isn't shown, and stays in the list it stores.
    @Test func anUnreadableEntryIsKeptInTheStoredList() throws {
        let broken: [String: Any] = [
            "id": UUID().uuidString, "name": "Later", "shape": [1, 2.5, true, NSNull()],
        ]
        let readable = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(Machine(name: "Desk", destination: "omarchy")))
        let data = try JSONSerialization.data(withJSONObject: [broken, readable])
        var list = MachineList(data: data)
        #expect(list.machines.map(\.destination) == ["omarchy"])
        list.save(Machine(name: "Work", destination: "work"))
        let stored = try #require(try entries(list.data()) as? [[String: Any]])
        #expect(stored.count == 3)
        let kept = try #require(stored.first { $0["name"] as? String == "Later" })
        #expect(NSDictionary(dictionary: kept).isEqual(to: broken))
        let again = MachineList(data: list.data())
        #expect(again == list)
        #expect(again.machines.map(\.destination).sorted() == ["omarchy", "work"])
    }
}
