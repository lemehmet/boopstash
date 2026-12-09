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
    let command: EditorCommand
    let keymap: Keymap

    init(_ command: EditorCommand, keymap: Keymap) {
        self.command = command
        self.keymap = keymap
    }

    var body: some View {
        if let item = EditorMenu.item(for: command) {
            let key = keymap.menuKey(for: command)
            Button(item.title) { EditorMenu.send(item.action, shownKey: key) }
                .keyboardShortcut(key.flatMap(KeyboardShortcut.init(menuKey:)))
        }
    }
}

/// The Edit menu's items for editor commands, and what one does when
/// chosen.
///
/// The key beside an item is there to be read. With the keyboard in the
/// editor a press never gets as far as the menu: the editor takes it and
/// runs the command itself, once, as it did before the menu showed
/// anything. Without the editor the items are disabled, and a disabled item
/// takes no key. That leaves the find widget's fields, where the items are
/// enabled (the widget is part of using the editor) while the keyboard is
/// the field's. There a shown key is the field's key press, as it was
/// before, twice over: the find keys' monitor hands it to the field before
/// the menus are asked (`FindKeys`), and an item reached by its key all the
/// same runs nothing and hands the press on (`send`).
@MainActor
enum EditorMenu {
    /// The item of a command the Edit menu shows with the keymap's key:
    /// its title and the action it sends. Nil for every other command.
    static func item(for command: EditorCommand) -> (title: String, action: Selector)? {
        switch command {
        case .formatDocument: ("Format Document", #selector(BoopTextView.formatDocument(_:)))
        case .formatJSONSortingKeys: ("Format JSON, Sorting Keys", #selector(BoopTextView.formatJSONSortingKeys(_:)))
        case .cleanUpPastedText: (BuiltInCommand.cleanUpPastedText.name, #selector(BoopTextView.cleanUpPastedText(_:)))
        case .selectTableCell: ("Select Cell", #selector(BoopTextView.selectTableCell(_:)))
        case .selectTableRow: ("Select Row", #selector(BoopTextView.selectTableRow(_:)))
        case .selectTableColumn: ("Select Column", #selector(BoopTextView.selectTableColumn(_:)))
        case .selectTable: ("Select Table", #selector(BoopTextView.selectTable(_:)))
        case .fold: ("Fold", #selector(BoopTextView.fold(_:)))
        case .unfold: ("Unfold", #selector(BoopTextView.unfold(_:)))
        case .foldAll: ("Fold All", #selector(BoopTextView.foldAll(_:)))
        case .unfoldAll: ("Unfold All", #selector(BoopTextView.unfoldAll(_:)))
        default: nil
        }
    }

    /// Whether `chord`, pressed, is the key the menu shows beside an item:
    /// it runs `command` in `keymap`, the command has an item, and of the
    /// command's chords this is the one shown.
    static func shows(_ chord: KeyChord, for command: EditorCommand, in keymap: Keymap) -> Bool {
        guard item(for: command) != nil, let shown = keymap.menuKey(for: command) else { return false }
        return chord.menuKey == shown
    }

    /// A press being handed on; one that comes back to the menu stops here.
    private static var handingOn = false

    /// Gives a key press to whatever has the keyboard, as the key press it
    /// would have been had no menu item carried the key.
    static func handOn(_ event: NSEvent, to responder: NSResponder?) {
        guard !handingOn else { return }
        handingOn = true
        defer { handingOn = false }
        responder?.keyDown(with: event)
    }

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
        handOn(event, to: responder)
    }
}
