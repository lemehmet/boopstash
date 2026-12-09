import AppKit
import BoopstashCore
import SwiftUI
import Testing
@testable import Boopstash

/// A key as the system delivers it: built from the key's code and the
/// modifiers held, so its characters are the keyboard layout's own. That is
/// the point: ⇧⌥⌘[ arrives as `{`, which an event with hand-written
/// characters would not show.
enum SystemKey {
    static let c: CGKeyCode = 8, r: CGKeyCode = 15, l: CGKeyCode = 37, t: CGKeyCode = 17, v: CGKeyCode = 9
    static let leftBracket: CGKeyCode = 33, rightBracket: CGKeyCode = 30
    static let minus: CGKeyCode = 27, equal: CGKeyCode = 24
    static let upArrow: CGKeyCode = 126, downArrow: CGKeyCode = 125

    static func event(_ code: CGKeyCode, _ flags: CGEventFlags) -> NSEvent? {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true) else { return nil }
        event.flags = flags
        return NSEvent(cgEvent: event)
    }

    /// The presets spell their keys for the U.S. layout, which CI's
    /// machines have; on another layout these codes are other keys. On the
    /// main actor: an event's characters are read from the keyboard layout,
    /// which the system allows on the main thread only.
    @MainActor static var isUSLayout: Bool {
        event(leftBracket, [])?.charactersIgnoringModifiers == "[" && event(c, [])?.charactersIgnoringModifiers == "c"
            && event(l, [])?.charactersIgnoringModifiers == "l"
    }
}

/// The keys of #337 pressed in a real editor: table selection, Clean Up
/// Pasted Text, and Fold All and Unfold All, with JetBrains' own Fold All
/// keys (#341). Which chord is which command is tested in Core; here the
/// events are the system's.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)), .enabled("the key codes are the U.S. layout's") { await SystemKey.isUSLayout })
struct EditorKeysTests {
    static let table = "Counts:\n| name  | count |\n| ----- | ----: |\n| apple |     3 |\n| pear  |    12 |\nafter\n"

    func host(_ text: String, syntax: SyntaxChoice = .plain, preset: KeymapPreset, overrides: [Keymap.Override] = []) -> (NSWindow, BoopTextView) {
        let (scroll, view) = BoopTextView.makeScrollable()
        scroll.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        view.load(text, syntax: syntax)
        view.keymap = Keymap(preset: preset, overrides: overrides)
        return (window, view)
    }

    func selected(_ view: BoopTextView) -> [String] {
        view.selectedRanges.map { (view.string as NSString).substring(with: $0.rangeValue) }
    }

    /// ⌃⌥ with a letter has no ⌘, so it comes as a key press.
    @Test(arguments: KeymapPreset.allCases)
    func controlOptionLettersSelectInTheTable(_ preset: KeymapPreset) throws {
        let (window, view) = host(Self.table, preset: preset)
        defer { window.close() }
        let caret = NSRange(location: (view.string as NSString).range(of: "apple").location + 2, length: 0)
        let keys: [(CGKeyCode, [String])] = [
            (SystemKey.c, ["apple"]), (SystemKey.r, ["apple", "3"]), (SystemKey.l, ["name", "apple", "pear"]),
            (SystemKey.t, ["name", "count", "apple", "3", "pear", "12"]),
        ]
        for (code, cells) in keys {
            view.setSelectedRange(caret)
            let event = try #require(SystemKey.event(code, [.maskControl, .maskAlternate]))
            // Read by the key: Option alone would make ç, ®, ¬ and † of them.
            #expect(KeyChord(event: event)?.modifiers == [.control, .option])
            view.keyDown(with: event)
            #expect(selected(view) == cells, "\(preset), key code \(code)")
        }
    }

    @Test(arguments: KeymapPreset.allCases)
    func controlCommandVCleansUp(_ preset: KeymapPreset) async throws {
        let source = "  ┌───┬───┐  \n  │ a │ b │\n  │ c │ d │\n  └───┴───┘\n"
        let (window, view) = host(source, preset: preset)
        defer { window.close() }
        let event = try #require(SystemKey.event(SystemKey.v, [.maskControl, .maskCommand]))
        #expect(view.performKeyEquivalent(with: event))
        #expect(try await eventually { view.string == "| a | b |\n| --- | --- |\n| c | d |\n" })
        #expect(view.undoManager?.undoActionName == "Clean Up Pasted Text")
    }

