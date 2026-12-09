import Foundation
import Testing
@testable import BoopstashCore

@Suite struct KeymapTests {
    @Test func homeAndEndStayOnTheLineInEveryPreset() {
        for preset in KeymapPreset.allCases {
            let keymap = Keymap(preset: preset)
            #expect(keymap.command(for: KeyChord("home")) == .moveToLineStart, "\(preset)")
            #expect(keymap.command(for: KeyChord("end")) == .moveToLineEnd, "\(preset)")
        }
    }

    @Test func presetsDifferWhereTheEditorsDo() {
        #expect(Keymap(preset: .vsCode).command(for: KeyChord("k", [.command, .shift])) == .deleteLine)
        #expect(Keymap(preset: .jetBrains).command(for: KeyChord("d", .command)) == .duplicateLineDown)
        #expect(Keymap(preset: .vsCode).command(for: KeyChord("d", .command)) == nil)
        #expect(Keymap(preset: .emacs).command(for: KeyChord("a", .control)) == .moveToLineStart)
        #expect(Keymap(preset: .vsCode).command(for: KeyChord("a", .control)) == nil)
    }

    @Test func vsCodeIsTheDefault() {
        #expect(Keymap().bindings == Keymap(preset: .vsCode).bindings)
    }

    @Test func linuxHabitsLayerOverAnyPreset() {
        let plain = Keymap(preset: .jetBrains)
        let linux = Keymap(preset: .jetBrains, linuxHabits: true)
        #expect(plain.command(for: KeyChord("left", .control)) == nil)
        #expect(linux.command(for: KeyChord("left", .control)) == .moveWordLeft)
        #expect(linux.command(for: KeyChord("d", .command)) == .duplicateLineDown, "preset bindings survive")
    }

    @Test func formatDocumentUsesEachEditorsShortcut() {
        #expect(Keymap(preset: .vsCode).command(for: KeyChord("f", [.option, .shift])) == .formatDocument)
        #expect(Keymap(preset: .jetBrains).command(for: KeyChord("l", [.command, .option])) == .formatDocument)
        #expect(!Keymap(preset: .emacs).bindings.values.contains(.formatDocument), "Emacs has no standard key; the menu has it")
    }

    @Test func pasteAsMarkdownIsEverywhere() {
        for preset in KeymapPreset.allCases {
            #expect(Keymap(preset: preset).command(for: KeyChord("v", [.command, .option, .shift])) == .pasteAsMarkdown)
        }
    }

    @Test func findKeysAreTheMacOSOnesEverywhere() {
        for preset in KeymapPreset.allCases {
            let keymap = Keymap(preset: preset)
            #expect(keymap.command(for: KeyChord("f", .command)) == .find, "\(preset)")
            #expect(keymap.command(for: KeyChord("f", [.command, .option])) == .findAndReplace, "\(preset)")
            #expect(keymap.command(for: KeyChord("g", .command)) == .findNext, "\(preset)")
            #expect(keymap.command(for: KeyChord("g", [.command, .shift])) == .findPrevious, "\(preset)")
            #expect(keymap.command(for: KeyChord("e", .command)) == .useSelectionForFind, "\(preset)")
            #expect(keymap.command(for: KeyChord("c", [.command, .option])) == .toggleMatchCase, "\(preset)")
            #expect(keymap.command(for: KeyChord("enter", [.command, .option])) == .replaceAll, "\(preset)")
        }
        #expect(Keymap(preset: .jetBrains).command(for: KeyChord("r", .command)) == .findAndReplace)
        #expect(Keymap(preset: .vsCode).command(for: KeyChord("r", .command)) == nil)
        #expect(Keymap(preset: .emacs).command(for: KeyChord("s", .control)) == .find)
    }

    // MARK: Keys for BoopStash's own commands (#337)

    static let layerings = KeymapPreset.allCases.flatMap { preset in [false, true].map { (preset, $0) } }

    @Test(arguments: layerings)
    func tableSelectionAndCleanupHaveKeysInEveryPreset(_ preset: KeymapPreset, linuxHabits: Bool) {
        let keymap = Keymap(preset: preset, linuxHabits: linuxHabits)
        #expect(keymap.command(for: KeyChord("c", [.control, .option])) == .selectTableCell)
        #expect(keymap.command(for: KeyChord("r", [.control, .option])) == .selectTableRow)
        #expect(keymap.command(for: KeyChord("l", [.control, .option])) == .selectTableColumn)
        #expect(keymap.command(for: KeyChord("t", [.control, .option])) == .selectTable)
        #expect(keymap.command(for: KeyChord("v", [.control, .command])) == .cleanUpPastedText)
        #expect(!keymap.bindings.values.contains(.toggleDragSelectsCells), "left to keybindings.json")
    }

