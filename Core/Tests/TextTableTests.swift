import Foundation
import Testing
@testable import BoopstashCore

@Suite struct TextTableTests {
    static let markdown = """
    Counts:

    | name  | count | note |
    | ----- | ----: | ---- |
    | apple |     3 |      |
    | pear  |    12 | ripe |

    after
    """

    static let tabs = "name\tcount\napple\t3\npear\t12\n"

    func table(_ text: String, at substring: String) -> TextTable? {
        TextTable.containing((text as NSString).range(of: substring).location, in: text)
    }

    func strings(_ ranges: [NSRange], in text: String) -> [String] {
        ranges.map { (text as NSString).substring(with: $0) }
    }

    func cells(_ table: TextTable?, in text: String) -> [[String]]? {
        table?.rows.map { row in row.map { (text as NSString).substring(with: $0.content) } }
    }

    // MARK: Finding

    @Test func aMarkdownTableIsItsHeaderAndTheRowsUnderItsRule() {
        let text = Self.markdown
        let table = table(text, at: "apple")
        #expect(table?.kind == .markdown)
        #expect(cells(table, in: text) == [["name", "count", "note"], ["apple", "3", ""], ["pear", "12", "ripe"]])
        #expect(table?.columnCount == 3)
        #expect(table.map { (text as NSString).substring(with: $0.range) } == String(text.dropFirst("Counts:\n\n".count).dropLast("\nafter".count)))
    }

    @Test func theSameTableIsFoundFromAnyOfItsLines() {
        let text = Self.markdown
        let expected = table(text, at: "apple")
        #expect(expected != nil)
        for anchor in ["| name", "| -----", "ripe |"] {
            #expect(table(text, at: anchor) == expected)
        }
        #expect(table(text, at: "Counts") == nil)
        #expect(table(text, at: "after") == nil)
        #expect(TextTable.containing(-1, in: text) == nil)
        #expect(TextTable.containing((text as NSString).length + 1, in: text) == nil)
    }

    @Test func pipesWithoutARuleAreNoTable() {
        #expect(table("a | b\nc | d\n", at: "c") == nil)
        // A rule needs a header with as many cells above it.
        #expect(table("| a | b | c |\n| --- | --- |\n| 1 | 2 |\n", at: "1") == nil)
        #expect(table("| --- | --- |\n| 1 | 2 |\n", at: "1") == nil)
    }

    @Test func aLineWithAPipeAboveTheHeaderIsNotTheTables() {
        let text = "use a | b here\n| a | b |\n|---|---|\n| 1 | 2 |"
        #expect(cells(table(text, at: "1"), in: text) == [["a", "b"], ["1", "2"]])
        #expect(table(text, at: "use") == nil)
    }

    @Test func aRuleThatFitsNoHeaderDoesNotHideATableUnderIt() {
        let text = "a | b | c\n| --- |\n| h1 | h2 |\n| --- | --- |\n| 1 | 2 |\n"
        #expect(cells(table(text, at: "1"), in: text) == [["h1", "h2"], ["1", "2"]])
        #expect(table(text, at: "h1") == table(text, at: "1"))
        #expect(table(text, at: "a | b") == nil)
        #expect(table(text, at: "| --- |\n| h1") == nil)
    }

    @Test func rowsNeedNoOuterPipesAndMayBeShortOrLong() {
        let text = "a | b\n--- | ---\n1\\|2 | 3 | 4\n | \n"
        let table = table(text, at: "3")
        #expect(cells(table, in: text) == [["a", "b"], ["1\\|2", "3", "4"], [""]])
        #expect(table?.columnCount == 3)
    }

    @Test func aPipeInACodeSpanSeparatesAsOnGitHub() {
        let text = "| a | b |\n|---|---|\n| `x|y` | 2 |\n"
        #expect(cells(table(text, at: "2"), in: text)?.last == ["`x", "y`", "2"])
    }

    @Test func linesKeepTheirTerminators() {
        let text = "| a | b |\r\n|---|---|\r\n| 1 | 2 |\r\nafter"
        #expect(cells(table(text, at: "1"), in: text) == [["a", "b"], ["1", "2"]])
        let unterminated = "| a | b |\n|---|---|\n| 1 | 2 |"
        let table = table(unterminated, at: "1")
        #expect(table?.position(of: (unterminated as NSString).length)?.row == 1)
    }

