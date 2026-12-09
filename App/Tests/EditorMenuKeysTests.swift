import AppKit
import BoopstashCore
import SwiftUI
import Testing
@testable import Boopstash

/// The keys the Edit menu shows beside the editor's commands (#350). Which
/// chord a command shows is Core's and tested there; here it is the menu's
/// shortcut made of it, the app's own Edit menu, and what a press of a
/// shown key does.
@MainActor
enum EditorMenuProbe {
    /// A key press for a key a menu shows, on the U.S. layout.
    static let codes: [String: CGKeyCode] = [
        "c": SystemKey.c, "r": SystemKey.r, "l": SystemKey.l, "t": SystemKey.t, "v": SystemKey.v, "f": 3,
        "[": SystemKey.leftBracket, "]": SystemKey.rightBracket, "-": SystemKey.minus, "=": SystemKey.equal,
    ]

    static func event(pressing key: KeyChord) -> NSEvent? {
        guard let code = codes[key.key] else { return nil }
        var flags: CGEventFlags = []
        if key.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if key.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if key.modifiers.contains(.control) { flags.insert(.maskControl) }
        if key.modifiers.contains(.shift) { flags.insert(.maskShift) }
        return SystemKey.event(code, flags)
    }

    /// A menu item's key as AppKit holds it.
    static func appKitKey(_ key: KeyChord?) -> (String, NSEvent.ModifierFlags) {
        guard let key, let shortcut = KeyboardShortcut(menuKey: key) else { return ("", []) }
        var flags: NSEvent.ModifierFlags = []
        if shortcut.modifiers.contains(.command) { flags.insert(.command) }
        if shortcut.modifiers.contains(.option) { flags.insert(.option) }
        if shortcut.modifiers.contains(.control) { flags.insert(.control) }
        if shortcut.modifiers.contains(.shift) { flags.insert(.shift) }
        return (String(shortcut.key.character), flags)
    }

    /// The Edit menu's items for editor commands, by title.
    static var titles: [(title: String, command: EditorCommand)] {
        EditorCommand.allCases.compactMap { command in EditorMenu.item(for: command).map { ($0.title, command) } }
    }

    static func item(_ title: String, in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            if item.title == title { return item }
            if let found = item.submenu.flatMap({ self.item(title, in: $0) }) { return found }
        }
        return nil
    }

    /// What opening a menu does first: SwiftUI brings its items up to date
    /// when the menu says it is about to be shown or searched for a key.
    static func bringUpToDate(_ menu: NSMenu) {
        menu.delegate?.menuNeedsUpdate?(menu)
        for item in menu.items {
            if let submenu = item.submenu { bringUpToDate(submenu) }
        }
    }
}

@MainActor
@Suite struct EditorMenuShortcutTests {
    func shortcut(_ command: EditorCommand, _ keymap: Keymap) -> KeyboardShortcut? {
        keymap.menuKey(for: command).flatMap(KeyboardShortcut.init(menuKey:))
    }

    func expect(_ command: EditorCommand, in keymap: Keymap, shows key: Character, _ modifiers: EventModifiers,
                sourceLocation: SourceLocation = #_sourceLocation) {
        let shortcut = shortcut(command, keymap)
        #expect(shortcut?.key.character == key, "\(command)", sourceLocation: sourceLocation)
        #expect(shortcut?.modifiers == modifiers, "\(command)", sourceLocation: sourceLocation)
    }

    @Test func vsCodesKeys() {
        let keymap = Keymap(preset: .vsCode)
        expect(.cleanUpPastedText, in: keymap, shows: "v", [.control, .command])
        expect(.selectTableCell, in: keymap, shows: "c", [.control, .option])
        expect(.selectTableRow, in: keymap, shows: "r", [.control, .option])
        expect(.selectTableColumn, in: keymap, shows: "l", [.control, .option])
        expect(.selectTable, in: keymap, shows: "t", [.control, .option])
        expect(.fold, in: keymap, shows: "[", [.option, .command])
        expect(.unfold, in: keymap, shows: "]", [.option, .command])
        expect(.foldAll, in: keymap, shows: "[", [.shift, .option, .command])
        expect(.unfoldAll, in: keymap, shows: "]", [.shift, .option, .command])
        expect(.formatDocument, in: keymap, shows: "f", [.shift, .option])
        #expect(shortcut(.formatJSONSortingKeys, keymap) == nil, "no chord: no key")
    }

