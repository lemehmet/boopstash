import AppKit
import BoopstashCore
import SwiftUI
import Testing
@testable import Boopstash

/// The labels sheet for several notes and the question before a delete are
/// asked of the model, which every main window shares (#336). With two main
/// windows only one shows them: the one in front. Every note is made up.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SharedRequestWindowTests {
    private func window() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    @Test func theMainWindowInFrontShowsWhatTheModelIsAsked() {
        let front = window(), behind = window(), settings = window(), closed = window()
        for window in [front, behind, settings] { window.orderFront(nil) }
        defer { for window in [front, behind, settings] { window.close() } }
        for window in [front, behind, closed] { MainWindowRegistry.add(window) }

        let ordered = [settings, front, behind]
        #expect(MainWindowRegistry.front(among: ordered) === front)
        #expect(MainWindowRegistry.shows(front, among: ordered))
        #expect(!MainWindowRegistry.shows(behind, among: ordered))
        // A closed main window AppKit still lists is not the one in front.
        #expect(MainWindowRegistry.front(among: [closed, behind]) === behind)
        #expect(MainWindowRegistry.shows(behind, among: [closed, behind]))

        // Where it cannot be told, the request is shown rather than lost.
        #expect(MainWindowRegistry.shows(nil, among: ordered), "a view in no window yet")
        #expect(MainWindowRegistry.shows(settings, among: ordered), "not a main window")
        #expect(MainWindowRegistry.front(among: [settings, closed]) == nil)
        #expect(MainWindowRegistry.shows(closed, among: [settings, closed]), "no main window in view")
    }

    @Test func ofTwoMainWindowsOneShowsTheSheetAndTheQuestion() async throws {
        let store = try NoteStore.inMemory()
        let ids = try (0..<3).map { index in
            let note = Note(title: "note \(index)", body: "body \(index)", createdAt: Date().addingTimeInterval(Double(index) - 60))
            try store.save(note)
            return note.id
        }
        let model = AppModel(store: store)
        model.semanticSearchEnabled = { false }

        // Two windows of the main scene on the one model, as the app makes them.
        let windows = (0..<2).map { _ in
            let window = self.window()
            window.contentView = NSHostingView(rootView: MainWindow(model: model, keymap: Keymap(preset: .vsCode), appearance: EditorAppearance())
                .background(MainWindowMarker()))
            window.orderFront(nil)
            return window
        }
        defer { for window in windows { window.close() } }
        #expect(try await eventually { model.notes.count == 3 })
        let front = try #require(MainWindowRegistry.front(among: NSApp.orderedWindows))
        let behind = try #require(windows.first { $0 !== front })
        #expect(windows.contains { $0 === front })

        model.showLabels(for: ids)
        #expect(try await eventually { front.attachedSheet != nil })
        #expect(behind.attachedSheet == nil, "the window behind shows no second sheet")
        model.labelsSheet = nil
        #expect(try await eventually { front.attachedSheet == nil })
        #expect(behind.attachedSheet == nil)

        model.requestDelete(ids)
        #expect(try await eventually { front.attachedSheet != nil })
        #expect(behind.attachedSheet == nil, "the question is asked once")
        model.deleteQuestion = nil
        #expect(try await eventually { front.attachedSheet == nil })
        #expect(behind.attachedSheet == nil)
        #expect(try store.notes(matching: NoteQuery()).count == 3, "nothing was deleted")
    }
}