    @Test func tabSeparatedLinesAreATable() {
        let text = "intro\n" + Self.tabs + "outro"
        let table = table(text, at: "apple")
        #expect(table?.kind == .tabSeparated)
        #expect(cells(table, in: text) == [["name", "count"], ["apple", "3"], ["pear", "12"]])
        #expect(self.table(text, at: "intro") == nil)
        #expect(self.table(text, at: "outro") == nil)
    }

    @Test func tabSeparatedCellsKeepTheirSpacesAndEmptyFields() {
        let text = "\ta b \t\nx\t\ty"
        #expect(cells(table(text, at: "x"), in: text) == [["", "a b ", ""], ["x", "", "y"]])
    }

    @Test func linesOnlyIndentedWithTabsAreNoTable() {
        #expect(table("\tlet a = 1\n\t\tlet b = 2\n", at: "let b") == nil)
        #expect(table("no tabs here", at: "tabs") == nil)
    }

    // MARK: Positions and blocks

    @Test func aLocationBelongsToTheCellItIsInOrBeside() throws {
        let text = Self.markdown
        let table = try #require(table(text, at: "apple"))
        let ns = text as NSString
        func position(_ substring: String, offset: Int = 0) -> [Int]? {
            table.position(of: ns.range(of: substring).location + offset).map { [$0.row, $0.column] }
        }
        #expect(position("apple", offset: 2) == [1, 0])
        #expect(position("| apple") == [1, 0], "in front of the row's first pipe")
        #expect(position("apple |", offset: 6) == [1, 0], "on a separator: the cell before it")
        #expect(position("apple |", offset: 7) == [1, 1])
        #expect(position("ripe |", offset: 5) == [2, 2], "on the row's last pipe")
        #expect(position("ripe |", offset: 6) == [2, 2], "on the line's terminator")
        #expect(position("ripe |", offset: 7) == nil, "the line after the table")
        #expect(position("----:") == [0, 1], "the rule counts as the header")
        #expect(position("after") == nil)
        #expect(position("Counts") == nil)
    }

    @Test func aBlockCoversEverySelectedRange() throws {
        let text = Self.markdown
        let table = try #require(table(text, at: "apple"))
        let ns = text as NSString
        let caret = NSRange(location: ns.range(of: "apple").location, length: 0)
        #expect(table.block(covering: [caret]) == .init(rows: 1...1, columns: 0...0))
        let drag = NSRange(location: ns.range(of: "pple").location, length: ns.range(of: "12").location - ns.range(of: "pple").location + 1)
        #expect(table.block(covering: [drag]) == .init(rows: 1...2, columns: 0...1))
        #expect(table.block(covering: [caret, ns.range(of: "ripe")]) == .init(rows: 1...2, columns: 0...2))
        #expect(table.block(covering: [ns.range(of: "apple |")]) == .init(rows: 1...1, columns: 0...0), "ending on the separator")
        #expect(table.block(covering: [caret, ns.range(of: "after")]) == nil)
        #expect(table.block(covering: []) == nil)
    }

    @Test func rowsColumnsAndTheWholeTable() throws {
        let text = Self.markdown
        let table = try #require(table(text, at: "apple"))
        let cell = TextTable.Block(rows: 1...1, columns: 1...1)
        #expect(strings(table.ranges(in: cell), in: text) == ["3"])
        #expect(strings(table.ranges(in: table.rows(of: cell)), in: text) == ["apple", "3"], "an empty cell has nothing to select")
        #expect(strings(table.ranges(in: table.columns(of: cell)), in: text) == ["count", "3", "12"])
        #expect(strings(table.ranges(in: table.whole), in: text) == ["name", "count", "note", "apple", "3", "pear", "12", "ripe"])
    }

    @Test func theCaretGoesToTheEndOfACellsText() throws {
        let text = Self.markdown
        let table = try #require(table(text, at: "apple"))
        let ns = text as NSString
        #expect(table.caret(row: 2, column: 2) == NSMaxRange(ns.range(of: "ripe")))
        #expect(table.caret(row: 1, column: 2) == ns.range(of: "3 | ").location + 4, "an empty cell: after its padding")
        #expect(table.caret(row: 1, column: 9) == table.caret(row: 1, column: 2))
        #expect(table.caret(row: 9, column: 0) == nil)
    }

    // MARK: Copying