    @Test func jetBrainsKeys() {
        let keymap = Keymap(preset: .jetBrains)
        expect(.fold, in: keymap, shows: "-", .command)
        expect(.unfold, in: keymap, shows: "=", .command)
        expect(.foldAll, in: keymap, shows: "-", [.shift, .command])
        expect(.unfoldAll, in: keymap, shows: "=", [.shift, .command])
        expect(.formatDocument, in: keymap, shows: "l", [.option, .command])
    }

    @Test func keybindingsJSONChangesAndTakesAwayTheKey() {
        let rebound = Keymap(preset: .vsCode, overrides: [.init(key: "ctrl+cmd+t", command: "selectTable")])
        expect(.selectTable, in: rebound, shows: "t", [.control, .command])
        let removed = Keymap(preset: .vsCode, overrides: [.init(key: "ctrl+cmd+v", command: "-cleanUpPastedText")])
        #expect(shortcut(.cleanUpPastedText, removed) == nil)
    }

    @Test func namedKeysAreTheMenusOwn() {
        let keys: [(String, KeyEquivalent)] = [
            ("left", .leftArrow), ("right", .rightArrow), ("up", .upArrow), ("down", .downArrow), ("home", .home), ("end", .end),
            ("pageup", .pageUp), ("pagedown", .pageDown), ("backspace", .delete), ("delete", .deleteForward), ("tab", .tab),
            ("enter", .return), ("escape", .escape), ("space", .space),
        ]
        #expect(Set(keys.map(\.0)) == KeyChord.namedKeys, "every named key has a menu key")
        for (name, key) in keys {
            #expect(KeyboardShortcut(menuKey: KeyChord(name, .command))?.key == key, "\(name)")
        }
    }

    /// SwiftUI would otherwise move ⌥⌘[ to another key on a layout without
    /// a bracket key; the editor reads the chord as written.
    @Test func theKeyIsNotMovedForTheKeyboardLayout() {
        let shortcut = KeyboardShortcut(menuKey: KeyChord("[", [.option, .command]))
        #expect(shortcut == KeyboardShortcut("[", modifiers: [.option, .command], localization: .custom))
        #expect(shortcut != KeyboardShortcut("[", modifiers: [.option, .command], localization: .automatic))
    }
}