    @Test(arguments: [KeymapPreset.vsCode, .emacs])
    func foldingKeysAreVSCodesWithFoldAllBesideThem(_ preset: KeymapPreset) {
        let keymap = Keymap(preset: preset)
        #expect(keymap.command(for: KeyChord("[", [.command, .option])) == .fold)
        #expect(keymap.command(for: KeyChord("]", [.command, .option])) == .unfold)
        // ⇧⌥⌘[ and ⇧⌥⌘]: with Shift the key arrives as { and }.
        #expect(keymap.command(for: KeyChord("{", [.command, .option, .shift])) == .foldAll)
        #expect(keymap.command(for: KeyChord("}", [.command, .option, .shift])) == .unfoldAll)
    }

    @Test func jetBrainsKeepsItsOwnFoldingKeys() {
        let keymap = Keymap(preset: .jetBrains)
        #expect(keymap.command(for: KeyChord("-", .command)) == .fold)
        #expect(keymap.command(for: KeyChord("=", .command)) == .unfold)
        // ⇧⌘- and ⇧⌘=: with Shift the keys arrive as _ and + (#341).
        #expect(keymap.command(for: KeyChord("_", [.command, .shift])) == .foldAll)
        #expect(keymap.command(for: KeyChord("+", [.command, .shift])) == .unfoldAll)
        #expect(keymap.command(for: KeyChord("-", [.command, .shift])) == nil, "no key press arrives spelled this way")
        #expect(keymap.command(for: KeyChord("=", [.command, .shift])) == nil)
        #expect(keymap.command(for: KeyChord("{", [.command, .option, .shift])) == nil)
        #expect(keymap.command(for: KeyChord("[", [.command, .option])) == nil)
    }

    /// A preset is the shared table, then its own, then perhaps the Linux
    /// layer, each winning over the one before: a chord in two of them would
    /// be a binding displaced without anyone saying so. (A chord twice in
    /// one table is a dictionary literal with a duplicate key, which traps
    /// as soon as the table is read.)
    @Test func noChordIsBoundTwiceAcrossAPresetsLayers() {
        let own: [(KeymapPreset, [KeyChord: EditorCommand])] = [
            (.vsCode, KeymapPreset.vsCodeOnly), (.jetBrains, KeymapPreset.jetBrainsOnly), (.emacs, KeymapPreset.emacsOnly),
        ]
        for (preset, table) in own {
            let twice = Set(KeymapPreset.shared.keys).intersection(table.keys)
            #expect(twice.isEmpty, "\(preset): \(twice.map(\.description).sorted()) also in the shared table")
            let layered = Set(KeymapPreset.linuxHabits.keys).intersection(Set(KeymapPreset.shared.keys).union(table.keys))
            #expect(layered.isEmpty, "\(preset): \(layered.map(\.description).sorted()) also in the Linux layer")
            #expect(preset.bindings.count == KeymapPreset.shared.count + table.count)
        }
    }

    /// The keys #337 added displaced nothing: every binding the presets had
    /// before it is still there, with and without the Linux layer. JetBrains'
    /// Fold All and Unfold All are spelled as they arrive since #341.
    @Test(arguments: layerings)
    func theBindingsFromBeforeAreAllStillThere(_ preset: KeymapPreset, linuxHabits: Bool) throws {
        let before: [(String, EditorCommand)] = [
            ("cmd+alt+c", .toggleMatchCase), ("cmd+alt+r", .toggleRegex), ("cmd+alt+w", .toggleWholeWord),
            ("cmd+alt+shift+v", .pasteAsMarkdown), ("cmd+alt+f", .findAndReplace), ("cmd+alt+enter", .replaceAll),
        ] + (preset == .vsCode ? [("cmd+alt+[", .fold), ("cmd+alt+]", .unfold), ("cmd+[", .unindentLines), ("cmd+]", .indentLines), ("alt+shift+f", .formatDocument)] : [])
            + (preset == .jetBrains ? [("cmd+alt+l", .formatDocument), ("cmd+shift+_", .foldAll), ("cmd+shift++", .unfoldAll)] : [])
            + (preset == .emacs ? [("ctrl+a", .moveToLineStart), ("ctrl+k", .deleteToLineEnd), ("alt+shift+<", .moveToDocumentStart), ("alt+shift+>", .moveToDocumentEnd)] : [])
            + (linuxHabits ? [("ctrl+left", .moveWordLeft), ("ctrl+right", .moveWordRight), ("ctrl+backspace", .deleteWordBackward)] : [])
        let keymap = Keymap(preset: preset, linuxHabits: linuxHabits)
        for (key, command) in before {
            #expect(keymap.command(for: try #require(KeyChord(parsing: key))) == command, "\(key)")
        }
    }

