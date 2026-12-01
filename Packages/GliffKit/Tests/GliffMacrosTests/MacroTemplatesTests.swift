import Foundation
import Testing

@testable import GliffMacros

/// The built-in templates (spec 8).
@Suite struct MacroTemplatesTests {
    @Test func theTemplatesAreBlankHyprlandBasicsAndOmarchyLayout() {
        #expect(MacroTemplates.all.map(\.name) == ["Blank", "Hyprland Basics", "Omarchy Layout"])
        #expect(MacroTemplates.all.allSatisfy { $0.moment == .ready && $0.runs == .everyConnect })
        #expect(MacroTemplates.all.allSatisfy { !$0.help.isEmpty && !$0.help.contains("\n") })
    }

    @Test(arguments: MacroTemplates.all)
    func templatesPassMacroText(template: MacroTemplate) {
        #expect(MacroText.allows(template.script))
        #expect(template.macro().canRun)
        #expect(template.script.hasSuffix("\n"))
    }

    @Test(arguments: MacroTemplates.all)
    func templatesAreASCII(template: MacroTemplate) {
        #expect(template.script.unicodeScalars.allSatisfy { $0.isASCII })
        #expect(template.help.unicodeScalars.allSatisfy { $0.isASCII })
    }

    @Test(arguments: MacroTemplates.all)
    func templatesUseLuaDispatchersOnly(template: MacroTemplate) {
        let legacy = [
            "workspace", "exec", "focusmonitor", "focuswindow", "layoutmsg", "movetoworkspace", "closewindow",
        ]
        for word in legacy {
            #expect(!template.script.contains("dispatch \(word)"))
        }
    }

    @Test(arguments: MacroTemplates.all)
    func templatesNameNoHost(template: MacroTemplate) {
        for host in ["odyssey", "omarchy.", "192.0.2.", "ssh ", "person@"] {
            #expect(!template.script.contains(host))
        }
    }

    @Test(arguments: MacroTemplates.all)
    func templatesParseUnderSh(template: MacroTemplate) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-n"]
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: Data(template.script.utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    /// Omarchy Layout waits up to 15 s for each of its three windows: its limit covers them.
    @Test func omarchyLayoutsLimitCoversItsWaits() {
        #expect(MacroTemplates.omarchyLayout.macro().timeLimit >= 60)
    }

    @Test func aTemplatesMacroIsANewCopy() {
        let template = MacroTemplates.omarchyLayout
        let first = template.macro()
        let second = template.macro()
        #expect(first.id != second.id)
        #expect(first.name == "Omarchy Layout" && first.hasScript(template.script))
        #expect(first.approval == nil && first.isEnabled)
    }
}