    @Test func oneColumnCopiesACellPerLine() throws {
        let text = Self.markdown
        let table = try #require(table(text, at: "apple"))
        let column = table.columns(of: .init(rows: 1...1, columns: 1...1))
        #expect(table.text(of: column, in: text, separator: .tab) == "count\n3\n12")
        #expect(table.text(of: column, in: text, separator: .comma) == "count\n3\n12")
        let notes = table.columns(of: .init(rows: 1...1, columns: 2...2))
        #expect(table.text(of: notes, in: text, separator: .tab) == "note\n\nripe", "an empty cell is an empty line")
    }

    @Test func severalColumnsAreJoinedByTheSeparator() throws {
        let text = Self.markdown
        let table = try #require(table(text, at: "apple"))
        #expect(table.text(of: table.whole, in: text, separator: .tab) == "name\tcount\tnote\napple\t3\t\npear\t12\tripe")
        #expect(table.text(of: .init(rows: 1...2, columns: 0...1), in: text, separator: .comma) == "apple,3\npear,12")
    }

    @Test func fieldsAreQuotedAndUnescapedAsTheirSeparatorNeeds() throws {
        let text = "| a | b |\n|---|---|\n| x, y | say \"hi\" |\n| p\\|q | r\ts |\n| only |\n"
        let table = try #require(table(text, at: "only"))
        let body = TextTable.Block(rows: 1...3, columns: 0...1)
        #expect(table.text(of: body, in: text, separator: .comma) == "\"x, y\",\"say \"\"hi\"\"\"\np|q,r\ts\nonly,")
        #expect(table.text(of: body, in: text, separator: .tab) == "x, y\tsay \"hi\"\np|q\tr s\nonly\t")
        #expect(table.text(of: .init(rows: 1...2, columns: 0...0), in: text, separator: .comma) == "x, y\np|q", "one column is never quoted")
    }

    @Test func tabSeparatedTextCopiesWithEitherSeparator() throws {
        let text = Self.tabs
        let table = try #require(table(text, at: "apple"))
        #expect(table.text(of: table.whole, in: text, separator: .comma) == "name,count\napple,3\npear,12")
        #expect(table.text(of: table.columns(of: .init(rows: 0...0, columns: 0...0)), in: text, separator: .tab) == "name\napple\npear")
        let padded = "a\t b\nc\td"
        #expect(TextTable.containing(0, in: padded)?.text(of: .init(rows: 0...0, columns: 0...1), in: padded, separator: .comma) == "a,\" b\"")
    }

    @Test func onlyASelectionOfWholeCellsCopiesAsATable() throws {
        let text = Self.markdown
        let table = try #require(table(text, at: "apple"))
        let ns = text as NSString
        let column = table.ranges(in: table.columns(of: .init(rows: 0...0, columns: 0...0)))
        #expect(TextTable.copyText(text, selections: column, separator: .tab) == "name\napple\npear")
        #expect(TextTable.copyText(text, selections: column.reversed(), separator: .tab) == "name\napple\npear", "in any order")
        // A row whose last cell is empty: its text is selected without
        // that cell, and copied with it when the row is what was meant.
        let block = table.rows(of: .init(rows: 1...1, columns: 0...0))
        let row = table.ranges(in: block)
        #expect(TextTable.copyText(text, selections: row, separator: .comma) == "apple,3")
        #expect(TextTable.copyText(text, selections: row, intended: block, separator: .comma) == "apple,3,")
        // What was meant counts only while it is what is selected.
        #expect(TextTable.copyText(text, selections: column, intended: block, separator: .tab) == "name\napple\npear")
        #expect(TextTable.copyText(text, selections: row, intended: .init(rows: 1...1, columns: 0...7), separator: .comma) == "apple,3")
        #expect(TextTable.copyText(text, selections: [ns.range(of: "ppl")], intended: block, separator: .tab) == nil)
        #expect(TextTable.copyText(text, selections: [ns.range(of: "ripe")], separator: .tab) == "ripe")

        #expect(TextTable.copyText(text, selections: [ns.range(of: "ppl")], separator: .tab) == nil, "part of a cell")
        #expect(TextTable.copyText(text, selections: [ns.range(of: "apple |")], separator: .tab) == nil, "more than the cell")
        #expect(TextTable.copyText(text, selections: [ns.range(of: "apple"), ns.range(of: "12")], separator: .tab) == nil, "not the whole rectangle")
        #expect(TextTable.copyText(text, selections: [ns.range(of: "Counts")], separator: .tab) == nil)
        #expect(TextTable.copyText(text, selections: [NSRange(location: ns.range(of: "apple").location, length: 0)], separator: .tab) == nil)
        #expect(TextTable.copyText(text, selections: [], separator: .tab) == nil)
    }
}