/// The app's own Edit menu, which the test host has: the items carry the
/// keys of the keymap in force, follow a change of preset, and take no key
/// while disabled. The host has no model, so its items are always disabled.
/// Nothing of the user's is written: the keymap expected is built as the app
/// builds it, and the preset is changed in the defaults' argument domain,
/// which is this process's own and never saved.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct EditorMenuTests {
    let edit: NSMenu
    let defaults = UserDefaults.standard

    init() throws {
        edit = try #require(NSApp.mainMenu?.items.first { $0.title == "Edit" }?.submenu)
    }

    /// The keymap the app has in force, built as `BoopstashApp` builds it.
    func keymap(preset: KeymapPreset? = nil) -> Keymap {
        let preset = preset ?? defaults.string(forKey: "keymapPreset").flatMap(KeymapPreset.init(rawValue:)) ?? .vsCode
        let file = KeybindingsFile.load()
        return Keymap(preset: preset, linuxHabits: defaults.bool(forKey: "linuxHabits"), overrides: file.overrides, fileProblems: file.problems)
    }

    /// The titles of the items whose key is not `keymap`'s.
    func itemsNotShowing(_ keymap: Keymap) -> [String] {
        EditorMenuProbe.bringUpToDate(edit)
        return EditorMenuProbe.titles.filter { title, command in
            guard let item = EditorMenuProbe.item(title, in: edit) else { return true }
            let expected = EditorMenuProbe.appKitKey(keymap.menuKey(for: command))
            // Without a key an item's modifiers say nothing.
            return item.keyEquivalent != expected.0 || (!expected.0.isEmpty && item.keyEquivalentModifierMask != expected.1)
        }.map(\.title)
    }

    /// Changes the preset for this process, as Settings ▸ Keyboard does for
    /// the app, and puts the argument domain back as it was. The preset in
    /// force is set last, by name: taking a value away is not noticed.
    func withPreset(_ presets: [KeymapPreset], _ body: (KeymapPreset) async throws -> Void) async throws {
        let before = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        let inForce = keymap()
        let original = defaults.string(forKey: "keymapPreset").flatMap(KeymapPreset.init(rawValue:)) ?? .vsCode
        func set(_ preset: KeymapPreset) {
            var domain = before
            domain["keymapPreset"] = preset.rawValue
            defaults.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
        }
        do {
            for preset in presets {
                set(preset)
                try await body(preset)
            }
        } catch {
            set(original)
            _ = try? await eventually { itemsNotShowing(inForce).isEmpty }
            defaults.setVolatileDomain(before, forName: UserDefaults.argumentDomain)
            throw error
        }
        set(original)
        let back = try await eventually { itemsNotShowing(inForce).isEmpty }
        #expect(back, "the menu is back on the preset it had")
        defaults.setVolatileDomain(before, forName: UserDefaults.argumentDomain)
    }

    @Test func everyEditorCommandHasItsItem() {
        for (title, _) in EditorMenuProbe.titles {
            #expect(EditorMenuProbe.item(title, in: edit) != nil, "\(title)")
        }
        #expect(Set(EditorMenuProbe.titles.map(\.command)) == [
            .formatDocument, .formatJSONSortingKeys, .cleanUpPastedText, .selectTableCell, .selectTableRow, .selectTableColumn,
            .selectTable, .fold, .unfold, .foldAll, .unfoldAll,
        ])
    }

    @Test func theItemsShowTheKeysOfTheKeymapInForce() async throws {
        let expected = keymap()
        let shows = try await eventually { itemsNotShowing(expected).isEmpty }
        #expect(shows, "\(itemsNotShowing(expected))")
    }

    /// The preset changes while the app runs: opened again, the menu shows
    /// the new preset's keys, without a restart.
    @Test func theKeysFollowAChangeOfPreset() async throws {
        // The presets' own keys, when keybindings.json does not change them.
        let untouched = KeybindingsFile.load().overrides.isEmpty
        try await withPreset([.jetBrains, .emacs, .vsCode]) { preset in
            let expected = keymap(preset: preset)
            let follows = try await eventually { itemsNotShowing(expected).isEmpty }
            #expect(follows, "\(preset): \(itemsNotShowing(expected))")
            guard untouched else { return }
            // Found again each time: SwiftUI may make an item anew.
            let foldAll = try #require(EditorMenuProbe.item("Fold All", in: edit))
            let format = try #require(EditorMenuProbe.item("Format Document", in: edit))
            switch preset {
            case .jetBrains:
                #expect(foldAll.keyEquivalent == "-" && foldAll.keyEquivalentModifierMask == [.shift, .command], "⇧⌘-")
                #expect(format.keyEquivalent == "l" && format.keyEquivalentModifierMask == [.option, .command], "⌥⌘L")
            case .emacs:
                #expect(foldAll.keyEquivalent == "[" && foldAll.keyEquivalentModifierMask == [.shift, .option, .command], "⇧⌥⌘[")
                #expect(format.keyEquivalent.isEmpty, "Emacs has no key for Format Document")
            case .vsCode:
                #expect(foldAll.keyEquivalent == "[" && foldAll.keyEquivalentModifierMask == [.shift, .option, .command], "⇧⌥⌘[")
                #expect(format.keyEquivalent == "f" && format.keyEquivalentModifierMask == [.shift, .option], "⇧⌥F")
            }
        }
    }

    /// Without the editor the items are disabled, and a disabled item takes
    /// no key: the press goes on to whatever it went to before. The same
    /// press does match an enabled item with that key, so the menu's "no"
    /// is the disabled item's and not a key that fits nothing.
    @Test(.enabled("the key codes are the U.S. layout's") { await SystemKey.isUSLayout })
    func aDisabledItemTakesNoKey() async throws {
        let main = try #require(NSApp.mainMenu)
        try await withPreset([.vsCode, .jetBrains]) { preset in
            let keymap = keymap(preset: preset)
            let shown = try await eventually { itemsNotShowing(keymap).isEmpty }
            #expect(shown)
            var pressed = 0
            for (title, command) in EditorMenuProbe.titles {
                guard let key = keymap.menuKey(for: command), let event = EditorMenuProbe.event(pressing: key) else { continue }
                let item = try #require(EditorMenuProbe.item(title, in: edit))
                #expect(!item.isEnabled, "\(title): the host has no editor")
                #expect(!main.performKeyEquivalent(with: event), "\(preset) \(title): the disabled item took \(key)")
                // The same key on an enabled item of another menu is taken.
                let twin = Twin()
                let menu = NSMenu()
                menu.autoenablesItems = false
                let enabled = NSMenuItem(title: title, action: #selector(Twin.chosen(_:)), keyEquivalent: item.keyEquivalent)
                enabled.keyEquivalentModifierMask = item.keyEquivalentModifierMask
                enabled.target = twin
                menu.addItem(enabled)
                #expect(menu.performKeyEquivalent(with: event), "\(preset) \(title): \(key) is the key pressed")
                #expect(twin.count == 1)
                pressed += 1
            }
            // The presets' own ten keys, when keybindings.json leaves them.
            if KeybindingsFile.load().overrides.isEmpty { #expect(pressed == 10, "every item with a key was pressed") }
        }
    }

    final class Twin: NSObject {
        var count = 0
        @objc func chosen(_ sender: Any?) { count += 1 }
    }
}

/// A press of a key the menu shows. With the keyboard in the editor the
/// editor takes it, before the menus are asked, and runs the command once;
/// a press that reaches the menu's item runs nothing new.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)), .enabled("the key codes are the U.S. layout's") { await SystemKey.isUSLayout })
struct EditorMenuPressTests {
    typealias Host = BoopTextViewTests.Host

    /// Notes the key presses handed to it, as a field with the keyboard.
    final class Field: NSResponder {
        var presses: [NSEvent] = []
        var onPress: (() -> Void)?
        override func keyDown(with event: NSEvent) {
            presses.append(event)
            onPress?()
        }
    }

    let cleanup = KeyChord("v", [.control, .command])
    let action = #selector(BoopTextView.cleanUpPastedText(_:))

    /// Every key the menu shows is, pressed, the chord of its command: the
    /// editor with the keyboard takes it, so the menu is never asked.
    @Test(arguments: KeymapPreset.allCases)
    func theEditorTakesEveryShownKey(_ preset: KeymapPreset) throws {
        let host = Host("text")
        defer { host.close() }
        host.view.keymap = Keymap(preset: preset)
        var pressed = 0
        for (title, command) in EditorMenuProbe.titles {
            guard let key = host.view.keymap.menuKey(for: command) else { continue }
            let event = try #require(EditorMenuProbe.event(pressing: key), "\(title)")
            let chord = try #require(KeyChord(event: event))
            #expect(chord.menuKey == key, "\(preset) \(title): the press is the key shown")
            #expect(host.view.keymap.command(for: chord) == command, "\(preset) \(title)")
            pressed += 1
        }
        #expect(pressed == (preset == .emacs ? 9 : 10))
    }

    /// Asked as AppKit asks: the window's views first, and the menus only
    /// when no view took the key. The editor takes it, the cleanup runs
    /// once, and one undo takes it back.
    @Test(arguments: KeymapPreset.allCases)
    func withTheKeyboardInTheEditorThePressRunsTheCommandOnce(_ preset: KeymapPreset) async throws {
        let source = "  ┌───┬───┐  \n  │ a │ b │\n  │ c │ d │\n  └───┴───┘\n"
        let host = Host(source)
        defer { host.close() }
        host.view.keymap = Keymap(preset: preset)
        host.view.undoManager?.removeAllActions()
        let event = try #require(EditorMenuProbe.event(pressing: cleanup))
        #expect(host.window.performKeyEquivalent(with: event), "the editor took the key: the menus are not asked")
        #expect(try await eventually { host.view.string == "| a | b |\n| --- | --- |\n| c | d |\n" })
        // A second run would have nothing to clean up and could not be
        // seen in the text; the undo stack has one step for one run.
        try await Task.sleep(for: .milliseconds(200))
        #expect(host.view.undoManager?.undoActionName == "Clean Up Pasted Text")
        host.view.undoManager?.undo()
        #expect(host.view.string == source, "one undo takes it back")
        #expect(host.view.undoManager?.canUndo == false, "and there was only the one step")
    }

    /// ⇧⌥F has neither ⌘ nor ⌃, so it comes as a key press, to the editor.
    @Test func aKeyWithoutCommandOrControlIsTheEditorsKeyPress() async throws {
        let source = #"{"a":[1,2],"bc":3}"#
        let host = Host(source)
        defer { host.close() }
        host.view.load(source, syntax: .language(.json))
        host.view.keymap = Keymap(preset: .vsCode)
        host.view.undoManager?.removeAllActions()
        let key = try #require(host.view.keymap.menuKey(for: .formatDocument))
        #expect(key == KeyChord("f", [.shift, .option]))
        host.view.keyDown(with: try #require(EditorMenuProbe.event(pressing: key)))
        #expect(try await eventually { host.view.string == "{\n  \"a\": [\n    1,\n    2\n  ],\n  \"bc\": 3\n}\n" })
        host.view.undoManager?.undo()
        #expect(host.view.string == source)
        #expect(host.view.undoManager?.canUndo == false)
    }

    // MARK: A press that reaches the menu's item

    @Test func chosenFromTheMenuTheCommandIsSent() throws {
        var sent: [Selector] = []
        let field = Field()
        // No event, a click, and Return on the highlighted item.
        EditorMenu.send(action, shownKey: cleanup, event: nil, responder: field) { sent.append($0) }
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        EditorMenu.send(action, shownKey: cleanup, event: click, responder: field) { sent.append($0) }
        let enter = try #require(SystemKey.event(36, []))
        EditorMenu.send(action, shownKey: cleanup, event: enter, responder: field) { sent.append($0) }
        // An item without a key is always chosen, whatever was last pressed.
        let press = try #require(EditorMenuProbe.event(pressing: cleanup))
        EditorMenu.send(action, shownKey: nil, event: press, responder: field) { sent.append($0) }
        #expect(sent == [action, action, action, action])
        #expect(field.presses.isEmpty)
    }

    /// The find widget's field, a title, the list: whatever has the
    /// keyboard is handed the press, and the command is not run.
    @Test func pressedWithoutTheEditorNothingRunsAndThePressGoesOn() throws {
        var sent: [Selector] = []
        let field = Field()
        let press = try #require(EditorMenuProbe.event(pressing: cleanup))
        EditorMenu.send(action, shownKey: cleanup, event: press, responder: field) { sent.append($0) }
        #expect(sent.isEmpty, "nothing new runs")
        #expect(field.presses.count == 1 && field.presses.first === press, "the press goes where it went before")
        // With nothing holding the keyboard there is nowhere for it to go.
        EditorMenu.send(action, shownKey: cleanup, event: press, responder: nil) { sent.append($0) }
        #expect(sent.isEmpty)
    }

    /// Shown as ⇧⌥⌘[ and arriving as `{`: still the item's own key.
    @Test func aShiftedKeyIsKnownAsTheItemsKey() throws {
        var sent: [Selector] = []
        let field = Field()
        let foldAll = try #require(Keymap(preset: .vsCode).menuKey(for: .foldAll))
        let press = try #require(EditorMenuProbe.event(pressing: foldAll))
        #expect(KeyChord(event: press)?.key == "{")
        EditorMenu.send(#selector(BoopTextView.foldAll(_:)), shownKey: foldAll, event: press, responder: field) { sent.append($0) }
        #expect(sent.isEmpty)
        #expect(field.presses.count == 1)
    }

    /// Were the menu ever asked ahead of the editor, the press is the
    /// menu's and the command still runs once.
    @Test func pressedWithTheEditorHoldingTheKeyboardTheCommandIsSentOnce() throws {
        let host = Host("text")
        defer { host.close() }
        var sent: [Selector] = []
        let press = try #require(EditorMenuProbe.event(pressing: cleanup))
        EditorMenu.send(action, shownKey: cleanup, event: press, responder: host.view) { sent.append($0) }
        #expect(sent == [action])
    }

    @Test func aPressHandedOnThatComesBackToTheMenuStops() throws {
        var sent: [Selector] = []
        let field = Field()
        let press = try #require(EditorMenuProbe.event(pressing: cleanup))
        field.onPress = { [action, cleanup] in
            EditorMenu.send(action, shownKey: cleanup, event: press, responder: field) { sent.append($0) }
        }
        EditorMenu.send(action, shownKey: cleanup, event: press, responder: field) { sent.append($0) }
        #expect(field.presses.count == 1, "handed on once")
        #expect(sent.isEmpty)
        // And the next press is handed on again.
        field.onPress = nil
        EditorMenu.send(action, shownKey: cleanup, event: press, responder: field) { sent.append($0) }
        #expect(field.presses.count == 2)
    }

    /// A key event in `window`, with the characters the layout gives it.
    func press(_ key: KeyChord, in window: NSWindow) throws -> NSEvent {
        let made = try #require(EditorMenuProbe.event(pressing: key))
        return try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: made.modifierFlags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: made.characters ?? "",
            charactersIgnoringModifiers: made.charactersIgnoringModifiers ?? "", isARepeat: false, keyCode: made.keyCode))
    }

    /// In a field of the find widget a shown key is taken before the menus
    /// are asked, by the monitor that takes the find keys, and given to the
    /// field: ⇧⌥F types its character into the query and formats nothing.
    @Test func inTheFindWidgetsFieldAShownKeyIsTheFieldsBeforeTheMenusAreAsked() async throws {
        let source = #"{"a":[1,2],"bc":3}"#
        let host = Host(source)
        defer { host.close() }
        host.view.load(source, syntax: .language(.json))
        host.view.keymap = Keymap(preset: .vsCode)
        host.view.setSelectedRange(NSRange(location: 0, length: 0))
        host.view.find.show(replace: false)
        let panel = try #require(host.view.find.panel)
        #expect(panel.hasFocus)
        #expect(!panel.queryField.stringValue.contains("Ï"))
        let format = try #require(host.view.keymap.menuKey(for: .formatDocument))
        #expect(FindKeys.handles(try press(format, in: host.window)), "taken: the menus do not see it")
        #expect(panel.queryField.stringValue.contains("Ï"), "the field typed what ⇧⌥F types")
        // ⌃⌘V types nothing, and is the field's all the same.
        let typed = panel.queryField.stringValue
        #expect(FindKeys.handles(try press(cleanup, in: host.window)))
        #expect(panel.queryField.stringValue == typed)
        try await Task.sleep(for: .milliseconds(200))
        #expect(host.view.string == source, "nothing ran in the note")
        #expect(host.view.undoManager?.canUndo != true)
    }

    /// With the keyboard in the editor the monitor leaves the same keys
    /// alone: they are the editor's, by its own key handling.
    @Test func inTheEditorTheMonitorLeavesAShownKeyAlone() throws {
        let host = Host("text")
        defer { host.close() }
        host.view.keymap = Keymap(preset: .vsCode)
        #expect(host.window.firstResponder === host.view)
        for (_, command) in EditorMenuProbe.titles {
            guard let key = host.view.keymap.menuKey(for: command) else { continue }
            #expect(!FindKeys.handles(try press(key, in: host.window)), "\(command)")
        }
        #expect(host.view.string == "text")
    }

    /// A chord that runs a command but is not the one its item shows is
    /// no menu key, and one whose command has no item is not ours at all.
    @Test func onlyTheKeyAnItemShowsIsHandedToTheField() {
        let keymap = Keymap(preset: .vsCode, overrides: [.init(key: "ctrl+cmd+t", command: "selectTable")])
        #expect(EditorMenu.shows(KeyChord("t", [.control, .command]), for: .selectTable, in: keymap))
        #expect(!EditorMenu.shows(KeyChord("t", [.control, .option]), for: .selectTable, in: keymap), "it runs the command, but is not shown")
        #expect(EditorMenu.shows(KeyChord("{", [.shift, .option, .command]), for: .foldAll, in: keymap), "as pressed: `{`")
        #expect(!EditorMenu.shows(KeyChord("v", [.shift, .option, .command]), for: .pasteAsMarkdown, in: keymap), "Paste as Markdown is as it was")
        #expect(!EditorMenu.shows(KeyChord("k", [.shift, .command]), for: .deleteLine, in: keymap))
        #expect(!EditorMenu.shows(KeyChord("f", [.shift, .option]), for: .formatJSONSortingKeys, in: keymap))
    }

    /// The same field, were the menu's item reached by its key after all:
    /// it runs nothing.
    @Test func inTheFindWidgetsFieldThePressRunsNothing() async throws {
        let source = "  ┌───┬───┐  \n  │ a │ b │\n  └───┴───┘\n"
        let host = Host(source)
        defer { host.close() }
        host.view.keymap = Keymap(preset: .vsCode)
        host.view.perform(.find)
        #expect(host.view.find.panel?.hasFocus == true)
        let responder = try #require(host.window.firstResponder)
        #expect(!(responder is BoopTextView))
        #expect(BoopTextView.editor(for: responder) === host.view, "the items are enabled here")
        let press = try #require(EditorMenuProbe.event(pressing: cleanup))
        // The editor is not the first responder: it leaves the key alone.
        #expect(!host.view.performKeyEquivalent(with: press))
        var sent: [Selector] = []
        EditorMenu.send(action, shownKey: cleanup, event: press, responder: responder) { sent.append($0) }
        #expect(sent.isEmpty)
        try await Task.sleep(for: .milliseconds(200))
        #expect(host.view.string == source)
    }
}
