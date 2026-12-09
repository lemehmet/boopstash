import Foundation
import Testing
@testable import BoopstashCore

/// The key the Edit menu shows beside an editor command (#350): from the
/// command to the chord the keymap in force binds to it, which chord when
/// there are several, and the chord as the keys pressed.
@Suite struct KeymapMenuKeyTests {
    // MARK: Each preset's keys

    @Test func vsCodeShowsItsKeys() {
        let keymap = Keymap(preset: .vsCode)
        #expect(keymap.menuKey(for: .cleanUpPastedText) == KeyChord("v", [.control, .command]))
        #expect(keymap.menuKey(for: .selectTableCell) == KeyChord("c", [.control, .option]))
        #expect(keymap.menuKey(for: .selectTableRow) == KeyChord("r", [.control, .option]))
        #expect(keymap.menuKey(for: .selectTableColumn) == KeyChord("l", [.control, .option]))
        #expect(keymap.menuKey(for: .selectTable) == KeyChord("t", [.control, .option]))
        #expect(keymap.menuKey(for: .fold) == KeyChord("[", [.option, .command]))
        #expect(keymap.menuKey(for: .unfold) == KeyChord("]", [.option, .command]))
        // Bound as `{` and `}`; shown as the keys pressed, with the one Shift.
        #expect(keymap.menuKey(for: .foldAll) == KeyChord("[", [.shift, .option, .command]))
        #expect(keymap.menuKey(for: .unfoldAll) == KeyChord("]", [.shift, .option, .command]))
        #expect(keymap.menuKey(for: .formatDocument) == KeyChord("f", [.shift, .option]))
    }

    @Test func jetBrainsShowsItsKeys() {
        let keymap = Keymap(preset: .jetBrains)
        #expect(keymap.menuKey(for: .fold) == KeyChord("-", .command))
        #expect(keymap.menuKey(for: .unfold) == KeyChord("=", .command))
        // Bound as `_` and `+`.
        #expect(keymap.menuKey(for: .foldAll) == KeyChord("-", [.shift, .command]))
        #expect(keymap.menuKey(for: .unfoldAll) == KeyChord("=", [.shift, .command]))
        #expect(keymap.menuKey(for: .formatDocument) == KeyChord("l", [.option, .command]))
        #expect(keymap.menuKey(for: .cleanUpPastedText) == KeyChord("v", [.control, .command]), "the shared keys are in every preset")
        #expect(keymap.menuKey(for: .selectTable) == KeyChord("t", [.control, .option]))
    }

    @Test func emacsShowsItsKeys() {
        let keymap = Keymap(preset: .emacs)
        #expect(keymap.menuKey(for: .fold) == KeyChord("[", [.option, .command]))
        #expect(keymap.menuKey(for: .foldAll) == KeyChord("[", [.shift, .option, .command]))
        #expect(keymap.menuKey(for: .formatDocument) == nil, "Emacs has no key for it: the item shows none")
        // Control alone is a key a menu can show (⌃S), though here the
        // shared ⌘F is first: one modifier each, and `cmd+f` sorts first.
        #expect(keymap.chords(for: .find) == [KeyChord("f", .command), KeyChord("s", .control)])
        #expect(keymap.chords(for: .find).map(\.menuKey) == [KeyChord("f", .command), KeyChord("s", .control)])
        // ⌥⇧< is bound as `<`: the comma key with Shift.
        #expect(keymap.chords(for: .moveToDocumentStart).map(\.menuKey) == [KeyChord("up", .command), KeyChord(",", [.shift, .option])])
    }

    @Test(arguments: KeymapPreset.allCases)
    func aCommandWithoutAChordShowsNoKey(_ preset: KeymapPreset) {
        let keymap = Keymap(preset: preset)
        #expect(keymap.chords(for: .formatJSONSortingKeys).isEmpty)
        #expect(keymap.menuKey(for: .formatJSONSortingKeys) == nil)
        #expect(keymap.menuKey(for: .toggleDragSelectsCells) == nil)
    }

    /// The Linux habits bind none of the menu's commands, so they change no
    /// key the menu shows; where they give a command a second chord, theirs
    /// is the one shown.
    @Test(arguments: KeymapPreset.allCases)
    func linuxHabitsLayerOverThePreset(_ preset: KeymapPreset) {
        let plain = Keymap(preset: preset), linux = Keymap(preset: preset, linuxHabits: true)
        for command in [EditorCommand.formatDocument, .cleanUpPastedText, .selectTableCell, .fold, .unfold, .foldAll, .unfoldAll] {
            #expect(linux.menuKey(for: command) == plain.menuKey(for: command), "\(preset) \(command)")
        }
        #expect(linux.chords(for: .moveWordLeft).first == KeyChord("left", .control))
        #expect(linux.menuKey(for: .moveWordLeft) == KeyChord("left", .control))
        #expect(plain.chords(for: .moveWordLeft).contains(KeyChord("left", .option)))
        #expect(!plain.chords(for: .moveWordLeft).contains(KeyChord("left", .control)))
    }

