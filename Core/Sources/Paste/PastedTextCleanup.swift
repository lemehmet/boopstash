import Foundation

/// Clean Up Pasted Text (#244): what a copy from a terminal or an agent's
/// window leaves behind, removed by independent passes run in a fixed
/// order. Deterministic, no model; each pass is text in, text out, and
/// leaves text it does not recognise exactly as it was. Lines end where
/// NSString says they do and keep their own terminators, as in
/// `LineEditing.mapLines`, so CRLF text stays CRLF.
public enum PastedTextCleanup {
    /// The passes in the order they run. Escape codes go first, since they
    /// sit inside table borders and indents and count towards no line's
    /// width. Wrapped lines are joined next, while every line still stands
    /// in the column the terminal wrote it in, and before the indent: a
    /// join can take away the only lines without one. The shared indent
    /// goes before the list's, which is measured from the margin, and
    /// both before tables, so a fence behind a gutter is seen where it
    /// stands and a table keeps only the indent it has beyond its
    /// surroundings; the list's indent goes after the joins, when an
    /// item's wrapped lines are part of the item; trailing whitespace goes
    /// last, after anything a pass leaves at a line's end.
    public enum Pass: CaseIterable, Sendable {
        case escapeCodes
        case wrappedLines
        case commonIndent
        case listIndent
        case tables
        case trailingWhitespace

        public func apply(_ text: String) -> String {
            switch self {
            case .escapeCodes: PastedTextCleanup.removingEscapeCodes(text)
            case .wrappedLines: PastedTextCleanup.joiningWrappedLines(text)
            case .commonIndent: PastedTextCleanup.removingCommonIndent(text)
            case .listIndent: PastedTextCleanup.removingListIndent(text)
            case .tables: PastedTextCleanup.convertingTables(text)
            case .trailingWhitespace: PastedTextCleanup.removingTrailingWhitespace(text)
            }
        }
    }

    /// Every pass, in order. Cleaning clean text returns it unchanged.
    /// `preceding` is the text in front of `text` when it is a part of
    /// something longer (a selection): a code fence left open there is
    /// still open where `text` starts.
    ///
    /// Joining lines changes which line is the widest, which is what the
    /// joins were decided by, and so does an indent that goes after
    /// them. So the result is cleaned once more: if that would join
    /// again, the evidence was not of a terminal's width (two long lines
    /// of nearly one length, each with a short line under it, look like
    /// one more wrap), and the text is cleaned without the joins instead.
    public static func clean(_ text: String, after preceding: String = "") -> String {
        // The fence a run on the whole text has open where `text` starts.
        // That run looks for fences after the escape codes have gone, so
        // an opening line behind a colour code counts here too.
        let fence = openFence(atEndOf: removingEscapeCodes(preceding))
        let cleaned = run(Pass.allCases, on: text, in: fence)
        if run(Pass.allCases, on: cleaned.text, in: cleaned.fence).text == cleaned.text { return cleaned.text }
        // What comes back must itself be clean, so the text without the
        // joins gets the same look: it is the answer unless it has joins
        // of its own that hold.
        let plain = run(Pass.allCases.filter { $0 != .wrappedLines }, on: text, in: fence)
        let again = run(Pass.allCases, on: plain.text, in: plain.fence)
        return run(Pass.allCases, on: again.text, in: again.fence).text == again.text ? again.text : plain.text
    }

    /// `passes` over `text`, which starts inside `fence`, and that fence
    /// as it stands in front of the result.
    static func run(_ passes: [Pass], on text: String, in fence: Fence?) -> (text: String, fence: Fence?) {
        var fence = fence
        let result = passes.reduce(text) { text, pass in
            switch pass {
            case .wrappedLines:
                return joiningWrappedLines(text, in: fence)
            case .commonIndent:
                // The indent about to go moves this text's lines to the
                // left and the fence's opening line, in `preceding`, not
                // at all. The fence moves with them, so a marker further
                // in than a closing line may be still is.
                fence?.column -= commonIndent(of: lines(text)).utf16.count
                return pass.apply(text)
            case .listIndent:
                return removingListIndent(text, in: fence)
            case .tables:
                return convertingTables(text, in: fence)
            case .escapeCodes, .trailingWhitespace:
                return pass.apply(text)
            }
        }
        return (result, fence)
    }

    /// What a run on a note puts in place of each non-empty selected range,
    /// or of the whole text when nothing is selected, in the order
    /// `ScriptEdits.replacements` takes them. Each selection is cleaned on
    /// its own, knowing only whether it starts inside a code fence.
    public static func outputs(fullText: String, selections: [NSRange]) -> [String] {
        let ns = fullText as NSString
        let ranges = selections.filter { $0.length > 0 }
        guard !ranges.isEmpty else { return [clean(fullText)] }
        return ranges.map { clean(ns.substring(with: $0), after: ns.substring(to: $0.location)) }
    }