    @Test func theCleanupKeyCanBeTakenAwayInKeybindings() async throws {
        let source = "  ┌───┬───┐  \n  │ a │ b │\n  └───┴───┘\n"
        let (window, view) = host(source, preset: .vsCode, overrides: [.init(key: "ctrl+cmd+v", command: "-cleanUpPastedText")])
        defer { window.close() }
        let event = try #require(SystemKey.event(SystemKey.v, [.maskControl, .maskCommand]))
        #expect(!view.performKeyEquivalent(with: event), "the key is nobody's now")
        try await Task.sleep(for: .milliseconds(200))
        #expect(view.string == source)
    }

    @Test(arguments: [KeymapPreset.vsCode, .emacs])
    func shiftOptionCommandBracketsFoldAndUnfoldEverything(_ preset: KeymapPreset) async throws {
        let json = "{\n  \"a\": [\n    1,\n    2\n  ],\n  \"b\": {\n    \"c\": 3\n  }\n}"
        let (window, view) = host(json, syntax: .language(.json), preset: preset)
        defer { window.close() }
        #expect(try await eventually { view.folding.regions.count >= 3 })
        let all: CGEventFlags = [.maskShift, .maskAlternate, .maskCommand]
        #expect(view.performKeyEquivalent(with: try #require(SystemKey.event(SystemKey.leftBracket, all))))
        #expect(view.folding.folded == Set(view.folding.regions.map(\.startLine)), "every block is folded")
        #expect(view.performKeyEquivalent(with: try #require(SystemKey.event(SystemKey.rightBracket, all))))
        #expect(view.folding.folded.isEmpty)
        // Without Shift: the block at the caret only.
        view.setSelectedRange(NSRange(location: (view.string as NSString).range(of: "1,").location, length: 0))
        #expect(view.performKeyEquivalent(with: try #require(SystemKey.event(SystemKey.leftBracket, [.maskAlternate, .maskCommand]))))
        #expect(view.folding.folded.count == 1)
        #expect(view.performKeyEquivalent(with: try #require(SystemKey.event(SystemKey.rightBracket, [.maskAlternate, .maskCommand]))))
        #expect(view.folding.folded.isEmpty)
    }

    /// JetBrains' own Fold All and Unfold All (#341): ⇧⌘- and ⇧⌘= arrive as
    /// `_` and `+`, the characters Shift makes of those keys.
    @Test func shiftCommandMinusAndEqualFoldAndUnfoldEverythingInJetBrains() async throws {
        let json = "{\n  \"a\": [\n    1,\n    2\n  ],\n  \"b\": {\n    \"c\": 3\n  }\n}"
        let (window, view) = host(json, syntax: .language(.json), preset: .jetBrains)
        defer { window.close() }
        #expect(try await eventually { view.folding.regions.count >= 3 })
        let foldAll = try #require(SystemKey.event(SystemKey.minus, [.maskShift, .maskCommand]))
        let unfoldAll = try #require(SystemKey.event(SystemKey.equal, [.maskShift, .maskCommand]))
        #expect(KeyChord(event: foldAll) == KeyChord("_", [.command, .shift]))
        #expect(KeyChord(event: unfoldAll) == KeyChord("+", [.command, .shift]))
        #expect(view.performKeyEquivalent(with: foldAll))
        #expect(view.folding.folded == Set(view.folding.regions.map(\.startLine)), "every block is folded")
        #expect(view.performKeyEquivalent(with: unfoldAll))
        #expect(view.folding.folded.isEmpty)
        // Without Shift: the block at the caret only.
        view.setSelectedRange(NSRange(location: (view.string as NSString).range(of: "1,").location, length: 0))
        #expect(view.performKeyEquivalent(with: try #require(SystemKey.event(SystemKey.minus, .maskCommand))))
        #expect(view.folding.folded.count == 1)
        #expect(view.performKeyEquivalent(with: try #require(SystemKey.event(SystemKey.equal, .maskCommand))))
        #expect(view.folding.folded.isEmpty)
    }

