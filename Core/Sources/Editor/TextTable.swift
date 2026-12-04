import Foundation

/// What Copy puts between the fields of a row when cells of more than one
/// column are selected (Settings ▸ Editor ▸ Tables).
public enum TableSeparator: String, CaseIterable, Sendable {
    case tab, comma

    public var displayName: String {
        switch self {
        case .tab: "Tabs"
        case .comma: "Commas"
        }
    }
}

/// A table in a note's source, as the cells it is made of (ADR 0003, table
/// selection): a Markdown pipe table, or a block of tab-separated lines.
/// Pure, over text and UTF-16 ranges, so the editor's table selection and
/// what it copies are tested here rather than through a window. Only the
/// lines around the location asked about are read, so the cost follows the
/// table's size and not the note's.
public struct TextTable: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// `| a | b |` rows under a header and a `| --- | --- |` line.
        case markdown
        /// Lines with tabs between their fields.
        case tabSeparated
    }

    public struct Cell: Equatable, Sendable {
        /// The cell's text: in a Markdown table, without the spaces that
        /// pad it. Empty for an empty cell.
        public var content: NSRange
        /// Everything between the cell's separators, for telling which
        /// cell a location is in.
        public var extent: NSRange
    }

    /// A rectangle of cells.
    public struct Block: Equatable, Sendable {
        public var rows: ClosedRange<Int>
        public var columns: ClosedRange<Int>

        public init(rows: ClosedRange<Int>, columns: ClosedRange<Int>) {
            self.rows = rows
            self.columns = columns
        }
    }

    /// A line of the table: its range with its terminator, the cells on
    /// it, and the row a location on it belongs to. A Markdown table's
    /// `| --- |` line is no row; a location on it counts as the header's.
    struct Line: Equatable, Sendable {
        var range: NSRange
        /// False for a last line that ends the text without a terminator.
        var terminated: Bool
        var cells: [Cell]
        var row: Int
        var isRule = false
    }

    public let kind: Kind
    /// The table's rows from top to bottom, without a Markdown table's
    /// `| --- |` line. Rows may differ in length.
    public let rows: [[Cell]]
    let lines: [Line]

    /// The widest row's cells.
    public var columnCount: Int { rows.map(\.count).max() ?? 0 }
    /// Every cell.
    public var whole: Block { Block(rows: 0...(rows.count - 1), columns: 0...(columnCount - 1)) }
    /// From the first line's start to the last line's end.
    public var range: NSRange {
        NSRange(location: lines[0].range.location, length: NSMaxRange(lines[lines.count - 1].range) - lines[0].range.location)
    }

    // MARK: - Finding a table

    /// The table `location` is in, or nil. A Markdown table is the header
    /// above a `| --- |` line with as many cells, and the lines with a pipe
    /// under it; text above the header is not the table's, even with a
    /// pipe in it. Whether the lines stand in a code fence is not asked:
    /// the selection is made on request, and a table shown as code is
    /// still one to copy from. A tab-separated table is a run of lines
    /// that each have a tab, at least one of them between two fields (so
    /// lines that are only indented with tabs are no table).
    public static func containing(_ location: Int, in text: String) -> TextTable? {
        let ns = text as NSString
        guard location >= 0, location <= ns.length else { return nil }
        return markdown(at: location, in: ns) ?? tabSeparated(at: location, in: ns)
    }

    /// The run of lines around `location` that all satisfy `belongs`, as
    /// (whole line, line without its terminator).
    private static func run(at location: Int, in ns: NSString, where belongs: (NSRange) -> Bool) -> [(range: NSRange, content: NSRange)]? {
        func line(at location: Int) -> (range: NSRange, content: NSRange) {
            var start = 0, end = 0, contentsEnd = 0
            ns.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            return (NSRange(location: start, length: end - start), NSRange(location: start, length: contentsEnd - start))
        }
        let first = line(at: location)
        guard belongs(first.content) else { return nil }
        var above: [(range: NSRange, content: NSRange)] = []
        var start = first.range.location
        while start > 0 {
            let previous = line(at: start - 1)
            guard belongs(previous.content) else { break }
            above.append(previous)
            start = previous.range.location
        }
        var lines = Array(above.reversed()) + [first]
        var end = NSMaxRange(first.range)
        // A line that ends the text without a terminator is the last one.
        while end < ns.length {
            let next = line(at: end)
            guard belongs(next.content), next.range.length > 0 else { break }
            lines.append(next)
            end = NSMaxRange(next.range)
        }
        return lines
    }

    private static let space: unichar = 0x20, tab: unichar = 0x09, pipe: unichar = 0x7C, backslash: unichar = 0x5C
    private static let hyphen: unichar = 0x2D, colon: unichar = 0x3A

    private static func isBlank(_ character: unichar) -> Bool { character == space || character == tab }

    /// Where the pipes that separate cells stand in `range`. A backslash
    /// takes the character after it, so `\|` is text. A pipe in a code
    /// span separates all the same, as it does in GitHub's tables (and in
    /// the preview).
    private static func pipes(in range: NSRange, of ns: NSString) -> [Int] {
        var pipes: [Int] = []
        var index = range.location
        while index < NSMaxRange(range) {
            let character = ns.character(at: index)
            if character == backslash { index += 2; continue }
            if character == pipe { pipes.append(index) }
            index += 1
        }
        return pipes
    }

    /// The cells of one line of a Markdown table. A pipe that starts or
    /// ends the line closes the row and bounds no cell of its own.
    static func markdownCells(_ content: NSRange, in ns: NSString) -> [Cell] {
        var start = content.location, stop = NSMaxRange(content)
        while start < stop, isBlank(ns.character(at: start)) { start += 1 }
        while stop > start, isBlank(ns.character(at: stop - 1)) { stop -= 1 }
        var pipes = pipes(in: NSRange(location: start, length: stop - start), of: ns)
        var from = start, to = stop
        if pipes.first == start {
            from = start + 1
            pipes.removeFirst()
        }
        if let last = pipes.last, last == stop - 1 {
            to = last
            pipes.removeLast()
        }
        var cells: [Cell] = []
        for end in pipes + [to] {
            var first = from, last = end
            while first < last, isBlank(ns.character(at: first)) { first += 1 }
            while last > first, isBlank(ns.character(at: last - 1)) { last -= 1 }
            // An empty cell's text is where typing would put it: after one
            // space of padding.
            let content = first < last ? NSRange(location: first, length: last - first) : NSRange(location: min(from + 1, end), length: 0)
            cells.append(Cell(content: content, extent: NSRange(location: from, length: end - from)))
            from = end + 1
        }
        return cells
    }

    /// `---`, `:--`, `--:` or `:-:` in every cell.
    private static func isRule(_ cells: [Cell], in ns: NSString) -> Bool {
        !cells.isEmpty && cells.allSatisfy { cell in
            var range = cell.content
            guard range.length > 0 else { return false }
            if ns.character(at: range.location) == colon { range = NSRange(location: range.location + 1, length: range.length - 1) }
            if range.length > 0, ns.character(at: NSMaxRange(range) - 1) == colon { range.length -= 1 }
            return range.length > 0 && (range.location..<NSMaxRange(range)).allSatisfy { ns.character(at: $0) == hyphen }
        }
    }

    private static func markdown(at location: Int, in ns: NSString) -> TextTable? {
        guard let run = run(at: location, in: ns, where: { !pipes(in: $0, of: ns).isEmpty }) else { return nil }
        let cells = run.map { markdownCells($0.content, in: ns) }
        // The first rule under a header with as many cells: a `| --- |`
        // line that fits no header above it is text, and does not hide a
        // table further down the run.
        guard let rule = cells.indices.dropFirst().first(where: {
            isRule(cells[$0], in: ns) && !isRule(cells[$0 - 1], in: ns) && cells[$0].count == cells[$0 - 1].count
                && location >= run[$0 - 1].range.location
        }) else { return nil }
        var lines: [Line] = []
        var row = 0
        for index in (rule - 1)..<run.count {
            let terminated = run[index].range.length > run[index].content.length
            if index == rule {
                lines.append(Line(range: run[index].range, terminated: terminated, cells: cells[index], row: 0, isRule: true))
            } else {
                lines.append(Line(range: run[index].range, terminated: terminated, cells: cells[index], row: row))
                row += 1
            }
        }
        return TextTable(kind: .markdown, lines: lines)
    }

    private static func tabSeparated(at location: Int, in ns: NSString) -> TextTable? {
        func tabs(_ content: NSRange) -> [Int] {
            (content.location..<NSMaxRange(content)).filter { ns.character(at: $0) == tab }
        }
        guard let run = run(at: location, in: ns, where: { !tabs($0).isEmpty }) else { return nil }
        let separatesFields = run.contains { line in
            var start = line.content.location
            while start < NSMaxRange(line.content), isBlank(ns.character(at: start)) { start += 1 }
            return tabs(NSRange(location: start, length: NSMaxRange(line.content) - start)).contains { $0 > start }
        }
        guard separatesFields else { return nil }
        let lines = run.enumerated().map { row, line in
            var from = line.content.location
            let cells = (tabs(line.content) + [NSMaxRange(line.content)]).map { end in
                defer { from = end + 1 }
                let range = NSRange(location: from, length: end - from)
                return Cell(content: range, extent: range)
            }
            return Line(range: line.range, terminated: line.range.length > line.content.length, cells: cells, row: row)
        }
        return TextTable(kind: .tabSeparated, lines: lines)
    }

    private init(kind: Kind, lines: [Line]) {
        self.kind = kind
        self.lines = lines
        rows = lines.filter { !$0.isRule }.map(\.cells)
    }

    // MARK: - Cells and locations

    /// The cell `location` is in or beside: a location on a separator
    /// belongs to the cell before it, and one outside the row's first or
    /// last cell to that cell. Nil outside the table's lines.
    public func position(of location: Int) -> (row: Int, column: Int)? {
        guard let line = lines.last(where: { $0.range.location <= location }),
              location < NSMaxRange(line.range) || (!line.terminated && location == NSMaxRange(line.range)) else { return nil }
        let column = line.cells.firstIndex { location <= NSMaxRange($0.extent) } ?? (line.cells.count - 1)
        // A rule can be a cell longer than a short header row's.
        return (line.row, min(column, max(rows[line.row].count, 1) - 1))
    }

    /// The smallest rectangle of cells that holds every range in
    /// `selections` (a caret counts as the cell it is in), or nil when a
    /// range reaches outside the table.
    public func block(covering selections: [NSRange]) -> Block? {
        var positions: [(row: Int, column: Int)] = []
        for selection in selections {
            guard let start = position(of: selection.location),
                  let end = position(of: selection.length == 0 ? selection.location : NSMaxRange(selection) - 1) else { return nil }
            positions += [start, end]
        }
        guard let rows = positions.map(\.row).minAndMax(), let columns = positions.map(\.column).minAndMax() else { return nil }
        return Block(rows: rows.min...rows.max, columns: columns.min...columns.max)
    }

    /// The rows of `block` across the whole table.
    public func rows(of block: Block) -> Block { Block(rows: block.rows, columns: whole.columns) }
    /// The columns of `block` down the whole table, header included.
    public func columns(of block: Block) -> Block { Block(rows: whole.rows, columns: block.columns) }

    /// The text of the cells in `block`, in the order they stand, as the
    /// ranges of one selection. Empty cells have no text to select and are
    /// left out; `text(of:in:separator:)` still gives them a field.
    public func ranges(in block: Block) -> [NSRange] {
        block.rows.flatMap { row in
            block.columns.compactMap { column in
                rows[row].indices.contains(column) && rows[row][column].content.length > 0 ? rows[row][column].content : nil
            }
        }
    }

    /// Where the caret goes in the cell at `row` and `column`: the end of
    /// its text, or of the row's last cell where the row is short.
    public func caret(row: Int, column: Int) -> Int? {
        guard rows.indices.contains(row), let last = rows[row].last else { return nil }
        return NSMaxRange((rows[row].indices.contains(column) ? rows[row][column] : last).content)
    }

    // MARK: - Copying

    /// What copying `block` puts on the pasteboard: a line for each row.
    /// One column is each cell's text as it is. With more columns the
    /// fields are joined by `separator`, a cell a short row lacks being an
    /// empty field; with commas a field that has a comma or a quote in it
    /// is quoted, as CSV has it, and with tabs a tab in a field becomes a
    /// space. A Markdown table's `\|` is copied as the `|` it stands for.
    public func text(of block: Block, in text: String, separator: TableSeparator) -> String {
        let ns = text as NSString
        let single = block.columns.count == 1
        return block.rows.map { row in
            block.columns.map { column -> String in
                guard rows[row].indices.contains(column) else { return "" }
                var field = ns.substring(with: rows[row][column].content)
                if kind == .markdown { field = field.replacingOccurrences(of: "\\|", with: "|") }
                if single { return field }
                switch separator {
                case .tab:
                    return field.replacingOccurrences(of: "\t", with: " ")
                case .comma:
                    guard field.contains(where: { $0 == "," || $0 == "\"" }) || field != field.trimmingCharacters(in: .whitespaces) else { return field }
                    return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                }
            }.joined(separator: separator == .tab ? "\t" : ",")
        }.joined(separator: "\n")
    }

    /// The rectangle of cells that `selections` is exactly: the text of
    /// each of its cells that has any, each as one range, and nothing
    /// else. Nil for any other selection, which is then an ordinary one.
    /// Empty cells are in no selection, so the ranges alone give the
    /// smallest rectangle around the cells with text. `intended` is the
    /// rectangle whoever made the selection meant (a whole row whose last
    /// cell is empty); it is taken when it is in the table and selects
    /// exactly these ranges, and ignored otherwise.
    public static func block(selectedBy selections: [NSRange], in text: String, intended: Block? = nil) -> (table: TextTable, block: Block)? {
        let selections = selections.sorted { $0.location < $1.location }
        guard let first = selections.first, first.length > 0, let table = containing(first.location, in: text) else { return nil }
        if let intended, table.contains(intended), table.ranges(in: intended) == selections { return (table, intended) }
        guard let block = table.block(covering: selections), table.ranges(in: block) == selections else { return nil }
        return (table, block)
    }

    /// Whether every row and column of `block` is one of the table's.
    public func contains(_ block: Block) -> Bool {
        block.rows.lowerBound >= 0 && block.rows.upperBound < rows.count && block.columns.lowerBound >= 0 && block.columns.upperBound < columnCount
    }

    /// What Copy writes for `selections`, when they are whole cells of
    /// one table (`block(selectedBy:in:)`); nil for an ordinary selection,
    /// which copies as it always has.
    public static func copyText(_ text: String, selections: [NSRange], intended: Block? = nil, separator: TableSeparator) -> String? {
        guard let (table, block) = block(selectedBy: selections, in: text, intended: intended) else { return nil }
        return table.text(of: block, in: text, separator: separator)
    }
}

private extension Array where Element == Int {
    func minAndMax() -> (min: Int, max: Int)? {
        guard let min = self.min(), let max = self.max() else { return nil }
        return (min, max)
    }
}
