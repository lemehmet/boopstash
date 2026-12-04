import AppKit
import Testing
import BoopstashCore
@testable import Boopstash

/// Table selection in the editor: the Edit ▸ Table commands, Drag Selects
/// Cells and what Copy writes. The pasteboards are the tests' own and the
/// settings a suite of their own, so neither the general pasteboard nor
/// the app's settings are touched.
@MainActor
@Suite(.serialized)
struct TableSelectionTests {
    static let table = "Counts:\n| name  | count | note |\n| ----- | ----: | ---- |\n| apple |     3 |      |\n| pear  |    12 | ripe |\nafter\n"

    /// The editor's settings for one test, removed when it ends.
    let suite = "table-selection-\(UUID().uuidString)"

    func finish(_ window: NSWindow) {
        window.close()
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    func host(_ text: String, dragSelectsCells: Bool = false, separator: TableSeparator? = nil) -> (NSWindow, BoopTextView) {
        let (scroll, view) = BoopTextView.makeScrollable()
        scroll.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        view.load(text, syntax: .plain)
        let settings = UserDefaults(suiteName: suite)!
        view.settings = settings
        view.dragSelectsCells = dragSelectsCells
        if let separator { settings.set(separator.rawValue, forKey: EditorSettings.tableSeparatorKey) }
        return (window, view)
    }

    func selected(_ view: BoopTextView) -> [String] {
        view.selectedRanges.map { (view.string as NSString).substring(with: $0.rangeValue) }
    }

    func location(of substring: String, in view: BoopTextView) -> Int {
        (view.string as NSString).range(of: substring).location
    }

    func copied(_ view: BoopTextView) -> String? {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        guard view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes) else { return nil }
        return pasteboard.string(forType: .string)
    }

    // MARK: Commands

    @Test func aColumnIsSelectedFromTheCaretAndCopiedACellALine() {
        let (window, view) = host(Self.table)
        view.setSelectedRange(NSRange(location: location(of: "apple", in: view) + 2, length: 0))
        #expect(view.selectInTable(.column))
        #expect(selected(view) == ["name", "apple", "pear"])
        #expect(copied(view) == "name\napple\npear")
        finish(window)
    }

    @Test func cellRowAndTableGrowFromTheSelection() {
        let (window, view) = host(Self.table)
        let start = location(of: "pple", in: view)
        view.setSelectedRange(NSRange(location: start, length: location(of: "12", in: view) - start))
        #expect(view.selectInTable(.cell))
        #expect(selected(view) == ["apple", "3", "pear", "12"])
        #expect(copied(view) == "apple\t3\npear\t12")
        #expect(view.selectInTable(.row))
        #expect(selected(view) == ["apple", "3", "pear", "12", "ripe"])
        #expect(view.selectInTable(.table))
        #expect(selected(view) == ["name", "count", "note", "apple", "3", "pear", "12", "ripe"])
        #expect(copied(view) == "name\tcount\tnote\napple\t3\t\npear\t12\tripe")
        finish(window)
    }

    @Test func aRowKeepsItsEmptyCellWhenCopiedAndWhenGrown() {
        let (window, view) = host(Self.table, separator: .comma)
        view.setSelectedRange(NSRange(location: location(of: "apple", in: view), length: 0))
        #expect(view.selectInTable(.row))
        #expect(selected(view) == ["apple", "3"])
        #expect(copied(view) == "apple,3,")
        // The row is all three columns, though the third has no text.
        #expect(view.selectInTable(.column))
        #expect(selected(view) == ["name", "count", "note", "apple", "3", "pear", "12", "ripe"])
        finish(window)
    }

    @Test func aCellWithoutTextTakesTheCaret() {
        let (window, view) = host(Self.table)
        let empty = location(of: "3 |", in: view) + 5
        view.setSelectedRange(NSRange(location: empty, length: 0))
        #expect(view.selectInTable(.cell))
        #expect(view.selectedRanges.count == 1)
        #expect(view.selectedRange() == NSRange(location: location(of: "3 |", in: view) + 4, length: 0))
        finish(window)
    }