    /// The Note menu's keys are menu keys: the editor is offered them first
    /// and must pass them on, whatever the preset.
    @Test(arguments: KeymapPreset.allCases, [false, true])
    func theNoteMenusKeysPassThroughTheEditor(_ preset: KeymapPreset, linuxHabits: Bool) throws {
        let (window, view) = host("one\ntwo\nthree\n", preset: preset)
        defer { window.close() }
        view.keymap = Keymap(preset: preset, linuxHabits: linuxHabits)
        view.setSelectedRange(NSRange(location: 5, length: 0))
        let keys: [(CGKeyCode, CGEventFlags)] = [
            (SystemKey.upArrow, [.maskAlternate, .maskCommand]), (SystemKey.downArrow, [.maskAlternate, .maskCommand]),
            (SystemKey.l, [.maskControl, .maskCommand]), (SystemKey.l, [.maskControl, .maskAlternate, .maskCommand]),
        ]
        for (code, flags) in keys {
            let event = try #require(SystemKey.event(code, flags))
            let chord = try #require(KeyChord(event: event))
            #expect(view.keymap.command(for: chord) == nil, "\(chord)")
            #expect(!view.performKeyEquivalent(with: event), "\(chord)")
        }
        #expect(view.string == "one\ntwo\nthree\n")
        #expect(view.selectedRange() == NSRange(location: 5, length: 0))
    }
}

