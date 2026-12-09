import Foundation
import Testing
@testable import BoopstashCore

/// Clean Up Pasted Text (#244). Every fixture is synthetic.
@Suite struct PastedTextCleanupTests {
    func clean(_ text: String) -> String { PastedTextCleanup.clean(text) }

    static let boxTable = """
    ┌──────┬───────┐
    │ Name │ Count │
    ├──────┼───────┤
    │ ant  │ 1     │
    │ bee  │ 22    │
    └──────┴───────┘
    """

    static let markdownTable = """
    | Name | Count |
    | --- | --- |
    | ant | 1 |
    | bee | 22 |
    """

    static let ruledTable = """
    +------+-------+
    | Name | Count |
    +------+-------+
    | ant  | 1     |
    +------+-------+
    """

    static let ruledTableInMarkdown = "| Name | Count |\n| --- | --- |\n| ant | 1 |"

    // MARK: Escape codes

    @Test func coloursAndCursorCodesAreRemoved() {
        let e = "\u{1B}"
        #expect(PastedTextCleanup.removingEscapeCodes("\(e)[1;31mred\(e)[0m and \(e)[38;5;208morange\(e)[m") == "red and orange")
        #expect(PastedTextCleanup.removingEscapeCodes("\(e)[2K\(e)[1Gline\(e)[?25h") == "line")
        #expect(PastedTextCleanup.removingEscapeCodes("\(e)7saved\(e)8 \(e)(Bascii") == "saved ascii")
        #expect(PastedTextCleanup.removingEscapeCodes("\u{9B}32mgreen\u{9B}0m") == "green")
    }

    @Test func titlesAndHyperlinksAreRemovedButNotTheirText() {
        let e = "\u{1B}"
        #expect(PastedTextCleanup.removingEscapeCodes("\(e)]0;window title\u{07}prompt$") == "prompt$")
        #expect(PastedTextCleanup.removingEscapeCodes("\(e)]8;;https://example.com\(e)\\link\(e)]8;;\(e)\\ after") == "link after")
    }

    @Test func theOneCharacterFormsOfOSCAndSTCount() {
        let e = "\u{1B}"
        #expect(PastedTextCleanup.removingEscapeCodes("\(e)]0;title\u{9C}prompt$") == "prompt$")
        #expect(PastedTextCleanup.removingEscapeCodes("\u{9D}8;;https://example.com\u{9C}link\u{9D}8;;\(e)\\ after") == "link after")
        #expect(PastedTextCleanup.removingEscapeCodes("\u{9D}0;never closed\nnext") == "0;never closed\nnext")
    }

    @Test func anUnfinishedTitleStopsAtItsLine() {
        #expect(PastedTextCleanup.removingEscapeCodes("\u{1B}]0;never closed\nnext line") == "0;never closed\nnext line")
    }

    @Test(arguments: ["\n", "\r", "\u{85}", "\u{2028}", "\u{2029}"])
    func anUnfinishedTitleStopsAtEveryLineEnding(_ ending: String) {
        #expect(PastedTextCleanup.removingEscapeCodes("\u{1B}]0;open\(ending)keep\u{07}") == "0;open\(ending)keep\u{07}")
    }

    @Test func bracketsThatAreNotEscapesStay() {
        let text = "array[0m] and [31m are text\r\nso is this"
        #expect(PastedTextCleanup.removingEscapeCodes(text) == text)
    }

    /// An ESC or a one-character CSI that starts no sequence is removed
    /// alone, and what follows it stays.
    @Test func aStrayEscapeIsRemovedAlone() {
        #expect(PastedTextCleanup.removingEscapeCodes("a\u{1B} │ b\u{1B}") == "a │ b")
        #expect(PastedTextCleanup.removingEscapeCodes("a\u{9B} │ \u{9B}3 é") == "a │ 3 é")
    }

    /// The text a removal leaves next to a stray ESC was never a sequence.
    @Test func whatARemovalUncoversIsText() {
        #expect(PastedTextCleanup.removingEscapeCodes("\u{1B}\u{1B}[0m[1mx") == "[1mx")
    }

    // MARK: Indent

    @Test func aSharedIndentIsRemovedAndRelativeIndentKept() {
        #expect(PastedTextCleanup.removingCommonIndent("  one\n    two\n  three\n") == "one\n  two\nthree\n")
    }

    @Test func blankLinesDoNotDecideTheIndent() {
        #expect(PastedTextCleanup.removingCommonIndent("  one\n\n \n    two") == "one\n\n\n  two")
    }

    @Test func tabsAndSpacesShareOnlyWhatIsWrittenTheSame() {
        #expect(PastedTextCleanup.removingCommonIndent("\tone\n\t\ttwo") == "one\n\ttwo")
        #expect(PastedTextCleanup.removingCommonIndent("\t one\n\t  two") == "one\n two")
        let mixed = "\tone\n    two"
        #expect(PastedTextCleanup.removingCommonIndent(mixed) == mixed, "a tab and four spaces share nothing")
    }

    @Test func textWithAnUnindentedLineIsLeftAlone() {
        let text = "one\n  two\n    three"
        #expect(PastedTextCleanup.removingCommonIndent(text) == text)
    }

    @Test func aFenceBehindAGutterKeepsItsRelativeIndent() {
        let text = "  before\n  ```swift\n  func f() {\n      return\n  }\n  ```\n"
        #expect(clean(text) == "before\n```swift\nfunc f() {\n    return\n}\n```\n")
    }

    // MARK: Trailing whitespace

    @Test func trailingSpacesAndTabsAreRemoved() {
        #expect(PastedTextCleanup.removingTrailingWhitespace("one  \ntwo\t \n   \nthree") == "one\ntwo\n\nthree")
        #expect(PastedTextCleanup.removingTrailingWhitespace("  kept in front  ") == "  kept in front")
    }

    @Test func lineEndingsSurvive() {
        #expect(PastedTextCleanup.removingTrailingWhitespace("a \r\nb\t\rc \u{2028}d ") == "a\r\nb\rc\u{2028}d")
        #expect(clean("  a \r\n  b \r\n") == "a\r\nb\r\n")
    }

    // MARK: Tables

    @Test func aBoxDrawingTableBecomesAMarkdownTable() {
        #expect(clean(Self.boxTable) == Self.markdownTable)
    }

    @Test func aTableRuledBetweenEveryRow() {
        let table = """
        ┏━━━━━━┳━━━━━━━┓
        ┃ Name ┃ Count ┃
        ┡━━━━━━╇━━━━━━━┩
        │ ant  │ 1     │
        ├──────┼───────┤
        │ bee  │ 22    │
        └──────┴───────┘
        """
        #expect(clean(table) == Self.markdownTable)
    }

    @Test func anASCIITableBecomesAMarkdownTable() {
        let table = """
        +------+-------+
        | Name | Count |
        +======+=======+
        | ant  | 1     |
        | bee  | 22    |
        +------+-------+
        """
        #expect(clean(table) == Self.markdownTable)
    }

    @Test func aTableWithoutOuterBorders() {
        let table = """
         Name | Count
        ------+-------
         ant  |     1
              |    22
        """
        #expect(clean(table) == "| Name | Count |\n| --- | --- |\n| ant | 1 |\n|  | 22 |")
    }

    @Test func aBoxTableWithoutOuterBorders() {
        #expect(clean(" Name │ Count\n──────┼───────\n ant  │     1\n bee  │    22\n") == Self.markdownTable + "\n")
    }