    // MARK: keybindings.json

    @Test func anOverrideIsShownBeforeThePresetsKey() {
        let keymap = Keymap(preset: .vsCode, overrides: [.init(key: "ctrl+cmd+t", command: "selectTable")])
        // Both run the command; the menu shows the user's.
        #expect(keymap.chords(for: .selectTable) == [KeyChord("t", [.control, .command]), KeyChord("t", [.control, .option])])
        #expect(keymap.menuKey(for: .selectTable) == KeyChord("t", [.control, .command]))
    }

    @Test func aBindingTakenAwayShowsNoKey() {
        let keymap = Keymap(preset: .vsCode, overrides: [.init(key: "ctrl+cmd+v", command: "-cleanUpPastedText")])
        #expect(keymap.chords(for: .cleanUpPastedText).isEmpty)
        #expect(keymap.menuKey(for: .cleanUpPastedText) == nil)
    }

    @Test func takingTheOverrideAwayShowsThePresetsKeyAgain() {
        let keymap = Keymap(preset: .vsCode, overrides: [
            .init(key: "ctrl+cmd+t", command: "selectTable"),
            .init(key: "ctrl+cmd+t", command: "-selectTable"),
        ])
        #expect(keymap.menuKey(for: .selectTable) == KeyChord("t", [.control, .option]))
    }

    @Test func aKeyGivenToAnotherCommandIsNoLongerShownForTheFirst() {
        // ⌥⌘[ now deletes the line: Fold has no chord left.
        let keymap = Keymap(preset: .vsCode, overrides: [.init(key: "alt+cmd+[", command: "deleteLine")])
        #expect(keymap.menuKey(for: .fold) == nil)
        #expect(keymap.chords(for: .deleteLine).first == KeyChord("[", [.option, .command]), "the user's key, before the preset's ⇧⌘K")
    }