/// Note ▸ Previous Note, Next Note and Remove All Labels (#337): what they
/// reach, when their menu items are enabled, and where the keyboard is
/// afterwards. An in-memory store; every note is made up.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct NoteKeysFlowTests {
    let model: AppModel
    /// Oldest first; the list shows the newest first.
    let notes: [Note]
    /// As the list shows them.
    var listed: [Note] { notes.reversed() }

    init() throws {
        let store = try NoteStore.inMemory()
        let start = Date().addingTimeInterval(-60)
        notes = try (0..<5).map { index in
            let note = Note(title: "note \(index)", body: index < 3 ? "alpha \(index)" : "beta \(index)",
                            createdAt: start.addingTimeInterval(Double(index)))
            try store.save(note)
            return note
        }
        model = AppModel(store: store)
        model.semanticSearchEnabled = { false }
        model.keyResponder = { nil }
    }

    func settle() async throws {
        #expect(try await eventually { model.notes.count == notes.count })
    }

    func labelIDs(of note: Note) throws -> Set<UUID> {
        Set(try model.store.labels(of: note.id).map(\.id))
    }

    private func find<View: NSView>(_ type: View.Type, in view: NSView?, where matches: (View) -> Bool = { _ in true }) -> View? {
        guard let view else { return nil }
        if let found = view as? View, matches(found) { return found }
        for child in view.subviews {
            if let found = find(type, in: child, where: matches) { return found }
        }
        return nil
    }

    // MARK: Previous and Next Note

    @Test func nextAndPreviousOpenTheNeighbourAndStopAtTheEnds() async throws {
        try await settle()
        model.selection = listed[2].id
        #expect(model.neighbor(.next) == listed[3].id)
        model.open(.next)
        #expect(model.selection == listed[3].id, "the fourth of five opens")
        #expect(model.listSelection == [listed[3].id])
        model.open(.next)
        #expect(model.selection == listed[4].id)
        #expect(model.neighbor(.next) == nil, "the item is disabled on the last note")
        model.open(.next)
        #expect(model.selection == listed[4].id, "and the key does nothing")
        for expected in [3, 2, 1, 0] {
            model.open(.previous)
            #expect(model.selection == listed[expected].id)
        }
        #expect(model.neighbor(.previous) == nil)
        model.open(.previous)
        #expect(model.selection == listed[0].id)
    }

    @Test func theMoveIsThroughTheListAsFiltered() async throws {
        try await settle()
        model.query.text = "beta"
        #expect(try await eventually { model.notes.count == 2 })
        // The open note is not in the list: Next is the list's first note.
        model.selection = notes[0].id
        #expect(model.neighbor(.next) == notes[4].id)
        #expect(model.neighbor(.previous) == notes[3].id)
        model.open(.next)
        #expect(model.selection == notes[4].id)
        model.open(.next)
        #expect(model.selection == notes[3].id)
        #expect(model.neighbor(.next) == nil, "the filtered list ends here")
    }

    @Test func withNoNotesThereIsNowhereToGo() async throws {
        try await settle()
        #expect(model.neighbor(.next) == listed[0].id, "nothing open: the first note")
        model.query.text = "no note says this"
        #expect(try await eventually { model.notes.isEmpty })
        #expect(model.neighbor(.next) == nil)
        #expect(model.neighbor(.previous) == nil)
        model.open(.next)
        #expect(model.selection == nil)
    }

    @Test func fromSeveralSelectedNotesNextOpensTheOneBelowThem() async throws {
        try await settle()
        model.listSelection = [listed[1].id, listed[2].id]
        #expect(model.selection == nil)
        model.open(.next)
        #expect(model.selection == listed[3].id)
        #expect(model.listSelection == [listed[3].id], "and it alone is selected")
    }

    /// The main window, as the app makes it, with its list and editor.
    private func mainWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: MainWindow(model: model, keymap: Keymap(preset: .vsCode), appearance: EditorAppearance()))
        window.makeKeyAndOrderFront(nil)
        model.keyResponder = { [weak window] in window?.firstResponder }
        return window
    }

    private func editor(showing note: Note, in window: NSWindow) -> BoopTextView? {
        find(BoopTextView.self, in: window.contentView) { $0.string == note.body }
    }

    /// Opens `note` in `window` and waits for its editor. A window just
    /// made settles its first focus (the filter field) on a later turn, so
    /// the tests put the keyboard where they need it themselves.
    private func open(_ note: Note, in window: NSWindow) async throws -> BoopTextView {
        #expect(try await eventually { (find(NSTableView.self, in: window.contentView)?.numberOfRows ?? 0) >= notes.count })
        model.selection = note.id
        #expect(try await eventually { editor(showing: note, in: window) != nil })
        try await Task.sleep(for: .milliseconds(300))
        return try #require(editor(showing: note, in: window))
    }

    @Test func fromTheEditorTheNextNotesEditorHasTheKeyboard() async throws {
        try await settle()
        let window = mainWindow()
        defer { window.close() }
        let third = try await open(listed[2], in: window)
        #expect(window.makeFirstResponder(third))
        model.open(.next)
        #expect(model.selection == listed[3].id)
        #expect(try await eventually { editor(showing: listed[3], in: window) != nil })
        // No wait: an editor takes the keyboard as it comes into the window.
        #expect(window.firstResponder === editor(showing: listed[3], in: window))
    }

    @Test func fromTheListTheKeyboardStaysInTheList() async throws {
        try await settle()
        let window = mainWindow()
        defer { window.close() }
        _ = try await open(listed[2], in: window)
        let table = try #require(find(NSTableView.self, in: window.contentView))
        #expect(window.makeFirstResponder(table))
        model.open(.next)
        #expect(try await eventually { editor(showing: listed[3], in: window) != nil })
        // An editor would have taken the keyboard on coming into the
        // window; the wait is for anything that takes it later.
        try await Task.sleep(for: .milliseconds(300))
        #expect(window.firstResponder === table, "the list still has the keyboard")
        #expect(!model.editorTakesKeyboard(opening: listed[3].id), "asking again gets the same answer")
        // A note opened any other way gives its editor the keyboard, as before.
        model.selection = listed[0].id
        #expect(try await eventually { editor(showing: listed[0], in: window) != nil })
        #expect(window.firstResponder === editor(showing: listed[0], in: window))
    }

    /// Every window shows the open note, and each one's editor asks whether
    /// to take the keyboard: the answer is the same whichever asks first.
    @Test func withTwoWindowsTheKeyboardStillStaysInTheList() async throws {
        try await settle()
        let other = mainWindow()
        defer { other.close() }
        let window = mainWindow()
        defer { window.close() }
        _ = try await open(listed[2], in: window)
        #expect(try await eventually { editor(showing: listed[2], in: other) != nil })
        let table = try #require(find(NSTableView.self, in: window.contentView))
        #expect(window.makeFirstResponder(table))
        model.open(.next)
        #expect(!model.editorTakesKeyboard(opening: listed[3].id), "the first to ask")
        #expect(!model.editorTakesKeyboard(opening: listed[3].id), "and the next")
        #expect(try await eventually { editor(showing: listed[3], in: window) != nil && editor(showing: listed[3], in: other) != nil })
        try await Task.sleep(for: .milliseconds(300))
        #expect(window.firstResponder === table, "the list still has the keyboard")
        // Once the keyboard is in an editor, no note is opening quietly.
        let fourth = try #require(editor(showing: listed[3], in: window))
        #expect(window.makeFirstResponder(fourth))
        model.refreshEditorFocus()
        #expect(model.editorTakesKeyboard(opening: listed[3].id))
    }

    /// An editor as SwiftUI makes it for a note, loaded while in no window,
    /// and a window whose keyboard is in a field.
    private func loadedEditor(takesKeyboard: Bool) throws -> (host: NSView, editor: BoopTextView, window: NSWindow, field: NSTextField) {
        let host = NSHostingView(rootView: EditorView(noteID: UUID(), initialText: "made late", keymap: Keymap(preset: .vsCode),
                                                      takesKeyboard: { takesKeyboard }) { _ in })
        host.frame = NSRect(x: 0, y: 40, width: 400, height: 260)
        host.layoutSubtreeIfNeeded()
        let editor = try #require(find(BoopTextView.self, in: host) { $0.string == "made late" }, "the note loads before the editor is in a window")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 400, height: 24))
        window.contentView?.addSubview(field)
        #expect(window.makeFirstResponder(field))
        return (host, editor, window, field)
    }

    /// The race of #345: SwiftUI loads a note's editor and puts it in the
    /// window later, sometimes many turns of the main queue later. The
    /// editor takes the keyboard when it gets there, however late that is.
    @Test func anEditorPutInItsWindowLateStillTakesTheKeyboard() async throws {
        let (host, editor, window, _) = try loadedEditor(takesKeyboard: true)
        defer { window.close() }
        // Later than any turn of the queue the editor could be waiting for.
        try await Task.sleep(for: .milliseconds(200))
        #expect(window.firstResponder !== editor)
        window.contentView?.addSubview(host)
        #expect(window.firstResponder === editor, "at once: nothing is left to wait for")
    }

    @Test func anEditorPutInItsWindowLateLeavesTheKeyboardForANoteOpenedQuietly() async throws {
        let (host, editor, window, field) = try loadedEditor(takesKeyboard: false)
        defer { window.close() }
        window.contentView?.addSubview(host)
        try await Task.sleep(for: .milliseconds(200))
        #expect(window.firstResponder !== editor)
        #expect(window.firstResponder === field.currentEditor(), "the field still has the keyboard")
    }

    /// Next Note pressed again as soon as the next note's editor is in the
    /// window: the keyboard was in the editor all along, so it is in the
    /// last note's editor, and no note opened quietly on the way.
    @Test func nextNotePressedAgainAtOnceStillEndsInTheEditor() async throws {
        try await settle()
        let window = mainWindow()
        defer { window.close() }
        let third = try await open(listed[2], in: window)
        #expect(window.makeFirstResponder(third))
        model.open(.next)
        #expect(try await eventually { editor(showing: listed[3], in: window) != nil })
        #expect(window.firstResponder === editor(showing: listed[3], in: window), "it had the keyboard on coming into the window")
        model.open(.next)
        #expect(model.editorTakesKeyboard(opening: listed[4].id), "opened from the editor")
        #expect(try await eventually { editor(showing: listed[4], in: window) != nil })
        #expect(window.firstResponder === editor(showing: listed[4], in: window))
    }

    @Test func aNoteOpenedBelowTheListsEdgeIsBroughtIntoView() async throws {
        let start = Date().addingTimeInterval(-3600)
        for index in 0..<60 {
            try model.store.save(Note(title: "more \(index)", body: "gamma \(index)", createdAt: start.addingTimeInterval(Double(index))))
        }
        #expect(try await eventually { model.notes.count == 65 })
        let window = mainWindow()
        defer { window.close() }
        #expect(try await eventually { (find(NSTableView.self, in: window.contentView)?.numberOfRows ?? 0) >= 65 })
        let table = try #require(find(NSTableView.self, in: window.contentView))
        model.selection = model.notes[0].id
        for _ in 0..<40 { model.open(.next) }
        #expect(model.selection == model.notes[40].id)
        #expect(try await eventually {
            let row = table.selectedRow
            return row >= 0 && table.rows(in: table.visibleRect).contains(row)
        })
    }

    /// A new note is open before the list has a row for it: the list
    /// scrolls to it once the row is there.
    @Test func aNewNoteIsBroughtIntoViewOnceTheListHasIt() async throws {
        let start = Date().addingTimeInterval(-3600)
        for index in 0..<60 {
            try model.store.save(Note(title: "more \(index)", body: "gamma \(index)", createdAt: start.addingTimeInterval(Double(index))))
        }
        #expect(try await eventually { model.notes.count == 65 })
        let window = mainWindow()
        defer { window.close() }
        #expect(try await eventually { (find(NSTableView.self, in: window.contentView)?.numberOfRows ?? 0) >= 65 })
        let table = try #require(find(NSTableView.self, in: window.contentView))
        model.selection = model.notes[64].id
        #expect(try await eventually {
            let row = table.selectedRow
            return row >= 0 && table.rows(in: table.visibleRect).contains(row)
        })
        #expect(!table.rows(in: table.visibleRect).contains(0), "the list's top is out of view")
        let new = Note(title: "the new one", body: "delta", createdAt: Date())
        #expect(model.insert(new))
        #expect(model.selection == new.id)
        #expect(try await eventually { model.notes.first?.id == new.id })
        #expect(try await eventually {
            let row = table.selectedRow
            return row >= 0 && table.rows(in: table.visibleRect).contains(row)
        })
    }

    // MARK: Remove All Labels

    @Test func theOpenNotesLabelsGoAtOnce() async throws {
        try await settle()
        let x = try model.store.createLabel(name: "x"), y = try model.store.createLabel(name: "y")
        try model.store.setLabels([x.id, y.id], onNotes: [notes[0].id])
        try model.store.setLabels([x.id], onNotes: [notes[1].id])
        #expect(model.notesToUnlabel.isEmpty, "no note is open or selected: the item is disabled")
        model.selection = notes[0].id
        #expect(try await eventually { model.notesToUnlabel == [notes[0].id] })
        model.requestRemoveAllLabels(from: model.selectedNotes)
        #expect(model.removeLabelsQuestion == nil, "one note is not asked about")
        #expect(try labelIDs(of: notes[0]).isEmpty)
        #expect(try labelIDs(of: notes[1]) == [x.id], "another note keeps its labels")
        #expect(try model.store.labelCatalog().labels.count == 2, "the labels themselves stay")
        #expect(try await eventually { model.notesToUnlabel.isEmpty }, "nothing left to remove: disabled again")
        model.selection = notes[2].id
        #expect(model.notesToUnlabel.isEmpty, "a note without labels")
    }

    @Test func severalLabelledNotesAreAskedAboutFirst() async throws {
        try await settle()
        let x = try model.store.createLabel(name: "x")
        try model.store.setLabels([x.id], onNotes: [notes[0].id, notes[1].id, notes[3].id])
        model.listSelection = [notes[0].id, notes[1].id, notes[2].id]
        #expect(try await eventually { model.notesToUnlabel.count == 2 })
        model.requestRemoveAllLabels(from: model.selectedNotes)
        #expect(model.removeLabelsQuestion == [notes[1].id, notes[0].id], "the two that carry labels, in the list's order")
        #expect(try labelIDs(of: notes[0]) == [x.id], "nothing changes until the answer")
        model.removeLabelsQuestion = nil
        #expect(try labelIDs(of: notes[0]) == [x.id], "Cancel changes nothing")

        model.requestRemoveAllLabels(from: model.selectedNotes)
        model.confirmRemoveAllLabels()
        #expect(model.removeLabelsQuestion == nil)
        #expect(try labelIDs(of: notes[0]).isEmpty)
        #expect(try labelIDs(of: notes[1]).isEmpty)
        #expect(try labelIDs(of: notes[3]) == [x.id], "a note outside the selection keeps its labels")
        #expect(model.banner == nil)
    }

    @Test func ofSeveralSelectedNotesOnlyOneWithLabelsIsNotAskedAbout() async throws {
        try await settle()
        let x = try model.store.createLabel(name: "x")
        try model.store.setLabels([x.id], onNotes: [notes[0].id])
        model.listSelection = [notes[0].id, notes[1].id]
        model.requestRemoveAllLabels(from: model.selectedNotes)
        #expect(model.removeLabelsQuestion == nil, "one note would change")
        #expect(try labelIDs(of: notes[0]).isEmpty)
    }

    @Test func ofTwoMainWindowsOneAsksAboutTheLabels() async throws {
        try await settle()
        let x = try model.store.createLabel(name: "x")
        try model.store.setLabels([x.id], onNotes: [notes[0].id, notes[1].id])
        let windows = (0..<2).map { _ in
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled, .resizable],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: MainWindow(model: model, keymap: Keymap(preset: .vsCode), appearance: EditorAppearance())
                .background(MainWindowMarker()))
            window.orderFront(nil)
            return window
        }
        defer { for window in windows { window.close() } }
        let front = try #require(MainWindowRegistry.front(among: NSApp.orderedWindows))
        let behind = try #require(windows.first { $0 !== front })
        model.requestRemoveAllLabels(from: [notes[0].id, notes[1].id])
        #expect(try await eventually { front.attachedSheet != nil })
        #expect(behind.attachedSheet == nil, "the question is asked once")
        model.removeLabelsQuestion = nil
        #expect(try await eventually { front.attachedSheet == nil })
        #expect(try labelIDs(of: notes[0]) == [x.id], "nothing was removed")
    }

    // MARK: The menu

    /// The Note menu's keys, and that no other menu item has any of them.
    @Test func theNoteMenuHasTheKeysAndNoOtherItemSharesThem() async throws {
        let menu = try #require(NSApp.mainMenu)
        #expect(try await eventually { menu.items.first { $0.title == "Note" }?.submenu?.items.contains { $0.title == "Next Note" } ?? false })
        func all(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { [$0] + ($0.submenu.map(all) ?? []) } }
        let keyed = all(menu).filter { !$0.keyEquivalent.isEmpty }
        let flags: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        func items(_ key: Int, _ modifiers: NSEvent.ModifierFlags) -> [String] {
            let key = String(UnicodeScalar(key).map(Character.init) ?? " ")
            return keyed.filter { $0.keyEquivalent == key && $0.keyEquivalentModifierMask.intersection(flags) == modifiers }.map(\.title)
        }
        #expect(items(NSUpArrowFunctionKey, [.option, .command]) == ["Previous Note"])
        #expect(items(NSDownArrowFunctionKey, [.option, .command]) == ["Next Note"])
        #expect(items(Int(("l" as UnicodeScalar).value), [.control, .option, .command]).map { $0.replacingOccurrences(of: "…", with: "") } == ["Remove All Labels"])
        #expect(items(Int(("l" as UnicodeScalar).value), [.control, .command]) == ["Labels…"])
        // The editor's keys are the keymap's. The Edit menu shows them
        // beside the editor's own commands (#350, `EditorMenuTests`), one
        // item a key at most; no other menu item may have one of them.
        let editorItems = Set(EditorMenuProbe.titles.map(\.title))
        func onlyAnEditorItemHas(_ letter: UnicodeScalar, _ modifiers: NSEvent.ModifierFlags) {
            let having = items(Int(letter.value), modifiers)
            #expect(having.count <= 1 && editorItems.isSuperset(of: having), "\(letter): \(having)")
        }
        onlyAnEditorItemHas("v", [.control, .command])
        for letter in ["c", "r", "l", "t"] as [UnicodeScalar] {
            onlyAnEditorItemHas(letter, [.control, .option])
        }
    }
}

