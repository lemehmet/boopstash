import AppKit
import BoopstashCore
import SwiftUI
import Testing
@testable import Boopstash

/// ⌘⌫ in the note list (#336): the list's own key, taken only while the
/// list has the focus. In a text field beside it the same keys stay the
/// field's, since there they delete text and a note's delete has no undo.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct NoteListKeyTests {
    let model: AppModel
    let notes: [Note]

    init() throws {
        let store = try NoteStore.inMemory()
        let start = Date().addingTimeInterval(-60)
        notes = try (0..<3).map { index in
            let note = Note(title: "note \(index)", body: "body \(index)", createdAt: start.addingTimeInterval(Double(index)))
            try store.save(note)
            return note
        }
        model = AppModel(store: store)
        model.semanticSearchEnabled = { false }
    }

    private func find<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
        if let found = view as? View { return found }
        for child in view.subviews {
            if let found = find(type, in: child) { return found }
        }
        return nil
    }

    private func key(_ flags: NSEvent.ModifierFlags = .command, code: UInt16 = 51, in window: NSWindow) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}",
            isARepeat: false, keyCode: code))
    }

    @Test func commandDeleteIsTheListsOnlyWhileTheListHasTheFocus() async throws {
        let host = NSHostingView(rootView: VStack {
            TextField("Title", text: .constant("some title"))
            NoteList(model: model)
        })
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 420)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }

        #expect(try await eventually { model.notes.count == 3 })
        #expect(try await eventually {
            host.layoutSubtreeIfNeeded()
            return (find(NSTableView.self, in: host)?.numberOfRows ?? 0) >= 3
        })
        let table = try #require(find(NSTableView.self, in: host))
        let field = try #require(find(NSTextField.self, in: host))

        // The list in focus: ⌘⌫, and only ⌘⌫, is its key.
        #expect(window.makeFirstResponder(table))
        #expect(NoteListDeleteKey.isForList(try key(in: window), in: window))
        #expect(!NoteListDeleteKey.isForList(try key([], in: window), in: window), "⌫ alone")
        #expect(!NoteListDeleteKey.isForList(try key([.command, .shift], in: window), in: window))
        #expect(!NoteListDeleteKey.isForList(try key([.command, .option], in: window), in: window))
        #expect(!NoteListDeleteKey.isForList(try key(code: 117, in: window), in: window), "forward delete")
        #expect(!NoteListDeleteKey.isForList(try key(in: window), in: nil))
        let other = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        #expect(!NoteListDeleteKey.isForList(try key(in: other), in: window), "a key pressed in another window")

        // A text field being edited: the keys delete its text.
        #expect(window.makeFirstResponder(field))
        #expect(!NoteListDeleteKey.isForList(try key(in: window), in: window))
        #expect(window.makeFirstResponder(nil))
        #expect(!NoteListDeleteKey.isForList(try key(in: window), in: window), "nothing in focus")
    }
}
