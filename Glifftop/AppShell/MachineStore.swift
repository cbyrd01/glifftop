import Foundation
import GliffMachines
import GliffMacros
import Observation

/// The saved machines, kept in `UserDefaults` (key `machines`) as GliffMachines' JSON and
/// written back after each change. Nothing about them is logged.
@Observable final class MachineStore {
    static let key = "machines"
    /// The app's machines, which every window shows and keeps.
    static let shared = MachineStore()

    private(set) var list: MachineList
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        list = MachineList(data: defaults.data(forKey: Self.key))
    }

    /// A session to `destination` streamed with `options`: its machine, added or updated.
    @discardableResult func connected(_ destination: String, options: MachineOptions) -> Machine {
        change { $0.connected(destination, options: options, at: .now) }
    }

    /// The saved machine with `id`, if it's still kept.
    func machine(id: UUID) -> Machine? {
        list.machines.first { $0.id == id }
    }

    func save(_ machine: Machine) {
        change { $0.save(machine) }
    }

    /// The machine sheet saved `machine` (`MachineList.saveEdit`).
    func saveEdit(_ machine: Machine) {
        change { $0.saveEdit(machine) }
    }

    func remove(id: UUID) {
        change { $0.remove(id: id) }
    }

    /// Always Run: `shown`'s approval, kept while its text and moment are the stored ones
    /// (`MachineList.approve`).
    func approve(_ shown: Macro, destination: String, machineID: UUID) {
        change { $0.approve(shown, destination: destination, of: machineID, sealer: MacroEnvironment.sealer) }
    }

    /// Applies `edit` and stores the list. A machine it drops, removed or replaced by a save to
    /// its destination, goes with its macro log.
    @discardableResult private func change<Result>(_ edit: (inout MachineList) -> Result) -> Result {
        let before = Set(list.machines.map(\.id))
        let result = edit(&list)
        store()
        for id in before.subtracting(list.machines.map(\.id)) { MacroEnvironment.logs.clear(machineID: id) }
        return result
    }

    private func store() {
        defaults.set(list.data(), forKey: Self.key)
    }
}