    @Test func ofTwoOverridesTheLaterIsShown() {
        let keymap = Keymap(preset: .vsCode, overrides: [
            .init(key: "cmd+1", command: "fold"),
            .init(key: "ctrl+cmd+2", command: "fold"),
        ])
        #expect(keymap.chords(for: .fold) == [
            KeyChord("2", [.control, .command]), KeyChord("1", .command), KeyChord("[", [.option, .command]),
        ])
        #expect(keymap.menuKey(for: .fold) == KeyChord("2", [.control, .command]))
    }

    @Test func anOverrideOfAChordThePresetAlreadyGaveTheCommandCountsAsTheUsers() {
        // Written again in the file: it is theirs now, and still one chord.
        let keymap = Keymap(preset: .vsCode, overrides: [
            .init(key: "cmd+1", command: "fold"),
            .init(key: "alt+cmd+[", command: "fold"),
        ])
        #expect(keymap.chords(for: .fold) == [KeyChord("[", [.option, .command]), KeyChord("1", .command)])
    }

    /// Within one layer: fewer modifiers first, then by spelling, so the
    /// answer is the same on every run (a dictionary's order is not).
    @Test func severalChordsOfOneLayerAreInAStatedOrder() {
        let emacs = Keymap(preset: .emacs)
        // ⌘← and Home are the shared table's, ⌃A is Emacs's: all the preset.
        #expect(emacs.chords(for: .moveToLineStart) == [KeyChord("home"), KeyChord("left", .command), KeyChord("a", .control)])
        // Home has no ⌘, ⌃ or ⌥, so the menu's key is the next one.
        #expect(emacs.menuKey(for: .moveToLineStart) == KeyChord("left", .command))
        for _ in 0..<20 {
            #expect(Keymap(preset: .emacs).chords(for: .moveToLineStart) == emacs.chords(for: .moveToLineStart))
        }
    }

    @Test func anOverrideAMenuCannotShowLeavesThePresetsKeyShown() {
        // A bare letter is typing; the preset's chord still runs the command.
        let keymap = Keymap(preset: .vsCode, overrides: [.init(key: "shift+tab", command: "fold")])
        #expect(keymap.chords(for: .fold).first == KeyChord("tab", .shift))
        #expect(keymap.menuKey(for: .fold) == KeyChord("[", [.option, .command]))
    }

    // MARK: A chord as the keys pressed

    @Test func aShiftedCharacterIsShownAsItsKeyWithTheOneShift() {
        #expect(KeyChord("{", [.command, .option, .shift]).menuKey == KeyChord("[", [.command, .option, .shift]))
        #expect(KeyChord("}", [.command, .option, .shift]).menuKey == KeyChord("]", [.command, .option, .shift]))
        #expect(KeyChord("_", [.command, .shift]).menuKey == KeyChord("-", [.command, .shift]))
        #expect(KeyChord("+", [.command, .shift]).menuKey == KeyChord("=", [.command, .shift]))
        #expect(KeyChord("<", [.option, .shift]).menuKey == KeyChord(",", [.option, .shift]))
        #expect(KeyChord(">", [.option, .shift]).menuKey == KeyChord(".", [.option, .shift]))
        #expect(KeyChord("!", [.control, .shift]).menuKey == KeyChord("1", [.control, .shift]))
        #expect(KeyChord("?", [.command, .shift]).menuKey == KeyChord("/", [.command, .shift]))
    }

    @Test func everyShiftedCharacterOfTheUSLayoutHasItsKey() {
        let pairs = zip("~!@#$%^&*()_+{}|:\"<>?", "`1234567890-=[]\\;',./")
        for (shifted, key) in pairs {
            #expect(KeyChord(String(shifted), [.command, .shift]).menuKey == KeyChord(String(key), [.command, .shift]), "\(shifted)")
        }
        #expect(KeyChord.shiftedCharacters.count == 21)
    }

    @Test func aLetterOrANamedKeyIsShownAsItIs() {
        #expect(KeyChord("f", [.option, .shift]).menuKey == KeyChord("f", [.option, .shift]))
        #expect(KeyChord("v", [.control, .command]).menuKey == KeyChord("v", [.control, .command]))
        #expect(KeyChord("[", [.command, .option]).menuKey == KeyChord("[", [.command, .option]))
        #expect(KeyChord("left", [.option, .shift]).menuKey == KeyChord("left", [.option, .shift]))
        #expect(KeyChord("enter", [.command, .option]).menuKey == KeyChord("enter", [.command, .option]))
        #expect(KeyChord("k", .control).menuKey == KeyChord("k", .control), "Control alone is a menu key")
    }

    /// With no ⌘, ⌃ or ⌥ a menu key would be a key that types.
    @Test func aChordThatTypesIsNotShown() {
        #expect(KeyChord("a").menuKey == nil)
        #expect(KeyChord("a", .shift).menuKey == nil)
        #expect(KeyChord("tab").menuKey == nil)
        #expect(KeyChord("tab", .shift).menuKey == nil)
        #expect(KeyChord("enter", .shift).menuKey == nil)
        #expect(KeyChord("home").menuKey == nil)
        #expect(KeyChord("{", .shift).menuKey == nil)
    }

    /// No key press arrives as these on the U.S. layout, so the editor
    /// never runs them; a menu showing them would be the only thing that did.
    @Test func aChordNoKeyPressMakesIsNotShown() {
        #expect(KeyChord("{", [.command, .option]).menuKey == nil, "`{` comes with Shift")
        #expect(KeyChord("_", .command).menuKey == nil)
        #expect(KeyChord("[", [.command, .shift]).menuKey == nil, "with Shift the key arrives as `{`")
        #expect(KeyChord("-", [.command, .shift]).menuKey == nil)
        #expect(KeyChord("1", [.command, .shift]).menuKey == nil)
        #expect(Keymap(overrides: [.init(key: "shift+cmd+-", command: "formatJSONSortingKeys")]).menuKey(for: .formatJSONSortingKeys) == nil)
    }

    /// What a menu shows is what a key press arrives as: for every chord
    /// in a preset or the Linux habits, the chord shown names the keys of
    /// one chord only, so no two commands are shown the same key.
    @Test(arguments: KeymapPreset.allCases, [false, true])
    func noTwoCommandsAreShownTheSameKey(_ preset: KeymapPreset, linuxHabits: Bool) {
        let keymap = Keymap(preset: preset, linuxHabits: linuxHabits)
        var shown: [KeyChord: EditorCommand] = [:]
        for command in EditorCommand.allCases {
            guard let key = keymap.menuKey(for: command) else { continue }
            #expect(shown[key] == nil, "\(key) for \(command) and \(String(describing: shown[key]))")
            shown[key] = command
        }
    }
}