    @Test func outsideATableNothingIsSelectedAndTheReasonIsShown() {
        let (window, view) = host(Self.table)
        var messages: [String] = []
        view.showMessage = { messages.append($0) }
        view.setSelectedRange(NSRange(location: 2, length: 3))
        #expect(!view.selectInTable(.column))
        #expect(view.selectedRange() == NSRange(location: 2, length: 3))
        #expect(messages.count == 1)
        // Reaching out of the table is no table selection either.
        view.setSelectedRange(NSRange(location: location(of: "ripe", in: view), length: 10))
        #expect(!view.selectInTable(.row))
        finish(window)
    }

    @Test func tabSeparatedLinesAreSelectedTheSameWay() {
        let (window, view) = host("name\tcount\napple\t3\npear\t12\n", separator: .comma)
        view.setSelectedRange(NSRange(location: location(of: "3", in: view), length: 0))
        #expect(view.selectInTable(.column))
        #expect(selected(view) == ["count", "3", "12"])
        #expect(copied(view) == "count\n3\n12")
        #expect(view.selectInTable(.table))
        #expect(copied(view) == "name,count\napple,3\npear,12")
        finish(window)
    }

    @Test func theCommandsRunFromTheKeymap() {
        let (window, view) = host(Self.table)
        view.setSelectedRange(NSRange(location: location(of: "12", in: view), length: 0))
        #expect(view.perform(.selectTableColumn))
        #expect(selected(view) == ["count", "3", "12"])
        #expect(view.perform(.selectTableCell))
        #expect(view.perform(.selectTableRow))
        #expect(view.perform(.selectTable))
        #expect(!view.dragSelectsCells)
        #expect(view.perform(.toggleDragSelectsCells))
        #expect(view.dragSelectsCells)
        finish(window)
    }

    // MARK: Copy

    @Test func anOrdinarySelectionCopiesAsItAlwaysHas() {
        let (window, view) = host(Self.table)
        let line = (view.string as NSString).range(of: "| apple |     3 |      |")
        view.setSelectedRange(line)
        #expect(copied(view) == "| apple |     3 |      |")
        view.setSelectedRange(NSRange(location: location(of: "pple", in: view), length: 3))
        #expect(copied(view) == "ppl")
        finish(window)
    }

    @Test func aBlockIsForgottenOnceTheSelectionChanges() {
        let (window, view) = host(Self.table, separator: .comma)
        view.setSelectedRange(NSRange(location: location(of: "apple", in: view), length: 0))
        #expect(view.selectInTable(.row))
        #expect(view.intendedTableBlock != nil)
        let cells = view.selectedRanges
        view.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(view.intendedTableBlock == nil)
        // The same cells selected by hand are the two with text.
        view.setSelectedRanges(cells, affinity: .downstream, stillSelecting: false)
        #expect(copied(view) == "apple,3")
        finish(window)
    }

    @Test func deletingSelectedCellsEmptiesThem() {
        let (window, view) = host(Self.table)
        view.setSelectedRange(NSRange(location: location(of: "12", in: view), length: 0))
        #expect(view.selectInTable(.column))
        view.deleteBackward(nil)
        #expect(view.string == "Counts:\n| name  |  | note |\n| ----- | ----: | ---- |\n| apple |      |      |\n| pear  |     | ripe |\nafter\n")
        finish(window)
    }

    // MARK: Drag Selects Cells

    @Test func aClickInATableIsOrdinaryUnlessTheModeIsOn() {
        let (window, view) = host(Self.table)
        #expect(!view.tableMouseDown(at: location(of: "apple", in: view)))
        #expect(view.tableDrag == nil)
        view.dragSelectsCells = true
        #expect(!view.tableMouseDown(at: 2), "outside a table")
        #expect(!view.tableMouseDown(at: location(of: "after", in: view)))
        finish(window)
    }

