import AppKit
import BoopstashCore

/// Table selection (ADR 0003): cells, rows and columns of a Markdown or
/// tab-separated table selected as one range per cell, and copied as the
/// cells they are. What a table is, which cells a selection covers and
/// what they copy as is Core's (`TextTable`); this is the selecting.
extension BoopTextView {
    enum TableUnit {
        case cell, row, column, table
    }

    /// Whether a drag in a table selects whole cells (Edit ▸ Table ▸ Drag
    /// Selects Cells). Off unless the user turns it on.
    var dragSelectsCells: Bool {
        get { settings.bool(forKey: EditorSettings.dragSelectsCellsKey) }
        set { settings.set(newValue, forKey: EditorSettings.dragSelectsCellsKey) }
    }

    @objc func selectTableCell(_ sender: Any?) { selectInTable(.cell) }
    @objc func selectTableRow(_ sender: Any?) { selectInTable(.row) }
    @objc func selectTableColumn(_ sender: Any?) { selectInTable(.column) }
    @objc func selectTable(_ sender: Any?) { selectInTable(.table) }
    @objc func toggleDragSelectsCells(_ sender: Any?) { dragSelectsCells.toggle() }

    /// Grows the selection to the cells, rows or columns it touches, or to
    /// its whole table. False, with a beep and a reason, outside a table.
    @discardableResult
    func selectInTable(_ unit: TableUnit) -> Bool {
        let selections = selectedRanges.map(\.rangeValue)
        // A selection this made stands for the rectangle it was made
        // from, empty cells and all: a row then grows to all its columns.
        let selected = TextTable.block(selectedBy: selections, in: string, intended: intendedTableBlock)
        let table = selected?.table ?? selections.first.flatMap { TextTable.containing($0.location, in: string) }
        guard let table, let block = selected?.block ?? table.block(covering: selections) else {
            NSSound.beep()
            showMessage?("The selection is not in a table: a Markdown table, or lines with tabs between their fields.")
            return false
        }
        switch unit {
        case .cell: select(block, in: table)
        case .row: select(table.rows(of: block), in: table)
        case .column: select(table.columns(of: block), in: table)
        case .table: select(table.whole, in: table)
        }
        return true
    }

    /// Selects the text of every cell in `block`, one range a cell. Cells
    /// without text cannot be selected (a selection of several ranges has
    /// no empty ones), so the block is remembered for Copy; a block with
    /// no text at all leaves the caret in its first cell.
    func select(_ block: TextTable.Block, in table: TextTable) {
        let ranges = table.ranges(in: block)
        selectingCells = true
        defer { selectingCells = false }
        if ranges.isEmpty {
            guard let caret = table.caret(row: block.rows.lowerBound, column: block.columns.lowerBound) else { return }
            setSelectedRange(NSRange(location: caret, length: 0))
            intendedTableBlock = nil
        } else {
            setSelectedRanges(ranges.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
            intendedTableBlock = block
        }
    }

    /// What Copy, Cut and a drag of the selection carry when the selection
    /// is whole cells of one table: a line a row, the fields of several
    /// columns joined as Settings ▸ Editor ▸ Tables says. Nil for any
    /// other selection.
    var tableCopyText: String? {
        TextTable.copyText(string, selections: selectedRanges.map(\.rangeValue), intended: intendedTableBlock,
                           separator: EditorSettings.tableSeparator(settings))
    }

    // MARK: Mouse

    /// A click at `index` with Drag Selects Cells on. In a table the click
    /// puts the caret where it lands, as ever, and starts a drag over
    /// cells; a double click selects the cell, and a Shift click the cells
    /// from where the last click or drag began to here. False when the
    /// click is not this mode's: it is off, or the click is outside a
    /// table.
    func tableMouseDown(at index: Int, clicks: Int = 1, extending: Bool = false) -> Bool {
        guard dragSelectsCells, let table = TextTable.containing(index, in: string), table.position(of: index) != nil else { return false }
        if extending {
            let anchor = tableAnchor ?? selectedRange().location
            guard let block = table.block(covering: [NSRange(location: anchor, length: 0), NSRange(location: index, length: 0)]) else { return false }
            tableDrag = (table, anchor, true)
            select(block, in: table)
            tableAnchor = anchor
            return true
        }
        tableDrag = (table, index, false)
        if clicks >= 2, let block = table.block(covering: [NSRange(location: index, length: 0)]) {
            select(block, in: table)
        } else {
            selectingCells = true
            setSelectedRange(NSRange(location: index, length: 0))
            selectingCells = false
        }
        tableAnchor = index
        return true
    }

    /// The drag begun by `tableMouseDown` has reached `index`: the cells
    /// from where it began to here are selected. Leaving the table keeps
    /// what was selected inside it. A drag that has not left the character
    /// it began on is still a click; one that comes back to it has the
    /// cell it began in.
    func tableMouseDragged(to index: Int) {
        guard let drag = tableDrag, drag.moved || index != drag.anchor,
              let block = drag.table.block(covering: [NSRange(location: drag.anchor, length: 0), NSRange(location: index, length: 0)]) else { return }
        tableDrag?.moved = true
        select(block, in: drag.table)
        tableAnchor = drag.anchor
    }
}