    @Test func aTableWithoutAHeaderRuleTakesItsFirstRowAsTheHeader() {
        let table = "┌───┬───┐\n│ a │ b │\n│ c │ d │\n└───┴───┘\n"
        #expect(clean(table) == "| a | b |\n| --- | --- |\n| c | d |\n")
    }

    @Test func raggedRowsArePaddedAndAnEmptyCellStaysEmpty() {
        let table = """
        +---+---+---+
        | a | b | c |
        +---+---+---+
        | 1 |   | 3 |
        | 4 | 5 |
        | 6 | 7 | 8 | 9 |
        +---+---+---+
        """
        #expect(clean(table) == """
        | a | b | c |  |
        | --- | --- | --- | --- |
        | 1 |  | 3 |  |
        | 4 | 5 |  |  |
        | 6 | 7 | 8 | 9 |
        """)
    }

    @Test func aCellWrappedOverSeveralLinesIsJoinedWithASpace() {
        let table = """
        ┌──────┬────────────┐
        │ Name │ Notes      │
        ├──────┼────────────┤
        │ ant  │ small and  │
        │      │ quite busy │
        ├──────┼────────────┤
        │ bee  │ flies      │
        ├──────┼────────────┤
        │ cow  │ walks      │
        └──────┴────────────┘
        """
        #expect(clean(table) == """
        | Name | Notes |
        | --- | --- |
        | ant | small and quite busy |
        | bee | flies |
        | cow | walks |
        """)
    }

    /// A header rule and a totals rule do not make a table ruled between
    /// every row: a body row without a name is a row.
    @Test func aRowWithoutANameAboveATotalsRuleStaysARow() {
        let table = "+------+-----+\n| item | qty |\n+------+-----+\n| ant  | 1   |\n|      | 22  |\n+------+-----+\n| all  | 23  |\n+------+-----+"
        #expect(clean(table) == "| item | qty |\n| --- | --- |\n| ant | 1 |\n|  | 22 |\n| all | 23 |")
        // Nor do several ruled sections when one has a row that starts with text.
        let sections = "+---+---+\n| a | b |\n+---+---+\n| c | 1 |\n|   | 2 |\n+---+---+\n| d | 3 |\n| e | 4 |\n+---+---+\n| f | 5 |\n+---+---+"
        #expect(clean(sections) == "| a | b |\n| --- | --- |\n| c | 1 |\n|  | 2 |\n| d | 3 |\n| e | 4 |\n| f | 5 |")
    }

    @Test func aHeaderWrappedOverTwoLinesIsOneRow() {
        let table = """
        +-------+-------+
        | First | Total |
        | name  |       |
        +-------+-------+
        | ant   | 1     |
        | bee   |       |
        +-------+-------+
        """
        #expect(clean(table) == "| First name | Total |\n| --- | --- |\n| ant | 1 |\n| bee |  |")
    }

    /// With every cell filled, the lines above the first inner rule are
    /// rows: a box with no header and a rule above its last row.
    @Test func rowsAboveARuleAreNotAHeaderWithoutEvidence() {
        let table = "┌───┬───┐\n│ a │ 1 │\n│ b │ 2 │\n├───┼───┤\n│ c │ 3 │\n└───┴───┘"
        #expect(clean(table) == "| a | 1 |\n| --- | --- |\n| b | 2 |\n| c | 3 |")
    }

    /// Under a header rule alone, a row with an empty cell is a row, not
    /// the rest of the one above; so is each row of a body that sits
    /// between two rules with every cell filled (a totals row under it).
    @Test func rowsAreNotMergedWithoutEvidence() {
        let table = """
        +------+-----+
        | item | qty |
        +------+-----+
        | ant  | 1   |
        | bee  | 2   |
        +------+-----+
        | all  | 3   |
        +------+-----+
        """
        #expect(clean(table) == "| item | qty |\n| --- | --- |\n| ant | 1 |\n| bee | 2 |\n| all | 3 |")
    }

    /// A body above a totals rule: a row with a name and no value is a
    /// row, not the rest of the one above.
    @Test func aRowWithAnEmptyCellAboveATotalsRuleStaysARow() {
        let table = """
        +------+-----+
        | item | qty |
        +------+-----+
        | ant  | 1   |
        | bee  |     |
        +------+-----+
        | all  | 1   |
        +------+-----+
        """
        #expect(clean(table) == "| item | qty |\n| --- | --- |\n| ant | 1 |\n| bee |  |\n| all | 1 |")
    }

    @Test func anEmptyRowBetweenRowsStaysAndPaddingGoes() {
        let table = "+---+---+\n| a | b |\n+---+---+\n|   |   |\n| c | d |\n|   |   |\n+---+---+"
        #expect(clean(table) == "| a | b |\n| --- | --- |\n|  |  |\n| c | d |")
        // An empty row is not evidence of a table.
        let box = "+---+---+\n| a | b |\n|   |   |\n+---+---+"
        #expect(clean(box) == box)
    }

    @Test func aPipeInACellIsEscaped() {
        let table = "┌─────┬────────┐\n│ op  │ means  │\n├─────┼────────┤\n│ a|b │ a or b │\n└─────┴────────┘"
        #expect(clean(table) == "| op | means |\n| --- | --- |\n| a\\|b | a or b |")
    }

    @Test func proseAroundATableStaysWhereItIs() {
        let text = "Here are the counts:\n\(Self.boxTable)\nThat is all.\n"
        #expect(clean(text) == "Here are the counts:\n\(Self.markdownTable)\nThat is all.\n")
    }

    @Test func aTableKeepsCRLF() {
        let table = Self.boxTable.replacingOccurrences(of: "\n", with: "\r\n") + "\r\nafter\r\n"
        #expect(clean(table) == Self.markdownTable.replacingOccurrences(of: "\n", with: "\r\n") + "\r\nafter\r\n")
    }

    @Test func aTableIndentedUnderProseKeepsThatIndent() {
        let text = "Counts:\n  ┌───┬───┐\n  │ a │ b │\n  │ c │ d │\n  └───┴───┘\n"
        #expect(clean(text) == "Counts:\n  | a | b |\n  | --- | --- |\n  | c | d |\n")
    }

    @Test func aTableBehindColourCodesAndAGutter() {
        let e = "\u{1B}"
        let text = "  \(e)[2m┌───┬───┐\(e)[0m  \n  \(e)[2m│\(e)[0m \(e)[1ma\(e)[0m \(e)[2m│\(e)[0m b \(e)[2m│\(e)[0m\n  │ c │ d │\n  └───┴───┘\n"
        #expect(clean(text) == "| a | b |\n| --- | --- |\n| c | d |\n")
    }

    @Test func aTableInsideACodeFenceIsLeftAlone() {
        for fence in ["```", "~~~~"] {
            let text = "\(fence)text\n\(Self.boxTable)\n\(fence)\n"
            #expect(clean(text) == text)
        }
        // A shorter run of the marker does not close the fence, and an
        // unclosed fence runs to the end.
        let long = "````\n```\n\(Self.boxTable)\n"
        #expect(clean(long) == long)
    }

    /// A selection knows whether it starts inside a fence.
    @Test func aSelectionInsideACodeFenceKeepsItsTables() {
        let before = "intro\n```text\n"
        let note = before + Self.boxTable + "\n```\n" + Self.boxTable + "\n"
        let ns = note as NSString
        let inside = NSRange(location: (before as NSString).length, length: (Self.boxTable as NSString).length)
        #expect(PastedTextCleanup.outputs(fullText: note, selections: [inside]) == [Self.boxTable])
        // From inside the fence to the end: only the table after it.
        let toEnd = NSRange(location: inside.location, length: ns.length - inside.location)
        #expect(PastedTextCleanup.outputs(fullText: note, selections: [toEnd]) == [Self.boxTable + "\n```\n" + Self.markdownTable + "\n"])
        // After the fence has closed, and with no selection.
        let after = ns.range(of: Self.boxTable, options: .backwards)
        #expect(PastedTextCleanup.outputs(fullText: note, selections: [NSRange(location: 3, length: 0), after]) == [Self.markdownTable])
        #expect(PastedTextCleanup.outputs(fullText: note, selections: [NSRange(location: 3, length: 0)]) == [PastedTextCleanup.clean(note)])
        #expect(PastedTextCleanup.clean(note) == before + Self.boxTable + "\n```\n" + Self.markdownTable + "\n")
    }

    @Test(arguments: [("- ", "  "), ("* ", "  "), ("12. ", "    "), ("> ", "> "), (">", ">"), ("> - ", ">   "), ("> > ", "> > "), ("  - ", "    ")])
    func aFenceInAListItemOrAQuoteIsAFence(_ container: String, _ pad: String) {
        let table = Self.boxTable.replacingOccurrences(of: "\n", with: "\n" + pad)
        let fenced = "\(container)```\n\(pad)\(table)\n\(pad)```\n"
        #expect(clean("intro\n" + fenced + Self.boxTable + "\n") == "intro\n" + fenced + Self.markdownTable + "\n")
    }

    /// A fence in a block quote ends where the quote does, closed or not.
    @Test func aFenceLeftOpenInAQuoteEndsWithTheQuote() {
        let quoted = "> ```\n> \(Self.boxTable.replacingOccurrences(of: "\n", with: "\n> "))\n"
        #expect(clean(quoted + "after\n" + Self.boxTable + "\n") == quoted + "after\n" + Self.markdownTable + "\n")
        #expect(clean(quoted + Self.boxTable + "\n") == quoted + Self.markdownTable + "\n")
        let note = quoted + Self.boxTable + "\n"
        let last = (note as NSString).range(of: Self.boxTable, options: .backwards)
        #expect(PastedTextCleanup.outputs(fullText: note, selections: [last]) == [Self.markdownTable])
    }

    /// Four columns further in than the opening line, the marker is a
    /// line of the code, and the fence is still open.
    @Test func aMarkerIndentedInsideAFenceDoesNotCloseIt() {
        let text = "```\n    ```\n\(Self.boxTable)\n```\n"
        #expect(clean(text) == text)
        let closed = "```\n   ```\n\(Self.boxTable)\n"
        #expect(clean(closed) == "```\n   ```\n\(Self.markdownTable)\n")
    }

    @Test func aTableAfterAClosedFenceIsConverted() {
        let text = "```\ncode\n```\n\(Self.boxTable)"
        #expect(clean(text) == "```\ncode\n```\n\(Self.markdownTable)")
    }

    @Test(arguments: [
        // Markdown already, with or without a border above it.
        "| a | b |\n| --- | --- |\n| c | d |\n",
        "+---+---+\n| a | b |\n|---|---|\n| c | d |\n",
        // One row is a box around text, not a table.
        "┌───┬───┐\n│ a │ b │\n└───┴───┘\n",
        // One cell per row is a panel.
        "╭──────────╮\n│ a note   │\n│ in a box │\n╰──────────╯\n",
        // No border line at all.
        "a | b\nc | d\ne | f\n",
        "│ a │ b │\n│ c │ d │\n",
        // `tree` output draws with the same characters.
        ".\n├── src\n│   ├── a.swift\n│   └── b.swift\n└── README.md\n",
        // Shell pipes, a rule, a diff.
        "cat x | sort | uniq\ngrep a | wc -l\n",
        "---\ntitle: x\n---\n",
        "--- a/file\n+++ b/file\n+--\n-| a | b |\n",
        // A diff that adds or removes a table, Markdown or ruled.
        "+---\n+| a | b |\n+| --- | --- |\n+| c | d |\n",
        "+---\n+| a | b |\n+| c | d |\n",
        "++---+---+\n+| a | b |\n+| c | d |\n++---+---+\n",
        "-+---+---+\n-| a | b |\n-| c | d |\n-+---+---+\n",
        "+ a | b\n+---+---\n+ c | d\n",
        // A diff that changes rows of a table without outer borders.
        " a | b\n-----+----\n- c | d\n+ e | f\n",
        "  a | b\n -----+----\n- c | d\n+ e | f\n   g | h\n",
        // A diff that removes rows of a table without outer borders.
        "- a | b\n-----+----\n- c | d\n- e | f\n",
        // A commit graph (jj log) where a branch merges back, and rows
        // open at the ends under a closed border.
        "│ ○  abc\n│ │  desc\n├─╯\n○  root\n",
        "┌───┬───┐\n a │ b\n c │ d\n└───┴───┘\n",
        // A line with a pipe straight above a table's border.
        "see a | b | c\n----+----\n c | d\n e | f\n",
    ])
    func whatIsNotConvincinglyATableIsLeftAlone(_ text: String) {
        #expect(clean(text) == text)
    }

    // MARK: A line with a pipe next to a table (#258)

    @Test func aLineWithAPipeAboveOrBelowAClosedTableStaysOutOfIt() {
        let above = "Output of `ls | wc`:\n"
        let below = "Counted with `sort | uniq -c`.\n"
        #expect(clean(above + Self.ruledTable + "\n") == above + Self.ruledTableInMarkdown + "\n")
        #expect(clean(Self.ruledTable + "\n" + below) == Self.ruledTableInMarkdown + "\n" + below)
        #expect(clean(above + Self.ruledTable + "\n" + below) == above + Self.ruledTableInMarkdown + "\n" + below)
        // The last line of the text, with no line ending of its own.
        #expect(clean(Self.ruledTable + "\nsee a | b") == Self.ruledTableInMarkdown + "\nsee a | b")
    }

    @Test func aLineWithABoxBarAboveOrBelowABoxTableStaysOutOfIt() {
        let text = "see a │ b\n\(Self.boxTable)\nand c │ d\n"
        #expect(clean(text) == "see a │ b\n\(Self.markdownTable)\nand c │ d\n")
    }

    /// The lines left out of the table are written back as they were, and
    /// the table keeps its own indent and line endings.
    @Test func theLinesLeftOutOfATableAreWrittenBackUnchanged() {
        let text = "note\t| x\r\n  +---+---+\r\n  | a | b |\r\n  | c | d |\r\n  +---+---+\r\nsee | y\r\n"
        #expect(PastedTextCleanup.convertingTables(text) == "note\t| x\r\n  | a | b |\r\n  | --- | --- |\r\n  | c | d |\r\nsee | y\r\n")
    }

    @Test(arguments: [
        // A closed row outside the borders is a row of the table, so the
        // block is one table or none.
        "+---+---+\n| a | b |\n| c | d |\n+---+---+\n| e | f |\nsee g | h\n",
        "| x | y |\nsee g | h\n+---+---+\n| a | b |\n| c | d |\n+---+---+\n",
        // Rows open at the ends have their header above the first border:
        // the lines outside the borders may be the table's own.
        "see a | b | c\n----+----\n c | d\n e | f\n----+----\n g | h\n",
        " a │ b │ x\n──────┼───────\n c │ d\n e │ f\n──────┼───────\n g │ h\n",
        // A Markdown table straight above a ruled one.
        "a | b\n---|---\n+---+---+\n| c | d |\n| e | f |\n+---+---+\n",
        // A line with a pipe between two tables.
        "+---+---+\n| a | b |\n| c | d |\n+---+---+\nsee g | h\n+---+---+\n| e | f |\n| i | j |\n+---+---+\n",
        // What is between the borders is still not a table.
        "see a | b\n+---+---+\n| a | b |\n+---+---+\n",
        "see a | b\n++---+---+\n+| a | b |\n+| c | d |\n++---+---+\n",
        // A diff whose changed rows stand outside the borders: what is
        // between the borders is the diff's context lines.
        "-| a | b |\n+| a | x |\n +---+---+\n | c | d |\n | e | f |\n +---+---+\n-| g | h |\n+| g | y |\n",
        " +---+---+\n | c | d |\n | e | f |\n +---+---+\n-| g | h |\n",
        "+| a | x |\n +---+---+\n | c | d |\n | e | f |\n +---+---+\n",
        "- | a | b |\n+ | a | x |\n  +---+---+\n  | c | d |\n  | e | f |\n  +---+---+\n",
        "-│ a │ b │\n+│ a │ x │\n ┌───┬───┐\n │ c │ d │\n │ e │ f │\n └───┴───┘\n",
    ])
    func aBlockWithLinesOutsideItsBordersIsStillLeftAloneWithoutEvidence(_ text: String) {
        #expect(clean(text) == text)
    }

    // MARK: A fence opener that reads as a row (#260)

    @Test func aFenceOpenerWithAPipeInItsInfoStringIsNotARow() {
        // One row above a border is not a table, and the fence is a fence.
        let text = "a | b\n----+----\n``` |\nc | d\n```\n"
        #expect(clean(text) == text)
        let twoRows = "a | b\n----+----\n``` |\nc | d\ne | f\n```\n"
        #expect(clean(twoRows) == twoRows)
    }

    @Test(arguments: ["``` |", "```sh | tee", "~~~ a|b", "~~~~ x | y", "- ``` |"])
    func aTableStraightAboveAFenceWithAPipeInItsInfoStringIsConverted(_ opener: String) {
        let fenced = "\(opener)\n g | h\n----+----\n i | j\n k | l\n"
        #expect(clean(" a | b\n----+----\n c | d\n e | f\n" + fenced) == "| a | b |\n| --- | --- |\n| c | d |\n| e | f |\n" + fenced)
        #expect(clean(Self.ruledTable + "\n" + fenced) == Self.ruledTableInMarkdown + "\n" + fenced)
        #expect(clean(Self.boxTable + "\n" + fenced) == Self.markdownTable + "\n" + fenced)
    }

    // MARK: The fence a selection starts in (#259)

    func range(of selected: String, after before: String) -> NSRange {
        NSRange(location: (before as NSString).length, length: (selected as NSString).length)
    }

    /// A marker four columns in is a line of the code. It must stay one
    /// when the selection's shared indent is removed and it stands at the
    /// selection's first column.
    @Test func aSelectionKeepsTheFenceItStartsInWhenItsIndentIsRemoved() {
        let before = "```\n"
        let selected = "    ```\n    \(Self.boxTable.replacingOccurrences(of: "\n", with: "\n    "))\n"
        let note = before + selected + "```\n"
        #expect(clean(note) == note)
        #expect(PastedTextCleanup.outputs(fullText: note, selections: [range(of: selected, after: before)]) == ["```\n\(Self.boxTable)\n"])
    }

    /// The other way round: a real closing line in an indented selection
    /// still closes the fence, and the table after it is converted.
    @Test func aSelectionStillSeesItsFenceCloseWhenItsIndentIsRemoved() {
        let before = "  ```\n"
        let selected = "  code\n  ```\n  \(Self.boxTable.replacingOccurrences(of: "\n", with: "\n  "))\n"
        let note = before + selected
        #expect(clean(note) == "```\ncode\n```\n\(Self.markdownTable)\n")
        #expect(PastedTextCleanup.outputs(fullText: note, selections: [range(of: selected, after: before)]) == ["code\n```\n\(Self.markdownTable)\n"])
    }

    @Test func aSelectionSeesAFenceOpenedBehindAColourCode() {
        let before = "\u{1B}[31m```\u{1B}[0m\n"
        let note = before + Self.boxTable + "\n```\n"
        #expect(clean(note) == "```\n\(Self.boxTable)\n```\n")
        #expect(PastedTextCleanup.outputs(fullText: note, selections: [range(of: Self.boxTable, after: before)]) == [Self.boxTable])
        // A fence closed behind a colour code is closed.
        let closed = before + "code\n\u{1B}[31m```\u{1B}[0m\n"
        #expect(PastedTextCleanup.outputs(fullText: closed + Self.boxTable, selections: [range(of: Self.boxTable, after: closed)]) == [Self.markdownTable])
    }

    // MARK: A selection and the whole note agree (#244)

    /// Cleaning never changes a table inside a code fence, and cleaning a
    /// selection of whole lines gives those lines what cleaning the whole
    /// note gives them, apart from the indent the selection's lines share
    /// beyond the note's. `fenced` says the selection is all inside a
    /// fence; `before` and `after` hold no table outside a fence, so the
    /// whole note's lines can be counted.
    @Test(arguments: [
        // #259: the indent, the escape code, and both.
        ("```\n", "    ```\n    ┌───┬───┐\n    │ a │ b │\n    │ c │ d │\n    └───┴───┘\n", "```\n", true),
        ("\u{1B}[31m```\u{1B}[0m\n", "┌───┬───┐\n│ a │ b │\n│ c │ d │\n└───┴───┘\n", "```\n", true),
        ("  \u{1B}[2m~~~\u{1B}[0m\n", "      ~~~\n      +---+---+\n      | a | b |\n      | c | d |\n      +---+---+\n", "  ~~~\n", true),
        ("intro\n  ```\n", "  code\n  ```\n  +---+---+\n  | a | b |\n  | c | d |\n  +---+---+\n", "outro\n", false),
        // #260: a selection inside the fence such an opener starts, and
        // one that holds the opener.
        ("intro\n``` |\n", " a | b\n----+----\n c | d\n e | f\n", "```\n", true),
        ("intro\n", " a | b\n----+----\n x | y\n``` |\n c | d\n e | f\n", "```\noutro\n", false),
        ("intro\n", " a | b\n----+----\n c | d\n e | f\n~~~ x|y\n g | h\n----+----\n i | j\n k | l\n", "~~~\n", false),
        // #258: a line with a pipe next to a table, in a fence and out.
        ("~~~\n", "Output of `ls | wc`:\n+---+---+\n| a | b |\n| c | d |\n+---+---+\nsee e | f\n", "~~~\n", true),
        ("intro\n", "Output of `ls | wc`:\n+---+---+\n| a | b |\n| c | d |\n+---+---+\nsee e | f\n", "outro\n", false),
        ("> ```\n", "> see a │ b\n> ┌───┬───┐\n> │ a │ b │\n> │ c │ d │\n> └───┴───┘\n", "> ```\n", true),
    ])
    func aSelectionIsCleanedAsTheWholeNoteIs(_ before: String, _ selected: String, _ after: String, _ fenced: Bool) {
        let note = before + selected + after
        let output = PastedTextCleanup.outputs(fullText: note, selections: [range(of: selected, after: before)])
        let whole = PastedTextCleanup.lines(clean(note))
            .dropFirst(PastedTextCleanup.lines(before).count)
            .dropLast(PastedTextCleanup.lines(after).count)
        #expect(output == [PastedTextCleanup.removingCommonIndent(PastedTextCleanup.joined(Array(whole)))])
        let withoutTables = [PastedTextCleanup.Pass.escapeCodes, .commonIndent, .trailingWhitespace].reduce(selected) { $1.apply($0) }
        if fenced {
            #expect(output == [withoutTables], "a table inside a code fence is left alone")
        } else {
            #expect(output != [withoutTables], "the table outside the fence is converted")
        }
        // Cleaning what was cleaned changes nothing more.
        #expect(clean(clean(note)) == clean(note))
    }

    // MARK: Wrapped lines (#335)

    static let words = ["cache", "nightly", "target", "rebuilds", "input", "between", "keeps", "the", "job", "when", "every", "run", "drops", "only", "what", "changed"]

    /// Synthetic prose exactly `width` characters wide, `start` included.
    static func prose(_ width: Int, start: String = "") -> String {
        var text = start
        var index = start.count
        while true {
            let word = words[index % words.count]
            let space = text.isEmpty || text.hasSuffix(" ") ? "" : " "
            guard text.count + space.count + word.count <= width else { break }
            text += space + word
            index += 3
        }
        return text + String(repeating: "s", count: width - text.count)
    }

    /// A synthetic paragraph of `count` words on one line.
    static func paragraph(_ count: Int, from offset: Int = 0) -> String {
        (0..<count).map { words[(offset + $0 * 5) % words.count] }.joined(separator: " ")
    }

    /// What a terminal `width` columns wide shows of a paragraph: as many
    /// words on each line as fit, `first` in front of the first line and
    /// `gutter` in front of the others.
    static func wrapped(_ paragraph: String, width: Int, first: String = "", gutter: String = "") -> String {
        var lines: [String] = []
        var line = first
        var empty = true
        for word in paragraph.split(separator: " ") {
            if !empty, line.count + 1 + word.count > width {
                lines.append(line)
                line = gutter
                empty = true
            }
            line += (empty ? "" : " ") + word
            empty = false
        }
        return (lines + [line]).joined(separator: "\n")
    }

    /// The shape the report gave, built from made-up words at the widths
    /// measured there: no indent on the first line, a gutter of two
    /// spaces in front of the others, and a fourth line that with the
    /// fifth's first word is exactly as wide as the widest.
    static let reportedShape = [
        prose(34) + ":",
        prose(148, start: "  - name: "),
        prose(150, start: "  "),
        prose(142, start: "  "),
        prose(46, start: "  rebuild "),
    ]

    static let narrowExample = """
    The release needs two changes:
      - build-cache: the nightly job rebuilds every target even
      when nothing changed. It should keep the cache between runs
      and drop only what a changed input touches. A full rebuild
      stays available.
    """

    static let narrowExampleCleaned = """
    The release needs two changes:
    - build-cache: the nightly job rebuilds every target even when nothing changed. It should keep the cache between runs and drop only what a changed input touches. A full rebuild stays available.
    """

    @Test func theReportedShapeBecomesOneItemAtTheMargin() {
        let lines = Self.reportedShape
        #expect(lines.map(\.count) == [35, 148, 150, 142, 46])
        #expect(lines[3].count + 1 + "rebuild".count == 150, "the edge the slack is for")
        let item = lines.dropFirst().map { $0.dropFirst(2) }.joined(separator: " ")
        #expect(clean(lines.joined(separator: "\n") + "\n") == lines[0] + "\n" + item + "\n")
        #expect(item.hasPrefix("- name: "))
    }

    @Test func theNarrowExample() {
        #expect(clean(Self.narrowExample) == Self.narrowExampleCleaned)
        let crlf = Self.narrowExample.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n"
        #expect(clean(crlf) == Self.narrowExampleCleaned.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n")
    }

    /// Two breaks that are wraps beyond doubt, then the one measured: a
    /// line that with the next line's first word (`input`, five letters)
    /// reaches the widest line's 60 columns exactly, one column less, or
    /// one more.
    @Test(arguments: [(54, true), (53, false), (55, true)])
    func aBreakIsAWrapWhenTheNextWordWouldReachTheWidestLinesEnd(_ width: Int, _ wrap: Bool) {
        let lines = [Self.prose(60), Self.prose(60), Self.prose(width), "input drops"]
        let text = lines.joined(separator: "\n")
        let head = lines[..<3].joined(separator: " ")
        #expect(clean(text) == head + (wrap ? " " : "\n") + "input drops")
    }

    /// A paragraph with two such breaks shows the terminal's width, and a
    /// paragraph wrapped once is then joined too.
    @Test func aParagraphWrappedOnceIsJoinedWhenAnotherShowsTheWidth() {
        let once = [Self.prose(60), "the rest"], twice = [Self.prose(60), Self.prose(60), "the rest"]
        let text: String = [once.joined(separator: "\n"), "", twice.joined(separator: "\n"), ""].joined(separator: "\n")
        #expect(clean(text) == [once.joined(separator: " "), "", twice.joined(separator: " "), ""].joined(separator: "\n"))
    }

    /// A paragraph copied from behind the gutter: no indent on its first
    /// line, the gutter in front of the others.
    @Test func aParagraphWhoseFirstLineLostTheGutterIsJoined() {
        let paragraph = Self.paragraph(30)
        #expect(clean(Self.wrapped(paragraph, width: 60, gutter: "  ")) == paragraph)
    }

    /// Wrapped at a range of widths behind a gutter, text comes back as
    /// it was written: two paragraphs with a blank line between, then a
    /// list of several items, their wrapped lines at the gutter or under
    /// the item's text.
    @Test(arguments: [48, 57, 66, 80, 93, 120, 150], ["  ", "    "])
    func wrappedTextComesBackAsItWasWritten(_ width: Int, _ continuation: String) {
        let paragraphs = [Self.paragraph(45), Self.paragraph(62, from: 3)]
        let items = [Self.paragraph(38, from: 1), Self.paragraph(9, from: 2), Self.paragraph(51, from: 4)]
        let wrappedParagraphs: [String] = paragraphs.map { Self.wrapped($0, width: width, first: "  ", gutter: "  ") }
        let wrappedItems: [String] = items.map { Self.wrapped($0, width: width, first: "  - ", gutter: continuation) }
        let source: String = (wrappedParagraphs + ["  The changes:\n" + wrappedItems.joined(separator: "\n") + "\n"]).joined(separator: "\n\n")
        let writtenItems: [String] = items.map { "- " + $0 }
        let written: String = (paragraphs + ["The changes:\n" + writtenItems.joined(separator: "\n") + "\n"]).joined(separator: "\n\n")
        #expect(clean(source) == written)
        #expect(clean(written) == written)
    }

    /// Real line breaks: short lines under a long one, an address, verse,
    /// a list of short things, and one long line on its own.
    static let realLineBreaks: [String] = [
        [prose(70), "Short line.", "Another short one.", ""].joined(separator: "\n"),
        "Ada Example\n12 Sample Street\nSpringfield 12345\n",
        "Roses are red,\nViolets are blue,\nSugar is sweet,\nAnd so are you.\n",
        "apples\noranges\nlemons and limes\n",
        [prose(300), ""].joined(separator: "\n"),
        // One break that looks like a wrap is not enough: a paragraph on
        // one line with a short line under it looks the same.
        [prose(70), "Thanks,", "Ada", ""].joined(separator: "\n"),
        [prose(70), prose(20), ""].joined(separator: "\n"),
        // Nor is one such break in each of two paragraphs.
        [prose(60), "Thanks,", "", prose(60), "Ada", ""].joined(separator: "\n"),
    ]

    @Test(arguments: realLineBreaks)
    func realLineBreaksStay(_ text: String) {
        #expect(clean(text) == text)
        #expect(PastedTextCleanup.joiningWrappedLines(text) == text)
    }

    /// Verse of nearly one width is told from a wrap only by being
    /// narrow.
    @Test func linesOfOneWidthAreAWrapOnlyWhenWide() {
        let verse = [39, 37, 39, 36].map { Self.prose($0) }
        #expect(clean(verse.joined(separator: "\n")) == verse.joined(separator: "\n"))
        let wide = [40, 37, 39, 36].map { Self.prose($0) }
        #expect(clean(wide.joined(separator: "\n")) == wide.joined(separator: " "))
    }

    /// Nothing is joined across a blank line or to a line that starts a
    /// block of its own. The paragraph above shows the text is wrapped.
    @Test(arguments: ["", "- item", "* item", "12. item", "3) item", "# Heading", "> quoted", "| a | b |", "│ a │ b │", "```", "~~~text", "---", "Note: a label"])
    func nothingIsJoinedAcrossABoundary(_ boundary: String) {
        let paragraph = Self.paragraph(30)
        let rest: String = ["", Self.prose(60), boundary, Self.prose(60), ""].joined(separator: "\n")
        #expect(clean(Self.wrapped(paragraph, width: 60) + "\n" + rest) == paragraph + "\n" + rest)
    }

    /// A line that cannot go on: a heading, a quote, a rule, and a line
    /// that ends in an open bracket, `;`, `:` or `\`. Without these the
    /// second break would be the text's second wrap.
    @Test(arguments: ["# ", "> ", "{", "(", "[", ";", ":", "\\"])
    func aLineThatEndsThereIsNotJoined(_ mark: String) {
        let first: String = mark.hasSuffix(" ") ? Self.prose(60, start: mark) : Self.prose(59) + mark
        let text: String = [first, Self.prose(60), "the rest", ""].joined(separator: "\n")
        #expect(clean(text) == text)
    }

    /// A closing bracket belongs to the word before it, so a line that
    /// starts with one is no rest of the line above.
    @Test(arguments: [")", "]", "}"])
    func aLineThatStartsWithAClosingBracketIsNotJoined(_ bracket: String) {
        let text: String = [Self.prose(60), Self.prose(60), bracket + " the rest", ""].joined(separator: "\n")
        #expect(clean(text) == text)
    }

    /// Lines that read as code or data, each with lines wide enough to
    /// pass for a wrap: Python, YAML, JSON, markup, comments.
    @Test(arguments: [
        """
        def total(first, second):
            first_value = compute_something(first, second, option=True)
            second_value = compute_other(first_value, second, retries=3)
            return first_value + second_value

        """,
        """
        services:
          web:
            image: registry.example.com/team/nightly-build-cache:2026
            command: serve --keep-cache --between-runs --drop-changed
            note: synthetic
          cache:
            - name: nightly
              keeps: everything between the runs of the nightly job
              drops: only what a changed input touches in a target

        """,
        """
        [
          "keeps the cache between the runs of the nightly job",
          "drops only what a changed input touches in a target"
        ]

        """,
        """
        <entry name="nightly-build-cache" keeps="everything-between-runs">
        <entry name="release-build-cache" keeps="nothing-between-the-runs">
        <entry name="other"/>

        """,
        """
        // keeps the cache between the runs of the nightly job
        // drops only what a changed input touches in a target
        // rebuilds

        """,
    ])
    func linesThatReadAsCodeStay(_ text: String) {
        #expect(clean(text) == text)
    }

    /// An indent that changes is structure: a block under a line, and a
    /// block further in than a list item's text.
    @Test func aChangeOfIndentIsNotAWrap() {
        let block: String = ["Above.", "", Self.prose(60), Self.prose(60, start: "    "), "    the rest", ""].joined(separator: "\n")
        #expect(clean(block) == block)
        let underItem: String = [Self.prose(60, start: "- "), Self.prose(60, start: "      "), "      the rest", ""].joined(separator: "\n")
        #expect(clean(underItem) == underItem)
    }

    /// Text without spaces between its words has no next word to
    /// measure.
    @Test func textWithoutSpacesBetweenWordsStays() {
        let line = String(repeating: "あいうえお", count: 9)
        let text = "\(line)\n\(line)\n\(line)\n"
        #expect(clean(text) == text)
    }

    /// Code in a fence is left alone however wide; the prose around it
    /// is joined, and so is prose in a selection that starts inside the
    /// fence.
    @Test func aCodeFenceIsLeftAloneAndTheProseAroundItJoined() {
        let paragraph = Self.paragraph(30)
        let codeLines: [String] = [60, 60, 20].map { Self.prose($0) }
        let code: String = codeLines.joined(separator: "\n") + "\n"
        let before: String = "```\n" + Self.prose(60) + "\n"
        let selected: String = code + "```\n" + Self.wrapped(paragraph, width: 60) + "\n"
        let cleaned: String = code + "```\n" + paragraph + "\n"
        #expect(clean(before + selected) == before + cleaned)
        #expect(PastedTextCleanup.outputs(fullText: before + selected, selections: [range(of: selected, after: before)]) == [cleaned])
        // Unfenced, the same lines are a wrapped paragraph.
        #expect(clean(code) == codeLines.joined(separator: " ") + "\n")
    }

    /// A line with a pipe reads as a table's row and is left out, so a
    /// wrapped paragraph that has one is joined around it only.
    @Test func aLineWithAPipeStaysOutOfTheJoins() {
        let piped = Self.prose(60, start: "run ls | wc and ")
        let lines: [String] = [Self.prose(60), piped, Self.prose(60), Self.prose(60), "the rest"]
        let cleaned: String = [lines[0], piped, lines[2...].joined(separator: " ")].joined(separator: "\n")
        #expect(clean(lines.joined(separator: "\n")) == cleaned)
    }

    @Test func aTableNextToWrappedProseIsNotJoined() {
        let paragraph = Self.paragraph(30)
        let wrapped = Self.wrapped(paragraph, width: 60)
        let text: String = [wrapped, Self.markdownTable, wrapped, ""].joined(separator: "\n")
        let cleaned: String = [paragraph, Self.markdownTable, paragraph, ""].joined(separator: "\n")
        #expect(clean(text) == cleaned)
    }

    /// A selection is cleaned on its own: the item alone loses the
    /// gutter as an indent its lines share.
    @Test func aSelectedItemIsJoinedOnItsOwn() {
        let before = "The release needs two changes:\n"
        let selected = String(Self.narrowExample.dropFirst(before.count))
        #expect(PastedTextCleanup.outputs(fullText: Self.narrowExample, selections: [range(of: selected, after: before)])
            == [String(Self.narrowExampleCleaned.dropFirst(before.count))])
    }

    /// Two long lines of nearly one length with a short line under them
    /// would be joined to each other and to that line on a second run.
    /// Text that cleans to that is not joined at all, so a second run
    /// changes nothing.
    @Test func joinsASecondRunWouldExtendAreNotMade() {
        let lines = [Self.prose(60), Self.prose(60), Self.prose(20)]
        let text: String = (lines + lines + ["Thanks,", ""]).joined(separator: "\n")
        #expect(PastedTextCleanup.joiningWrappedLines(text) != text, "the pass alone joins")
        #expect(clean(text) == text)
        // One such block has nothing to be mistaken for a width, nor
        // have two with a blank line between them.
        let block: String = (lines + ["Thanks,", ""]).joined(separator: "\n")
        let joined: String = lines.joined(separator: " ") + "\nThanks,\n"
        #expect(clean(block) == joined)
        #expect(clean(joined) == joined)
        #expect(clean(block + "\n" + block) == joined + "\n" + joined)
    }

    /// An indent that goes after the joins were decided narrows the
    /// widest line (a list moved to the margin) or leaves the first line
    /// without one (a shared indent), and a second run would then join
    /// what the first did not. Such text is joined the first time.
    @Test func joinsOnlyASecondRunWouldMakeAreMadeAtOnce() {
        let line = Self.prose(56, start: "aa ")
        let item = Self.prose(60, start: "  - ")
        let underAList: String = [line, line, line, "# Two changes", item, item, ""].joined(separator: "\n")
        #expect(PastedTextCleanup.joiningWrappedLines(underAList) == underAList, "the pass alone joins nothing")
        let items = String(item.dropFirst(2))
        #expect(clean(underAList) == [[line, line, line].joined(separator: " "), "# Two changes", items, items, ""].joined(separator: "\n"))

        let lines = [Self.prose(60, start: "  "), Self.prose(60, start: "    "), "    the rest"]
        let indented: String = lines.joined(separator: "\n") + "\n"
        #expect(PastedTextCleanup.joiningWrappedLines(indented) == indented, "the pass alone joins nothing")
        #expect(clean(indented) == lines.map { $0.drop(while: { $0 == " " }) }.joined(separator: " ") + "\n")
    }

    // MARK: List indent (#335)

    @Test func aListUnderAnUnindentedLineMovesToTheMargin() {
        #expect(clean("Two changes:\n  - one\n  - two\n") == "Two changes:\n- one\n- two\n")
        #expect(clean("Two changes:\n\n 1. one\n 2. two\n") == "Two changes:\n\n1. one\n2. two\n")
        #expect(clean("# Changes\n   * one\n   * two\n\nAfter.\n") == "# Changes\n* one\n* two\n\nAfter.\n")
    }

    /// Everything under the line moves with the list: nested items, an
    /// item's other lines, a fence in an item, items after a blank line.
    @Test func whatStandsUnderTheListKeepsItsPlaceRelativeToIt() {
        let text = "Two changes:\n  - one\n    - nested\n      deeper text\n\n  - two\n    ```\n      code\n    ```\n  a line at the gutter\nAfter.\n"
        #expect(clean(text) == "Two changes:\n- one\n  - nested\n    deeper text\n\n- two\n  ```\n    code\n  ```\na line at the gutter\nAfter.\n")
    }

    /// What reads a little like a diff or like code and is neither: a
    /// rule or a setext heading's underline above the list or below it, a
    /// list item at the margin below it, parentheses in prose, and a
    /// nested list with a marker of its own.
    @Test(arguments: [
        ("Changes\n---\n  - one\n  - two\n", "Changes\n---\n- one\n- two\n"),
        ("Two changes:\n  - one\n  - two\n---\nAfter.\n", "Two changes:\n- one\n- two\n---\nAfter.\n"),
        ("Two changes:\n  - one\n\n---\n", "Two changes:\n- one\n\n---\n"),
        ("Two changes.\n\n---\n  - one\n", "Two changes.\n\n---\n- one\n"),
        ("Two changes:\n  - one\n- two\n", "Two changes:\n- one\n- two\n"),
        ("Two changes:\n  - one\n+ two\n", "Two changes:\n- one\n+ two\n"),
        ("Two changes:\n  - one\n- - -\nAfter.\n", "Two changes:\n- one\n- - -\nAfter.\n"),
        ("Two changes (both small):\n  - one\n  - two\n", "Two changes (both small):\n- one\n- two\n"),
        ("Two changes:\n  - one\n    * nested\n    + nested too\n  - two\n", "Two changes:\n- one\n  * nested\n  + nested too\n- two\n"),
        ("Two changes:\n  1. one\n  2. two\n  10. ten\n", "Two changes:\n1. one\n2. two\n10. ten\n"),
        ("> Two changes:\n  - one\n", "> Two changes:\n- one\n"),
    ])
    func aListThatOnlyResemblesADiffOrCodeStillMoves(_ text: String, _ cleaned: String) {
        #expect(clean(text) == cleaned)
        #expect(clean(cleaned) == cleaned)
    }

    /// A line that reaches the margin may have a list under it in turn.
    @Test func aListUnderALineThatMovedMovesToo() {
        let text = "Two changes:\n  - one\n\n  And then:\n    - two\n"
        #expect(clean(text) == "Two changes:\n- one\n\nAnd then:\n- two\n")
    }

    /// A unified diff whose context lines are list items: the one space
    /// in front of them is the diff's marker column (#339). Under the hunk
    /// header, under a changed line, and above one with no header at all.
    static let diffsOfLists = [
        "@@ -1,3 +1,2 @@\n - one\n - two\n-old\n+new\n",
        "@@ -1,3 +1,2 @@\n-old\n+new\n - one\n - two\n",
        "@@ -4,2 +4,2 @@ Two changes:\n - one\n - two\n",
        "--- a/notes.md\n+++ b/notes.md\n@@ -1,2 +1,3 @@\n - one\n+- new\n - two\n",
        "The patch:\n - one\n - two\n-old\n+new\n",
        "The patch:\n - one\n\n - two\n+new\n",
        // The line that ends the block is a diff's all the same: the
        // record for a file's missing last newline, a changed blank line,
        // and a changed line that reads as a list item.
        "The patch:\n - one\n\\ No newline at end of file\n",
        "The patch:\n - one\n+\n - two\n",
        "The patch:\n - one\n-\n - two\n",
        "The patch:\n - one\n- - old\n+ + new\n",
        "The patch:\n - one\n+ 1. new\n",
        "The patch:\n - one\n-   - nested\n - two\n",
        "The patch:\n - name: one\n+  value: 1\n - name: two\n",
        // The header of the next hunk or of the next file ends it too.
        "The patch:\n - one\n - two\n@@ -4,2 +4,2 @@\n-old\n+new\n",
        "The patch:\n - one\n - two\ndiff --git a/notes.md b/notes.md\n",
        // A removed line of nothing but dashes is no rule over a list:
        // under the hunk header, a changed line and a context line.
        "@@ -1,3 +1,2 @@\n---\n - one\n - two\n",
        "+new\n----\n - one\n",
        "@@ -1,4 +1,3 @@\n context\n----\n - one\n - two\n",
    ]

    /// Code a few spaces in whose lines start with an operator and a
    /// space, under a line that is not prose (#339): a definition or a
    /// call, an open bracket, an assignment, a comment, a tag.
    static let operatorLedCode = [
        "def f():\n  - 1\n  + 2\n",
        "def f():\n  - 1\n  - 2\n",
        "for value in range(3):\n  - value\n",
        "total = first\n  - second\n  - third\n",
        "total(first\n  - second\n  - third)\n",
        "values {\n  - one\n}\n",
        "let total = (\n  - one\n)\n",
        "return first \\\n  - second\n",
        "first;\n  - second\n",
        "/**\n * one\n * two\n */\n",
        "/* Two changes:\n * one\n * two\n */\n",
        "// Two changes:\n  - one\n",
        "<ul>\n  - one\n</ul>\n",
        // Under prose, lines that do not share one marker are no list.
        "Two changes:\n  - 1\n  + 2\n",
        "Two changes:\n  1. one\n  2) two\n",
        "Two changes:\n  - one\n  * two\n",
    ]

    /// Not a list a few spaces in under an unindented line: a body, a
    /// nested list, a list under a YAML key, a list four spaces in or
    /// behind a tab, a list with a line less far in than it, a list in a
    /// code fence, a list under an item's own unindented line, a diff's
    /// context lines, and code that starts with an operator.
    @Test(arguments: diffsOfLists + operatorLedCode + [
        "def f():\n    return 1\n",
        "- one\n  - nested\n  - nested too\n",
        "- one\nits own line\n  - nested\n",
        "services:\n  - name: web\n    image: example\n  - name: cache\n",
        "config:\n  items:\n    - one\n    - two\n",
        "Two changes:\n    - one\n    - two\n",
        "Two changes:\n\t- one\n\t- two\n",
        "Two changes:\n  - one\n - two\n",
        "Two changes:\n  text first\n  - one\n",
        "```\nTwo changes:\n  - one\n  - two\n```\n",
        "Two changes:\n  - one\n  ```\ncode at the margin\n  ```\n",
    ])
    func whatIsNotAListUnderAnUnindentedLineStays(_ text: String) {
        #expect(clean(text) == text)
        #expect(PastedTextCleanup.removingListIndent(text) == text)
    }

    @Test func aSelectionInsideAFenceKeepsItsListIndent() {
        let before = "```\n"
        let selected = "Two changes:\n  - one\n  - two\n"
        let note = before + selected + "```\n"
        #expect(PastedTextCleanup.outputs(fullText: note, selections: [range(of: selected, after: before)]) == [selected])
        #expect(PastedTextCleanup.outputs(fullText: selected, selections: [NSRange(location: 0, length: (selected as NSString).length)]) == ["Two changes:\n- one\n- two\n"])
    }

    /// Cleaning what was cleaned changes nothing more (#335's fixtures).
    static let wrappedFixtures: [String] = {
        let short = wrapped(Self.paragraph(30), width: 60)
        let block = [prose(60), prose(60), prose(20), "Thanks,"]
        var fixtures: [String] = realLineBreaks
        fixtures.append(reportedShape.joined(separator: "\n") + "\n")
        fixtures.append(narrowExample)
        fixtures.append(narrowExample.replacingOccurrences(of: "\n", with: "\r\n"))
        fixtures.append([prose(60), prose(60), prose(53), "input drops"].joined(separator: "\n"))
        fixtures.append(wrapped(Self.paragraph(30), width: 60, gutter: "  "))
        fixtures.append([wrapped(Self.paragraph(45), width: 80, first: "  ", gutter: "  "), "", "  The changes:",
                         wrapped(Self.paragraph(38), width: 80, first: "  - ", gutter: "    "), ""].joined(separator: "\n"))
        fixtures.append([prose(40), prose(37), prose(39), prose(36)].joined(separator: "\n"))
        fixtures.append([short, "", prose(60), "- item", prose(60), ""].joined(separator: "\n"))
        fixtures.append([prose(60), prose(60, start: "run ls | wc and "), prose(60), prose(60), "the rest"].joined(separator: "\n"))
        fixtures.append([short, ruledTable, short, ""].joined(separator: "\n"))
        fixtures.append((block + [""] + block).joined(separator: "\n"))
        fixtures.append((block.dropLast() + block + [""]).joined(separator: "\n"))
        fixtures.append("Two changes:\n  - one\n    - nested\n      deeper text\n\n  - two\n    ```\n      code\n    ```\n  a line at the gutter\nAfter.\n")
        fixtures.append("Two changes:\n  - one\n\n  And then:\n    - two\n")
        fixtures.append(contentsOf: diffsOfLists + operatorLedCode)
        fixtures.append("  Two changes:  \n    - one\n    - two\n")
        fixtures.append([prose(60), "the rest", "", prose(60), prose(60), "the rest", ""].joined(separator: "\n"))
        let line = prose(56, start: "aa ")
        fixtures.append([line, line, line, "# Two changes", prose(60, start: "  - "), prose(60, start: "  - "), ""].joined(separator: "\n"))
        fixtures.append([prose(60, start: "  "), prose(60, start: "    "), "    the rest", ""].joined(separator: "\n"))
        return fixtures
    }()

    @Test(arguments: wrappedFixtures)
    func cleaningWrappedTextTwiceIsCleaningOnce(_ text: String) {
        let once = clean(text)
        #expect(clean(once) == once)
    }

    // MARK: Together

    @Test func everyPassRunsInOrder() {
        #expect(PastedTextCleanup.Pass.allCases == [.escapeCodes, .wrappedLines, .commonIndent, .listIndent, .tables, .trailingWhitespace])
    }

    @Test func textWithNothingToCleanIsReturnedAsItIs() {
        let text = "# Title\n\nSome prose, `code`, and a list:\n\n- one\n    - nested\n\n```\n  indented code\n```\n\n| a | b |\n| --- | --- |\n| c | d |\n"
        #expect(clean(text) == text)
        #expect(clean("") == "")
    }

    @Test(arguments: [
        boxTable,
        "  \u{1B}[1mTitle\u{1B}[0m  \n\n  \(boxTable.replacingOccurrences(of: "\n", with: "\n  "))\n\n  ```\n    kept  \n  ```\n",
        "+---+---+---+\n| a | b | c |\n+---+---+---+\n| 1 |   | 3 |\n| 4 | 5 |\n+---+---+---+\r\n",
        "┌─────┬────────┐\n│ op  │ means  │\n├─────┼────────┤\n│ a|b │ a or b │\n└─────┴────────┘",
        "┌──────┬───────┐\n│ Name │ Notes │\n├──────┼───────┤\n│ ant  │ small │\n│      │ busy  │\n├──────┼───────┤\n│ bee  │ flies │\n└──────┴───────┘\n",
        " Name | Count\n------+-------\n ant  |     1\n      |    22\n",
        "Counts:\n  ┌───┬───┐\n  │ a │ b │\n  │ c │ d │\n  └───┴───┘\n",
        "\tone  \n\t\ttwo\t\n",
        // A stray ESC or CSI at a cell's end must not become a sequence
        // once the Markdown row puts ` |` after it.
        "│ a\u{1B} │ b │\n├───┼───┤\n│ c\u{9B} │ d\u{1B}[3 │\n└───┴───┘\n",
        "+---+---+\n| a | b |\n+---+---+\n|   |   |\n| c | d |\n+---+---+\n",
        // A box table straight above an ASCII border: the Markdown rows
        // must not be read as that border's table the second time.
        "┌───┬───┐\n│ a │ b │\n│ c │ d │\n└───┴───┘\n+---+---+\n",
        // A line with a pipe above and below a table (#258), and a table
        // straight above a fence with a pipe in its info string (#260).
        "Output of `ls | wc`:\n+---+---+\n| a | b |\n| c | d |\n+---+---+\nsee e | f\n",
        "see a │ b\n┌───┬───┐\n│ a │ b │\n│ c │ d │\n└───┴───┘\n+---+---+\n| e | f |\n",
        " a | b\n----+----\n c | d\n e | f\n``` |\n g | h\n----+----\n i | j\n k | l\n",
    ])
    func cleaningTwiceIsCleaningOnce(_ text: String) {
        let once = clean(text)
        #expect(clean(once) == once)
    }
}
