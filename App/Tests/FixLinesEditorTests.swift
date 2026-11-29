import AppKit
import SwiftUI
import Testing
@testable import Boopstash

/// The box for Fix's lines keeps its undo steps itself: it goes whenever
/// the lines are unticked, and the window's stack does not retain a
/// step's target, so ⌘Z after it went would call into a freed view.
@MainActor
@Suite(.serialized)
struct FixLinesEditorTests {
    final class Model {
        var text: String
        init(_ text: String) { self.text = text }
    }

    final class Host {
        let window: NSWindow
        let model: Model
        let hosting: NSHostingView<AnyView>

        init<Content: View>(_ model: Model, _ content: (Binding<String>) -> Content) {
            self.model = model
            let binding = Binding(get: { model.text }, set: { model.text = $0 })
            hosting = NSHostingView(rootView: AnyView(content(binding).frame(width: 400, height: 120)))
            hosting.frame = NSRect(x: 0, y: 0, width: 400, height: 120)
            window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = hosting
            window.makeKeyAndOrderFront(nil)
            hosting.layoutSubtreeIfNeeded()
        }

        func textView<T: NSTextView>(_ type: T.Type = NSTextView.self) -> T? {
            func find(in view: NSView) -> T? {
                if let found = view as? T { return found }
                for child in view.subviews { if let found = find(in: child) { return found } }
                return nil
            }
            return window.contentView.flatMap(find)
        }

        /// As unticking the lines does: the box leaves the window.
        func removeContent() {
            hosting.rootView = AnyView(Color.clear.frame(width: 400, height: 120))
            hosting.layoutSubtreeIfNeeded()
        }

        func close() { window.close() }
    }

    @Test func theLinesUndoAreTheBoxsOwnAndNeverTheWindows() throws {
        let host = Host(Model("one")) { FixLinesEditor(text: $0, isEnabled: true) }
        let view = try #require(host.textView(FixLinesTextView.self))
        #expect(host.window.makeFirstResponder(view))
        view.setSelectedRange(NSRange(location: 3, length: 0))
        view.insertText(" two", replacementRange: NSRange(location: 3, length: 0))
        #expect(host.model.text == "one two", "typing reaches the session")
        #expect(view.undoManager != nil && view.undoManager !== host.window.undoManager)
        #expect(host.window.undoManager?.canUndo == false, "nothing of the box's is on the window's stack")
        let undo = NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        #expect(view.validateUserInterfaceItem(undo))
        #expect(view.tryToPerform(Selector(("undo:")), with: nil))
        #expect(view.string == "one")
        #expect(host.model.text == "one", "Undo reaches the session")
        #expect(view.tryToPerform(Selector(("redo:")), with: nil))
        #expect(view.string == "one two" && host.model.text == "one two", "Redo reaches the session")
        host.close()
    }

    @Test func aBoxThatWentLeavesNothingToUndoInItsWindow() throws {
        let host = Host(Model("one")) { FixLinesEditor(text: $0, isEnabled: true) }
        let view = try #require(host.textView(FixLinesTextView.self))
        #expect(host.window.makeFirstResponder(view))
        view.insertText(" two", replacementRange: NSRange(location: 3, length: 0))
        host.removeContent()
        #expect(host.textView(FixLinesTextView.self) == nil)
        #expect(host.window.undoManager?.canUndo == false)
        host.close()
    }

    /// While a request is out the box is locked, Undo included: the lines
    /// the request carries stay the ones What Fix Sends shows.
    @Test func aBoxThatCannotBeEditedShowsItsLinesAndUndoesNothing() throws {
        let model = Model("one")
        let host = Host(model) { FixLinesEditor(text: $0, isEnabled: true) }
        let view = try #require(host.textView(FixLinesTextView.self))
        #expect(host.window.makeFirstResponder(view))
        view.insertText(" two", replacementRange: NSRange(location: 3, length: 0))
        view.isEditable = false
        let undo = NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        #expect(!view.validateUserInterfaceItem(undo))
        view.undo(nil)
        #expect(view.string == "one two" && model.text == "one two")
        host.close()

        let locked = Host(Model("kept")) { FixLinesEditor(text: $0, isEnabled: false) }
        let lockedView = try #require(locked.textView(FixLinesTextView.self))
        #expect(!lockedView.isEditable && lockedView.string == "kept")
        locked.close()
    }

    /// The lines are the note's: none of them goes to Writing Tools, and
    /// Edit ▸ Substitutions cannot rewrite them before they are sent.
    @Test func theBoxKeepsSubstitutionsAndWritingToolsOff() throws {
        let host = Host(Model("one")) { FixLinesEditor(text: $0, isEnabled: true) }
        let view = try #require(host.textView(FixLinesTextView.self))
        #expect(view.writingToolsBehavior == .none)
        for action in ScriptTextView.refusedToggles {
            let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
            #expect(!view.validateUserInterfaceItem(item), "\(action)")
            view.perform(action, with: nil)
        }
        #expect(!view.isAutomaticQuoteSubstitutionEnabled && !view.isAutomaticDashSubstitutionEnabled)
        #expect(!view.isAutomaticTextReplacementEnabled && !view.isAutomaticSpellingCorrectionEnabled)
        #expect(!view.isAutomaticLinkDetectionEnabled && !view.isAutomaticDataDetectionEnabled)
        #expect(!view.smartInsertDeleteEnabled && !view.isAutomaticTextCompletionEnabled)
        host.close()
    }
}
