import AppKit
import BoopstashCore
import SwiftUI

extension KeyboardShortcut {
    /// The menu key of a chord as Core says a menu shows it
    /// (`KeyChord.menuKey`): the keys pressed. The key is not moved for
    /// the keyboard layout in use (`.custom`): the editor reads the same
    /// chord by its character, and the menu must show the key that runs it.
    init?(menuKey chord: KeyChord) {
        let key: KeyEquivalent
        switch chord.key {
        case "left": key = .leftArrow
        case "right": key = .rightArrow
        case "up": key = .upArrow
        case "down": key = .downArrow
        case "home": key = .home
        case "end": key = .end
        case "pageup": key = .pageUp
        case "pagedown": key = .pageDown
        case "backspace": key = .delete
        case "delete": key = .deleteForward
        case "tab": key = .tab
        case "enter": key = .return
        case "escape": key = .escape
        case "space": key = .space
        default:
            guard chord.key.count == 1, let character = chord.key.first else { return nil }
            key = KeyEquivalent(character)
        }
        var modifiers: EventModifiers = []
        if chord.modifiers.contains(.command) { modifiers.insert(.command) }
        if chord.modifiers.contains(.option) { modifiers.insert(.option) }
        if chord.modifiers.contains(.control) { modifiers.insert(.control) }
        if chord.modifiers.contains(.shift) { modifiers.insert(.shift) }
        self.init(key, modifiers: modifiers, localization: .custom)
    }
}

/// An Edit menu item for an editor command, showing the chord the keymap in
/// force binds to it (ADR 0003, #350). The menu keeps no keys of its own:
/// the key is `Keymap.menuKey(for:)`, so it follows the preset, the Linux
/// habits and `keybindings.json`, and a command without a chord shows none.
struct EditorCommandButton: View {
    let title: String
    let command: EditorCommand
    let action: Selector
    let keymap: Keymap

    init(_ title: String, _ command: EditorCommand, _ action: Selector, keymap: Keymap) {
        self.title = title
        self.command = command
        self.action = action
        self.keymap = keymap
    }

    var body: some View {
        let key = keymap.menuKey(for: command)
        Button(title) { EditorMenu.send(action, shownKey: key) }
            .keyboardShortcut(key.flatMap(KeyboardShortcut.init(menuKey:)))
    }

    /// The Edit menu's items for editor commands, by title, in the menu's
    /// order. The tests find the real menu's items by these.
    static let titles: [(title: String, command: EditorCommand)] = [
        ("Format Document", .formatDocument), ("Format JSON, Sorting Keys", .formatJSONSortingKeys),
        (BuiltInCommand.cleanUpPastedText.name, .cleanUpPastedText),
        ("Select Cell", .selectTableCell), ("Select Row", .selectTableRow), ("Select Column", .selectTableColumn),
        ("Select Table", .selectTable),
        ("Fold", .fold), ("Unfold", .unfold), ("Fold All", .foldAll), ("Unfold All", .unfoldAll),
    ]
}

/// What an editor command's menu item does when chosen.
///
/// The key beside the item is there to be read. With the keyboard in the
/// editor a press never gets as far as the menu: the editor is offered it
/// first and runs the command itself, once, as it did before the menu
/// showed anything. So a press that does reach the menu found no editor to
/// take it, and the menu must not make it do something new: it hands the
/// press on to whatever has the keyboard, as a key press, which is where it
/// went before. The one place that happens is the find widget's fields,
/// where the items are enabled (the widget is part of using the editor) but
/// the keyboard is the field's. Elsewhere the items are disabled, and a
/// disabled item takes no key.
@MainActor
enum EditorMenu {
    /// A press being handed on; one that comes back to the menu stops here.
    private static var handingOn = false

    static func send(_ action: Selector, shownKey: KeyChord?,
                     event: NSEvent? = NSApp.currentEvent,
                     responder: NSResponder? = NSApp.keyWindow?.firstResponder,
                     perform: (Selector) -> Void = { NSApp.sendAction($0, to: nil, from: nil) }) {
        guard let shownKey, let event, event.type == .keyDown, KeyChord(event: event)?.menuKey == shownKey else {
            // Chosen from the menu.
            perform(action)
            return
        }
        // By its key. Were the menu ever offered an editor's key ahead of
        // the editor, the command still runs once: the press is the menu's.
        if responder is BoopTextView {
            perform(action)
            return
        }
        guard !handingOn else { return }
        handingOn = true
        defer { handingOn = false }
        responder?.keyDown(with: event)
    }
}