    // MARK: - Lines

    struct Line {
        var content: String
        var terminator: String
    }

    static func lines(_ text: String) -> [Line] {
        let ns = text as NSString
        var lines: [Line] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byLines, .substringNotRequired]) { _, line, enclosing, _ in
            lines.append(Line(content: ns.substring(with: line),
                              terminator: ns.substring(with: NSRange(location: NSMaxRange(line), length: NSMaxRange(enclosing) - NSMaxRange(line)))))
        }
        return lines
    }

    static func joined(_ lines: [Line]) -> String {
        lines.map { $0.content + $0.terminator }.joined()
    }

    static func isIndent(_ character: Character) -> Bool {
        character == " " || character == "\t"
    }

    static func indent(of line: String) -> Substring {
        line.prefix(while: isIndent)
    }

    static func commonPrefix(_ a: Substring, _ b: Substring) -> Substring {
        var end = a.startIndex
        var other = b.startIndex
        while end < a.endIndex, other < b.endIndex, a[end] == b[other] {
            end = a.index(after: end)
            other = b.index(after: other)
        }
        return a[..<end]
    }

    // MARK: - Escape codes

    /// ANSI escape sequences: OSC (a window title or a hyperlink, up to its
    /// BEL or ST, never past the line), CSI (colours, cursor movement), and
    /// the two- and three-character escapes (charset selection, save and
    /// restore cursor), with the one-character forms of OSC, CSI and ST.
    /// An ESC or a one-character CSI or OSC that starts none of these goes
    /// on its own: it is a control character, never text, and
    /// left in place it could become a sequence once a later pass writes
    /// after it (a table's ` |`), so cleaning twice would differ.
    static let escapeCodes = try! NSRegularExpression(pattern: [
        #"(?:\x1B\]|\u009D)[^\x07\x1B\u009C\r\n\u0085\u2028\u2029]*(?:\x07|\x1B\\|\u009C)"#,
        #"\x1B\[[0-?]*[ -/]*[@-~]"#,
        #"\u009B[0-?]*[ -/]*[@-~]"#,
        #"\x1B[ -/]*[0-~]"#,
        #"[\x1B\u009B\u009D]"#,
    ].joined(separator: "|"))

    /// Removes ANSI escape sequences, everywhere: they are never text.
    public static func removingEscapeCodes(_ text: String) -> String {
        // One pass leaves no ESC and no CSI character behind, so nothing
        // can read as a sequence afterwards.
        escapeCodes.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
    }

    // MARK: - Indent

    /// Removes the leading spaces and tabs every non-blank line shares: a
    /// terminal's gutter, or the indent of a quoted block. The shared
    /// indent is compared character for character, so a tab and spaces of
    /// the same width share nothing, and what a line has beyond it stays:
    /// relative indentation, inside a code fence too, is kept.
    public static func removingCommonIndent(_ text: String) -> String {
        var all = lines(text)
        let shared = commonIndent(of: all)
        guard !shared.isEmpty else { return text }
        for index in all.indices {
            // A blank line gives up as much of the indent as it has.
            let drop = commonPrefix(shared, indent(of: all[index].content)).count
            all[index].content.removeFirst(drop)
        }
        return joined(all)
    }

    /// The leading spaces and tabs every non-blank line shares.
    static func commonIndent(of lines: [Line]) -> Substring {
        var shared: Substring?
        for line in lines where !line.content.allSatisfy(isIndent) {
            let own = indent(of: line.content)
            shared = shared.map { commonPrefix($0, own) } ?? own
            if shared?.isEmpty == true { break }
        }
        return shared ?? ""
    }

    // MARK: - Wrapped lines

    /// The narrowest text whose widest line is taken for a terminal's
    /// width. Under it, lines of about one length are verse, an address
    /// or a list of short things far more often than a wrap.
    static let minimumWrapWidth = 40
    /// How far short of the widest line a line and the next line's first
    /// word may fall and the break still be a wrap: none, but reaching it
    /// exactly counts. The widest line is the only measure there is of
    /// where the terminal wrapped, and a word that would have ended in
    /// its last column has been seen on the next line.
    static let wrapSlack = 1
    /// One break that looks like a wrap is a long line above a short one,
    /// which is also what a paragraph and the line under it look like.
    /// So one run of lines has to have this many: two paragraphs with a
    /// short line under each show no more than one does.
    static let minimumWraps = 2

    /// A list item's marker with the indent in front of it and the spaces
    /// behind: where the item's text starts.
    static let listMarker = try! NSRegularExpression(pattern: #"^[ \t]*(?:[-*+]|[0-9]{1,9}[.)])(?:[ \t]+|$)"#)
    /// A heading, a block quote, or a line of nothing but rule characters
    /// (a rule, or the line under a setext heading).
    static let blockStart = try! NSRegularExpression(pattern: #"^[ \t]*(?:#{1,6}(?:[ \t]|$)|>|[-=*_][-=*_ \t]*$)"#)

    static func matchLength(_ expression: NSRegularExpression, _ line: String) -> Int? {
        let range = expression.rangeOfFirstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))
        return range.location == NSNotFound ? nil : range.length
    }

    static func isBlank(_ line: String) -> Bool {
        line.allSatisfy(isIndent)
    }

    /// A line's width in the terminal: its indent counts, the spaces at
    /// its end do not.
    static func width(of line: String) -> Int {
        var text = line[...]
        while let last = text.last, isIndent(last) { text.removeLast() }
        return text.count
    }

    /// Scripts written without spaces between words: a line of them has
    /// no first word to measure.
    static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isIdeographic { return true }
        switch scalar.value {
        case 0x3040...0x30FF, 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF: return true
        default: return false
        }
    }

    /// The first word of a line, as a terminal's wrap sees it: what
    /// stands before the first space.
    static func firstWord(of line: String) -> Substring? {
        let word = line.drop(while: isIndent).prefix { !$0.isWhitespace }
        return word.unicodeScalars.contains(where: isUnspaced) ? nil : word
    }

    /// An assignment or a comparison standing as a word of its own
    /// (`=`, `==`, `+=`, `:=`): a line of code, not of prose.
    static func hasOperator(_ line: String) -> Bool {
        line.split(whereSeparator: \.isWhitespace).contains { word in
            word.contains("=") && word.allSatisfy { "=!<>+-*/:".contains($0) }
        }
    }

    /// Whether `next` can be the rest of `line`, cut off by a wrap: it
    /// starts no block of its own, it stands where a wrapped line does,
    /// and neither line reads as code (a tag, a `//` comment, an
    /// assignment). `first` says `line` is the first line of the text.
    static func continues(_ next: String, _ line: String, first: Bool) -> Bool {
        guard matchLength(listMarker, next) == nil, matchLength(blockStart, next) == nil, matchLength(blockStart, line) == nil else { return false }
        // A line that starts with a word and a colon starts with a label
        // or a key (`Note:`, YAML's `image:`), which a wrap seldom leaves
        // there.
        guard firstWord(of: next)?.hasSuffix(":") != true else { return false }
        // A wrapped line starts where its line did. Under a list item it
        // may stand anywhere up to the item's text, and under the first
        // line anywhere: a copy that starts behind the terminal's gutter
        // has the gutter in front of every line but that one. Any other
        // change of indent is structure, as in code.
        let lineIndent = indent(of: line).count, nextIndent = indent(of: next).count
        if let item = matchLength(listMarker, line) {
            guard nextIndent <= item else { return false }
        } else if nextIndent != lineIndent {
            guard first, lineIndent == 0 else { return false }
        }
        // A bracket belongs to the word it opens or closes, so a wrap
        // leaves none open at a line's end or closing at a line's start;
        // a line ending in `;`, `:` or `\` ends there.
        let text = line.trimmingCharacters(in: .whitespaces), nextText = next.trimmingCharacters(in: .whitespaces)
        guard let last = text.last, !"{}([;:\\".contains(last), let start = nextText.first, !"})]".contains(start) else { return false }
        for code in [text, nextText] {
            guard !code.hasPrefix("<"), !code.hasPrefix("//"), !hasOperator(code) else { return false }
        }
        return true
    }

    /// Joins lines a terminal wrapped, with one space. A wrong join
    /// damages text and a missed one does not, so a break is a wrap only
    /// with evidence: the next line's first word would not have fitted
    /// within the width of the widest line (`wrapSlack`), the next line
    /// can be a continuation (`continues`), and the text is
    /// `minimumWrapWidth` wide and has `minimumWraps` such breaks in one
    /// run of lines. Short
    /// lines (an address, verse) stay apart, as does everything in a code
    /// fence, any line that reads as a table's (a line with a `|` does),
    /// and text whose words are not parted by spaces.
    ///
    /// What this cannot tell from a wrap is left to the reader: verse or
    /// unfenced code whose lines are all nearly as wide as the widest and
    /// pass for prose are joined.
    public static func joiningWrappedLines(_ text: String) -> String {
        joiningWrappedLines(text, in: nil)
    }

    /// `fence` is the code fence the text starts inside, if any.
    static func joiningWrappedLines(_ text: String, in fence: Fence?) -> String {
        let all = lines(text)
        var fence = fence
        var prose: [Bool] = []
        prose.reserveCapacity(all.count)
        for line in all {
            let fenced: Bool
            (fence, fenced) = Self.fence(after: line.content, in: fence)
            prose.append(!fenced && !isBlank(line.content) && kind(of: line.content) == .other)
        }
        let widths = all.map { width(of: $0.content) }
        let widest = all.indices.filter { prose[$0] }.map { widths[$0] }.max() ?? 0
        guard widest >= minimumWrapWidth else { return text }
        let first = all.firstIndex { !isBlank($0.content) }
        let wraps = Set(all.indices.dropLast().filter { index in
            guard prose[index], prose[index + 1],
                  continues(all[index + 1].content, all[index].content, first: index == first),
                  let word = firstWord(of: all[index + 1].content) else { return false }
            return widths[index] + 1 + word.count + wrapSlack > widest
        })
        var most = 0, run = 0
        for index in all.indices {
            run = prose[index] ? run + (wraps.contains(index) ? 1 : 0) : 0
            most = max(most, run)
        }
        guard most >= minimumWraps else { return text }
        var result: [Line] = []
        result.reserveCapacity(all.count - wraps.count)
        for (index, line) in all.enumerated() {
            if wraps.contains(index - 1) {
                // The joined line ends as its last piece did.
                let last = result.count - 1
                result[last].content = String(result[last].content.prefix(width(of: result[last].content))) + " " + line.content.drop(while: isIndent)
                result[last].terminator = line.terminator
            } else {
                result.append(line)
            }
        }
        return joined(result)
    }

    // MARK: - List indent

    /// A line that is one word and a colon: a YAML key as likely as an
    /// introduction, and the list under a key is YAML's to indent.
    static let loneKey = try! NSRegularExpression(pattern: #"^[^ \t:]+:[ \t]*$"#)

    /// Moves a list that stands one to three spaces in under an
    /// unindented line to the margin, with everything under that line up
    /// to the next unindented one, so nested items and an item's other
    /// lines keep their place relative to it. That is what a copy that
    /// starts behind a terminal's gutter leaves: no indent on its first
    /// line, the gutter in front of the rest, and so no indent every line
    /// shares. Only a list is moved, and only when every line under the
    /// unindented one has the list's indent: `def f():` and its body, a
    /// list nested under an item, a list under a YAML key and anything in
    /// a code fence stay where they are.
    ///
    /// A wrong move damages text and a missed one does not, so the lines
    /// stay as well when either end of the block reads as something other
    /// than prose over a list (#339): the line above is a diff's or reads
    /// as code (`introducesList`), the items at the list's depth do not
    /// share one marker (`listBlock`), or the line that ends the block
    /// reads as a diff's (`isDiffRecord`). In a unified diff the one space in
    /// front of a context line is the marker column, not an indent.
    ///
    /// What this cannot tell from an introduction is left to the reader:
    /// a line of code that reads as prose (`if x:`) over lines that all
    /// start with the same marker is taken for one.
    public static func removingListIndent(_ text: String) -> String {
        removingListIndent(text, in: nil)
    }

    /// `fence` is the code fence the text starts inside, if any.
    static func removingListIndent(_ text: String, in fence: Fence?) -> String {
        // A line that reaches the margin may have a list under it in
        // turn, so once more until nothing moves; every round that goes
        // on removes indent, of which there is only so much.
        var text = text
        while true {
            let next = removingListIndentOnce(text, in: fence)
            guard next != text else { return text }
            text = next
        }
    }

    static func removingListIndentOnce(_ text: String, in fence: Fence?) -> String {
        let all = lines(text)
        var result = all
        var fence = fence
        // Whether the paragraph the line stands in has a list item above
        // it: an unindented line there is that item's own, and the list
        // under it is nested.
        var listAbove = false
        for (index, line) in all.enumerated() {
            let content = line.content
            let inList = listAbove
            let fenced: Bool
            (fence, fenced) = Self.fence(after: content, in: fence)
            let item = !fenced && matchLength(listMarker, content) != nil
            listAbove = !isBlank(content) && (listAbove || item)
            guard !fenced, !isBlank(content), indent(of: content).isEmpty, !inList, !item,
                  kind(of: content) == .other, introducesList(content, under: index > 0 ? all[index - 1].content : nil),
                  let (block, depth) = listBlock(under: index, in: all, fence: fence) else { continue }
            for index in block where !isBlank(all[index].content) {
                result[index].content.removeFirst(depth)
            }
        }
        return joined(result)
    }

    /// A name with an opening parenthesis straight behind it: a call or a
    /// definition (`f()`, `range(3)`), which prose writes with a space.
    static let callSyntax = try! NSRegularExpression(pattern: #"[\p{L}\p{N}_]\("#)

    /// Whether a list may stand under the unindented `line`: a heading, a
    /// quote, a rule, or a line of prose, with or without a colon at its
    /// end. Not a one-word `key:` line, not a line of a unified diff (a
    /// hunk header or a changed line: in a hunk only those reach the
    /// margin, so one of them stands above every run of context lines),
    /// and not a line that reads as code: a tag, a comment's opening, an
    /// assignment, a line that ends in a bracket, `;` or `\`, or one with
    /// a call in it (`def f():`), whose colon is then no introduction's.
    ///
    /// `above` is the line right over `line`, if there is one. A rule of
    /// dashes is a rule under a blank line or a line of prose, and a
    /// removed line of a diff under one of that diff's lines: a header, a
    /// changed line, or a context line, which stands a space in.
    static func introducesList(_ line: String, under above: String? = nil) -> Bool {
        guard matchLength(loneKey, line) == nil else { return false }
        // `---` starts with a diff's marker and is a rule all the same.
        if matchLength(blockStart, line) != nil {
            guard line.first == "-", let above, !isBlank(above) else { return true }
            return indent(of: above).isEmpty && !isDiffRecord(above)
        }
        let text = line.trimmingCharacters(in: .whitespaces)
        guard let first = text.first, let last = text.last else { return false }
        guard !text.hasPrefix("@@"), first != "-", first != "+" else { return false }
        return first != "<" && !text.hasPrefix("//") && !text.hasPrefix("/*") && !hasOperator(text)
            && !"{}([;\\".contains(last) && matchLength(callSyntax, text) == nil
    }

    /// What kind of marker a list item's line starts with: the bullet
    /// itself, or for a numbered item what stands behind the number.
    static func listMarkerKind(of line: String) -> Character? {
        guard matchLength(listMarker, line) != nil else { return nil }
        return line.drop(while: isIndent).drop(while: { ("0"..."9").contains($0) }).first
    }

    /// Whether the unindented `line` under a block reads as a line of a
    /// unified diff: the header of the next hunk (`@@`) or of the next
    /// file (`diff `), the record for a file's missing last newline, which
    /// starts with a backslash, or a changed line, which starts with `-`
    /// or `+`. Two things start so and are no diff's: a rule (`---`), and
    /// a list item as one is written at the margin, the marker, one
    /// space, then its text (`- two`). A marker alone is a changed blank
    /// line, more than one space behind it is the indent of the line that
    /// changed (`+  value: 1`), and a marker behind it is that line's own
    /// (`- - old`).
    static func isDiffRecord(_ line: String) -> Bool {
        guard let first = line.first else { return false }
        if first == "\\" || line.hasPrefix("@@") || line.hasPrefix("diff ") { return true }
        guard first == "-" || first == "+" else { return false }
        let rest = line.dropFirst()
        if rest.allSatisfy(isIndent) { return true }
        if matchLength(blockStart, line) != nil { return false }
        guard rest.first == " ", let text = rest.dropFirst().first, !isIndent(text) else { return true }
        return matchLength(listMarker, String(rest.dropFirst())) != nil
    }

    /// The lines under the unindented line at `index`, up to the next
    /// unindented one, when they are a list one to three spaces in and
    /// every one of them has that indent, with the indent. `fence` is the
    /// fence open after that line.
    ///
    /// The items at the list's own depth share one marker, as a list's
    /// do: `- 1` over `+ 2` is an expression's lines. And the line that
    /// ends the block does not read as a diff's (`isDiffRecord`), under
    /// which the block would be that diff's context lines.
    static func listBlock(under index: Int, in all: [Line], fence: Fence?) -> (lines: Range<Int>, depth: Int)? {
        var fence = fence
        var depth: Substring?
        var marker: Character?
        var end = index + 1
        while end < all.count {
            let content = all[end].content
            let fenced: Bool
            (fence, fenced) = Self.fence(after: content, in: fence)
            if !isBlank(content) {
                let own = indent(of: content)
                if own.isEmpty, !fenced {
                    if isDiffRecord(content) { return nil }
                    break
                }
                if depth == nil {
                    guard !fenced, matchLength(listMarker, content) != nil, (1...3).contains(own.count), own.allSatisfy({ $0 == " " }) else { return nil }
                    depth = own
                    marker = listMarkerKind(of: content)
                }
                guard let depth, content.hasPrefix(depth) else { return nil }
                if !fenced, own == depth, let kind = listMarkerKind(of: content), kind != marker { return nil }
            }
            end += 1
        }
        return depth.map { ((index + 1)..<end, $0.count) }
    }

    // MARK: - Trailing whitespace

    /// Removes the spaces and tabs at the end of every line.
    public static func removingTrailingWhitespace(_ text: String) -> String {
        var all = lines(text)
        for index in all.indices {
            while let last = all[index].content.last, isIndent(last) { all[index].content.removeLast() }
        }
        return joined(all)
    }

    // MARK: - Tables

    enum LineKind: Equatable {
        /// `┌──┬──┐`, `├──┼──┤`: box-drawing characters only.
        case boxBorder
        /// `│ a │ b │`
        case boxRow
        /// `+---+---+`, or psql's `----+----`
        case asciiBorder
        /// `| a | b |`, or psql's ` a | b`
        case asciiRow
        /// `| --- | --- |`: the table is Markdown already.
        case markdownRule
        case other

        var isBox: Bool { self == .boxBorder || self == .boxRow }
        var isASCII: Bool { self == .asciiBorder || self == .asciiRow || self == .markdownRule }
        var isBorder: Bool { self == .boxBorder || self == .asciiBorder }
    }

    static let boxVerticals: Set<Character> = ["│", "┃", "║", "╎", "╏", "┆", "┇", "┊", "┋"]
    /// What a border is drawn with between its corners and junctions.
    static let boxHorizontals: Set<Character> = ["─", "━", "═", "╌", "╍", "┄", "┅", "┈", "┉", "╴", "╶", "╸", "╺", "╼", "╾"]

    static func isBoxDrawing(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        return (0x2500...0x257F).contains(scalar.value)
    }

    static func kind(of line: String) -> LineKind {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard text.count >= 3 else { return .other }
        if text.allSatisfy(isBoxDrawing) {
            return text.allSatisfy({ boxVerticals.contains($0) }) ? .other : .boxBorder
        }
        if text.contains(where: { boxVerticals.contains($0) }) { return .boxRow }
        if text.allSatisfy({ "+-=".contains($0) }) {
            return text.contains("+") && text.contains(where: { $0 == "-" || $0 == "=" }) ? .asciiBorder : .other
        }
        guard text.contains("|") else { return .other }
        if text.contains("-"), text.allSatisfy({ "|-: ".contains($0) }) { return .markdownRule }
        return .asciiRow
    }

    /// An open code fence: its marker, how many of them, how far in
    /// from the line's start they stand, and how many block quotes deep.
    /// The column is below zero for a fence opened in front of a selection
    /// whose lines have lost more indent than the fence stands in.
    typealias Fence = (marker: Character, length: Int, column: Int, quotes: Int)

    /// What a fence can stand behind on its line: block quote and list
    /// markers (`> `, `- `, `12. `), each with the indent in front of it.
    static let fenceContainers = try! NSRegularExpression(pattern: #"^(?:[ \t]*(?:>[ \t]?|(?:[-*+]|[0-9]{1,9}[.)])[ \t]+))*[ \t]*"#)

    /// A code fence's opening line: three or more backticks or tildes, at
    /// the line's start or straight inside a list item or a block quote.
    static func fenceOpening(_ line: String) -> Fence? {
        let ns = line as NSString
        let column = fenceContainers.rangeOfFirstMatch(in: line, range: NSRange(location: 0, length: ns.length)).length
        let text = ns.substring(from: column)[...]
        guard let marker = text.first, marker == "`" || marker == "~" else { return nil }
        let run = text.prefix { $0 == marker }
        guard run.count >= 3 else { return nil }
        // A backtick fence's info string has no backtick; with one, the
        // line is inline code.
        if marker == "`", text.dropFirst(run.count).contains("`") { return nil }
        return (marker, run.count, column, quoteDepth(ns.substring(to: column)))
    }

    /// The block quote markers in front of a line, with their indents.
    static let quoteMarkers = try! NSRegularExpression(pattern: #"^(?:[ \t]*>[ \t]?)*[ \t]*"#)

    static func quoteDepth(_ line: String) -> Int {
        line.prefix { isIndent($0) || $0 == ">" }.count(where: { $0 == ">" })
    }

    /// A closing line is the marker alone behind the block quote markers
    /// the fence stands in, at least as many as opened the fence, no more
    /// than three columns further in than the opening one: further in, it
    /// is a line of the code.
    static func closesFence(_ line: String, _ fence: Fence) -> Bool {
        let ns = line as NSString
        let column = quoteMarkers.rangeOfFirstMatch(in: line, range: NSRange(location: 0, length: ns.length)).length
        let text = ns.substring(from: column).trimmingCharacters(in: .whitespaces)
        return text.count >= fence.length && text.allSatisfy { $0 == fence.marker } && column <= fence.column + 3
    }

    /// The fence open after `line`, and whether the line is part of a
    /// fenced block (its opening line, its code, its closing line). A
    /// fence inside a block quote ends where the quote does: a line with
    /// fewer `>` in front is outside it.
    static func fence(after line: String, in fence: Fence?) -> (open: Fence?, fenced: Bool) {
        if let fence, quoteDepth(line) >= fence.quotes {
            return (closesFence(line, fence) ? nil : fence, true)
        }
        let opening = fenceOpening(line)
        return (opening, opening != nil)
    }

    /// The code fence still open after the last line of `text`, if any.
    static func openFence(atEndOf text: String) -> Fence? {
        lines(text).reduce(nil) { fence(after: $1.content, in: $0).open }
    }

    /// Turns box-drawing tables (`┌─┬─┐`, `│`) and ASCII tables (`+---+`,
    /// `|`) into Markdown tables. A wrong guess damages text, so a block of
    /// lines is a table only when it has a border line, at least two rows,
    /// and a first row of at least two cells; a Markdown table, a one-cell
    /// box around prose, `tree` output and anything inside a code fence
    /// are left alone.
    public static func convertingTables(_ text: String) -> String {
        convertingTables(text, in: nil)
    }

    /// `fence` is the code fence the text starts inside, if any.
    static func convertingTables(_ text: String, in fence: Fence?) -> String {
        let all = lines(text)
        var result: [Line] = []
        result.reserveCapacity(all.count)
        var fence = fence
        var index = 0
        while index < all.count {
            let content = all[index].content
            let fenced: Bool
            (fence, fenced) = Self.fence(after: content, in: fence)
            if fenced {
                result.append(all[index])
                index += 1
                continue
            }
            let first = kind(of: content)
            guard first != .other else {
                result.append(all[index])
                index += 1
                continue
            }
            // The run of lines of the same family, box or ASCII.
            var end = index + 1
            while end < all.count {
                let next = kind(of: all[end].content)
                guard next != .other, next.isBox == first.isBox else { break }
                // A fence's opening line ends the run whatever it reads
                // as: a pipe in its info string makes it look like a row.
                guard !Self.fence(after: all[end].content, in: fence).fenced else { break }
                end += 1
            }
            let block = Array(all[index..<end])
            if let (table, rows) = Self.table(in: block, box: first.isBox) {
                // The lines of the block outside its table stay as they are.
                result.append(contentsOf: block[..<table.lowerBound])
                for (offset, row) in rows.enumerated() {
                    result.append(Line(content: row, terminator: block[offset == rows.count - 1 ? table.upperBound - 1 : table.lowerBound].terminator))
                }
                result.append(contentsOf: block[table.upperBound...])
            } else {
                result.append(contentsOf: block)
            }
            index = end
        }
        return joined(result)
    }

    /// A row with a separator at both ends: `| a | b |`, `│ a │ b │`.
    static func isClosed(_ row: String, by separators: Set<Character>) -> Bool {
        row.count >= 2 && separators.contains(row.first!) && separators.contains(row.last!)
    }

    /// The lines of a block that are a table, with their Markdown rows:
    /// the whole block, or, when that is not a table, what stands from
    /// its first border to its last. A line with a pipe straight above or
    /// below a table (``Output of `ls | wc`:``) reads as a row and joins
    /// the block; it is no reason to leave the table. The part is taken
    /// only with evidence that the lines outside it are not the table's
    /// own: its rows are closed at both ends and those lines are not (a
    /// table with open rows has its header above its first border, and a
    /// closed row under the last border is a row). A line outside that
    /// starts with `+` or `-` may be a changed row in a diff of the table
    /// (`-| a | b |` is not closed only because of its marker), and what
    /// is between the borders is then the diff's context lines: the block
    /// is left alone.
    static func table(in block: [Line], box: Bool) -> (lines: Range<Int>, rows: [String])? {
        if let rows = markdownTable(block, box: box) { return (block.indices, rows) }
        let kinds = block.map { kind(of: $0.content) }
        guard let first = kinds.firstIndex(where: \.isBorder), let last = kinds.lastIndex(where: \.isBorder), first < last else { return nil }
        let inside = first..<(last + 1)
        let separators: Set<Character> = box ? boxVerticals : ["|"]
        let outside = block.indices.filter { !inside.contains($0) }
        guard !outside.isEmpty, outside.allSatisfy({ index in
            let text = block[index].content.trimmingCharacters(in: .whitespaces)
            return kinds[index] != .markdownRule && !isClosed(text, by: separators) && !text.hasPrefix("+") && !text.hasPrefix("-")
        }) else { return nil }
        return markdownTable(Array(block[inside]), box: box, framed: true).map { (inside, $0) }
    }

    /// The Markdown rows for a block of border and row lines, or nil when
    /// the block is not convincingly a table. `framed` asks for rows
    /// closed at both ends.
    static func markdownTable(_ block: [Line], box: Bool, framed: Bool = false) -> [String]? {
        let kinds = block.map { kind(of: $0.content) }
        guard !kinds.contains(.markdownRule), kinds.contains(where: \.isBorder) else { return nil }
        let separators: Set<Character> = box ? boxVerticals : ["|"]
        let rowTexts = zip(block, kinds).map { $1.isBorder ? nil : $0.content.trimmingCharacters(in: .whitespaces) }
        let borderTexts = zip(block, kinds).compactMap { $1.isBorder ? $0.content.trimmingCharacters(in: .whitespaces) : nil }
        // Rows closed at both ends lose the empty pieces outside the outer
        // separators; psql's open rows keep every piece.
        let closed = rowTexts.compactMap { $0 }.allSatisfy { isClosed($0, by: separators) }
        func cells(_ row: String) -> [String] {
            var pieces = row.split(omittingEmptySubsequences: false, whereSeparator: { separators.contains($0) })
            if closed { pieces = Array(pieces.dropFirst().dropLast()) }
            return pieces.map { $0.trimmingCharacters(in: .whitespaces) }
        }
        // A border has a corner or a junction (`+`, `┼`) wherever the rows
        // have a separator. Rows open at the ends (psql) go with a border
        // open at the ends, `----+----`; under `+---+` a row that is not
        // closed is a line of something else, such as a diff's
        // `+| a | b |`, and so is a first row whose separators do not match
        // the borders' junctions: a commit graph's `│ ○ abc` over `├─╯`.
        func isJoint(_ character: Character) -> Bool { box ? !boxHorizontals.contains(character) : character == "+" }
        let openBorders = borderTexts.allSatisfy { !isJoint($0.first!) && !isJoint($0.last!) }
        guard closed || (openBorders && !framed) else { return nil }
        let columns = rowTexts.compactMap { $0 }.first?.count(where: { separators.contains($0) })
        guard borderTexts.allSatisfy({ $0.count(where: isJoint) == columns }) else { return nil }
        // An open row that starts with `- ` or `+ ` is a line of a diff of
        // such a table (psql starts every row with a space, which the diff
        // marker then stands in front of); a negative number has no space.
        if !box, !closed {
            guard !rowTexts.contains(where: { $0?.hasPrefix("- ") == true || $0?.hasPrefix("+ ") == true }) else { return nil }
        }
        // The rows between one border and the next.
        var segments: [[[String]]] = [[]]
        for row in rowTexts {
            if let row { segments[segments.count - 1].append(cells(row)) } else { segments.append([]) }
        }
        segments.removeAll(where: \.isEmpty)

        /// Several lines of one row: each cell's pieces joined with a space.
        func merged(_ lines: [[String]]) -> [String] {
            let width = lines.map(\.count).max() ?? 0
            return (0..<width).map { column in
                lines.compactMap { $0.indices.contains(column) && !$0[column].isEmpty ? $0[column] : nil }.joined(separator: " ")
            }
        }
        /// The lines of a segment after its first, without the empty ones.
        func later(_ segment: [[String]]) -> ArraySlice<[String]> {
            segment.filter { !$0.allSatisfy(\.isEmpty) }.dropFirst()
        }
        // A table is ruled between every row when it has at least three
        // segments under its header and no segment under the header has a
        // later line that starts with text.
        let ruledBetweenRows = segments.count >= 4 && segments.dropFirst().allSatisfy { later($0).allSatisfy { $0.first?.isEmpty == true } }
        var rows: [[String]] = []
        for (number, segment) in segments.enumerated() {
            // Several lines between two borders are one row only with
            // evidence, since joining two rows damages them and leaving a
            // wrapped row split does not. Above the first inner border, the
            // header: each line after its first leaves a cell empty. In a
            // table ruled between every row: each later line starts with
            // an empty cell. Otherwise each line is a row of its own, as in
            // a box with no header and a rule above its last row, in the
            // body under a header rule, where an empty cell is just an
            // empty cell, or in a body between a header rule and a totals
            // rule, where a row may lack a name or a value.
            let header = number == 0 && later(segment).allSatisfy { $0.contains(where: \.isEmpty) }
            let wrapped = number > 0 && ruledBetweenRows
            if segments.count > 1, header || wrapped {
                rows.append(merged(segment))
            } else {
                rows.append(contentsOf: segment)
            }
        }
        // Empty lines above the first row and below the last are a box's
        // padding; an empty row between two others is a row and stays.
        func isEmpty(_ row: [String]) -> Bool { row.allSatisfy(\.isEmpty) }
        rows = Array(rows.drop(while: isEmpty))
        while let last = rows.last, isEmpty(last) { rows.removeLast() }
        // Only rows with text count as evidence of a table.
        guard rows.count(where: { !isEmpty($0) }) >= 2, rows[0].count >= 2 else { return nil }

        let width = rows.map(\.count).max() ?? 0
        // The indent the whole block shares stays in front of every row.
        let indents = block.map { indent(of: $0.content) }
        let shared = String(indents.dropFirst().reduce(indents[0]) { commonPrefix($0, $1) })
        func markdown(_ row: [String]) -> String {
            let padded = row.map { $0.replacingOccurrences(of: "|", with: "\\|") } + Array(repeating: "", count: width - row.count)
            return shared + "| " + padded.joined(separator: " | ") + " |"
        }
        let rule = shared + "|" + Array(repeating: " --- ", count: width).joined(separator: "|") + "|"
        return [markdown(rows[0]), rule] + rows.dropFirst().map(markdown)
    }
}