    @Test func cleanUpPastedTextIsACommandKeybindingsCanNameAndRemove() throws {
        #expect(EditorCommand(rawValue: "cleanUpPastedText") == .cleanUpPastedText)
        let chord = KeyChord("v", [.control, .command])
        let removed = try Keymap.overrides(fromJSON: Data(#"[{"key": "ctrl+cmd+v", "command": "-cleanUpPastedText"}]"#.utf8))
        #expect(removed.problems.isEmpty)
        for preset in KeymapPreset.allCases {
            let keymap = Keymap(preset: preset, overrides: removed.overrides)
            #expect(keymap.command(for: chord) == nil, "\(preset)")
            #expect(keymap.problems.isEmpty)
        }
        let moved = try Keymap.overrides(fromJSON: Data(#"[{"key": "ctrl+shift+v", "command": "cleanUpPastedText"}]"#.utf8))
        let keymap = Keymap(overrides: moved.overrides)
        #expect(keymap.command(for: KeyChord("v", [.control, .shift])) == .cleanUpPastedText)
        #expect(keymap.command(for: chord) == .cleanUpPastedText, "the preset's key stays until it is removed")
        #expect(keymap.problems.isEmpty)
    }

    // MARK: Parsing

    @Test(arguments: [
        ("cmd+shift+k", KeyChord("k", [.command, .shift])),
        ("ctrl+left", KeyChord("left", .control)),
        ("alt+up", KeyChord("up", .option)),
        ("Option+Shift+Down", KeyChord("down", [.option, .shift])),
        ("home", KeyChord("home")),
        ("cmd+[", KeyChord("[", .command)),
        ("cmd++", KeyChord("+", .command)),
    ])
    func parses(_ text: String, _ expected: KeyChord) {
        #expect(KeyChord(parsing: text) == expected)
    }

    @Test(arguments: ["", "cmd+", "hyper+k", "cmd+shift+enterr", "ctrl"])
    func rejects(_ text: String) {
        #expect(KeyChord(parsing: text) == nil)
    }

    @Test func descriptionRoundTrips() {
        let chord = KeyChord("k", [.command, .shift, .option, .control])
        #expect(chord.description == "ctrl+alt+shift+cmd+k")
        #expect(KeyChord(parsing: chord.description) == chord)
    }

    // MARK: Overrides

    @Test func overridesAddReplaceAndRemove() throws {
        let json = """
        // My bindings
        [
          { "key": "cmd+d", "command": "duplicateLineDown" },
          { "key": "alt+up", "command": "moveToDocumentStart" },
          { "key": "cmd+shift+k", "command": "-deleteLine" },
          { "key": "cmd+/", "command": "-deleteLine" },
        ]
        """
        let file = try Keymap.overrides(fromJSON: Data(json.utf8))
        #expect(file.problems.isEmpty)
        let keymap = Keymap(preset: .vsCode, overrides: file.overrides)
        #expect(keymap.command(for: KeyChord("d", .command)) == .duplicateLineDown)
        #expect(keymap.command(for: KeyChord("up", .option)) == .moveToDocumentStart)
        #expect(keymap.command(for: KeyChord("k", [.command, .shift])) == nil)
        // Removing a command from a key it is not bound to leaves that key alone.
        #expect(keymap.command(for: KeyChord("/", .command)) == .toggleComment)
        #expect(keymap.problems.isEmpty)
    }

    @Test func malformedEntriesAreSkippedNotFatal() throws {
        let json = #"[{"key": "cmd+d"}, {"key": "cmd+e", "command": "deleteLine"}, 42, {"key": 1, "command": "x"}]"#
        let file = try Keymap.overrides(fromJSON: Data(json.utf8))
        #expect(file.overrides == [.init(key: "cmd+e", command: "deleteLine")])
        #expect(file.problems == [
            "entry 1: missing or non-text \"command\"",
            "entry 3: not an object",
            "entry 4: missing or non-text \"key\"",
        ])
        let keymap = Keymap(overrides: file.overrides, fileProblems: file.problems)
        #expect(keymap.command(for: KeyChord("e", .command)) == .deleteLine)
        #expect(keymap.problems.count == 3)
    }

    @Test func aFileThatIsNotAnArrayThrows() {
        #expect(throws: (any Error).self) { try Keymap.overrides(fromJSON: Data("{ nope".utf8)) }
    }

    @Test func tabIsLeftToTheTextView() {
        // Tab and Shift-Tab go to NSTextView's insertTab/insertBacktab, which
        // decide between indenting lines and inserting at the caret; binding
        // them would route them through "indent lines" instead.
        for preset in KeymapPreset.allCases {
            #expect(Keymap(preset: preset).command(for: KeyChord("tab")) == nil)
            #expect(Keymap(preset: preset).command(for: KeyChord("tab", .shift)) == nil)
        }
    }

    @Test func badOverridesAreReportedNotFatal() {
        let keymap = Keymap(overrides: [
            .init(key: "hyper+x", command: "deleteLine"),
            .init(key: "cmd+x", command: "launchMissiles"),
            .init(key: "cmd+e", command: "deleteLine"),
        ])
        #expect(keymap.problems.count == 2)
        #expect(keymap.command(for: KeyChord("e", .command)) == .deleteLine)
    }
}