    @Test func aClickPutsTheCaretAndADragSelectsCells() {
        let (window, view) = host(Self.table, dragSelectsCells: true)
        let start = location(of: "apple", in: view) + 2
        #expect(view.tableMouseDown(at: start))
        #expect(view.selectedRange() == NSRange(location: start, length: 0))
        // Not yet off the character it began on: still a click.
        view.tableMouseDragged(to: start)
        #expect(view.selectedRange() == NSRange(location: start, length: 0))
        view.tableMouseDragged(to: start + 1)
        #expect(selected(view) == ["apple"])
        view.tableMouseDragged(to: location(of: "12", in: view))
        #expect(selected(view) == ["apple", "3", "pear", "12"])
        // Back to where it began: the cell it began in, not what it had.
        view.tableMouseDragged(to: start)
        #expect(selected(view) == ["apple"])
        view.tableMouseDragged(to: location(of: "12", in: view))
        // Out of the table: what was selected stays.
        view.tableMouseDragged(to: location(of: "after", in: view) + 2)
        #expect(selected(view) == ["apple", "3", "pear", "12"])
        // Back, and up over the rule to the header.
        view.tableMouseDragged(to: location(of: "----:", in: view))
        #expect(selected(view) == ["name", "count", "apple", "3"])
        #expect(copied(view) == "name\tcount\napple\t3")
        finish(window)
    }

    @Test func aDoubleClickSelectsTheCellAndAShiftClickExtendsFromTheAnchor() {
        let (window, view) = host(Self.table, dragSelectsCells: true)
        #expect(view.tableMouseDown(at: location(of: "ripe", in: view) + 1, clicks: 2))
        #expect(selected(view) == ["ripe"])
        #expect(view.tableMouseDown(at: location(of: "count", in: view), extending: true))
        #expect(selected(view) == ["count", "note", "3", "12", "ripe"])
        #expect(copied(view) == "count\tnote\n3\t\n12\tripe")
        // Again from the same anchor.
        #expect(view.tableMouseDown(at: location(of: "pear", in: view), extending: true))
        #expect(selected(view) == ["pear", "12", "ripe"])
        finish(window)
    }

    @Test func aChangeOfTextEndsADrag() {
        let (window, view) = host(Self.table, dragSelectsCells: true)
        #expect(view.tableMouseDown(at: location(of: "ripe", in: view)))
        view.insertText("x", replacementRange: NSRange(location: 0, length: 0))
        #expect(view.tableDrag == nil)
        view.tableMouseDragged(to: location(of: "name", in: view))
        #expect(view.selectedRanges.count == 1)
        #expect(view.tableMouseDown(at: location(of: "ripe", in: view)))
        view.load("short")
        #expect(view.tableDrag == nil)
        view.tableMouseDragged(to: 3)
        #expect(view.selectedRange().length == 0)
        finish(window)
    }

    @Test func aCapturedClickGivesTheEditorTheKeyboard() throws {
        let (window, view) = host(Self.table, dragSelectsCells: true)
        view.layoutSubtreeIfNeeded()
        window.makeFirstResponder(nil)
        #expect(window.firstResponder !== view)
        let screen = view.firstRect(forCharacterRange: NSRange(location: location(of: "apple", in: view), length: 1), actualRange: nil)
        let point = window.convertPoint(fromScreen: NSPoint(x: screen.midX, y: screen.midY))
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                   context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        view.mouseDown(with: down)
        #expect(view.tableDrag != nil)
        #expect(window.firstResponder === view)
        view.mouseUp(with: down)
        finish(window)
    }

    @Test func mouseEventsReachTheTableCode() throws {
        let (window, view) = host(Self.table, dragSelectsCells: true)
        view.layoutSubtreeIfNeeded()
        func event(_ type: NSEvent.EventType, at substring: String, clicks: Int = 1) throws -> NSEvent {
            let screen = view.firstRect(forCharacterRange: NSRange(location: location(of: substring, in: view), length: 1), actualRange: nil)
            let point = window.convertPoint(fromScreen: NSPoint(x: screen.midX, y: screen.midY))
            return try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                   context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
        }
        view.mouseDown(with: try event(.leftMouseDown, at: "apple"))
        #expect(view.tableDrag != nil)
        view.mouseDragged(with: try event(.leftMouseDragged, at: "12"))
        #expect(selected(view) == ["apple", "3", "pear", "12"])
        view.mouseUp(with: try event(.leftMouseUp, at: "12"))
        #expect(view.tableDrag == nil)
        #expect(selected(view) == ["apple", "3", "pear", "12"])
        finish(window)
    }
}
