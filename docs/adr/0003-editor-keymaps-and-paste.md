# ADR 0003 — Editor behaviour: keymap presets, no substitutions, plain paste

- **Status:** Accepted (2026-10-28); the text engine is chosen in
  [ADR 0006](0006-editor-engine-textkit2-nstextview.md).
- **Deciders:** boopstash maintainers

## Context

Boop's editor is the main thing this project is reacting to. In daily use, and
especially for someone who also works on Linux desktops:

- It auto-closes quotes and brackets, which fights anyone pasting or typing code.
- Cursor movement follows AppKit's defaults: Home/End scroll the document
  rather than moving to the start or end of the line.
- Tab does not indent a selection, and Shift-Tab does not unindent.

The editor is a source editor for markdown and code. BoopStash is not trying to
be a rich-text or full markdown editor.

## Decision

- **Every automatic substitution is off and cannot be turned on:** quote and
  bracket pairing, smart quotes, smart dashes, text replacement, autocorrect,
  automatic link detection, spelling correction while typing. Spell-check
  underlining may stay as a preference, off by default.
- **Key handling is ours.** Actions (move to line start, delete word, indent
  lines…) are bound to key combinations through a preset table. Presets:
  **VS Code (default)**, **JetBrains**, **Emacs**. User overrides live in a
  `keybindings.json` in the same spirit as VS Code's.
- **A "Linux habits" toggle** layers over any preset: Home/End stay on the
  line, Ctrl+←/→ move by word. Ctrl+←/→ are Mission Control's by default and
  reach no app until changed in System Settings (ADR 0006); Help says so.
  Swapping Ctrl and Cmd is out of scope; that belongs in a system-wide
  remapper.
- **No vi mode.** Dropped: modal editing is a different editor, not a preset.
- **Tab / Shift-Tab, as in VS Code:** Tab with a selection spanning lines
  indents every line it touches; otherwise it inserts the indent unit at the
  caret. Shift-Tab unindents the touched lines, or the current line. Each is
  one undo step. Indent width is a preference (default four spaces, or a
  tab).
- **Paste:**
  - **⌘V always pastes plain text.** The body is markdown source, so there is no
    target style to match. An image on the pasteboard becomes an attachment.
  - **⌥⇧⌘V, Paste as Markdown,** converts the pasteboard's HTML or RTF into
    markdown (links, emphasis, lists, headings, tables, code). The conversion
    must not load remote resources, which rules out
    `NSAttributedString(html:)`; it is a pure function in Core with tests.
- **Folding is deferred** but is a selection criterion for the engine:
  structural ranges from tree-sitter for code, headings for markdown.
- **Find and replace follows VS Code** (added 2026-11-05), not AppKit's
  find bar: a widget at the editor's top right with the query, Match Case,
  Whole Word and Regular Expression toggles, "3 of 12", previous and next,
  and a replace row that unfolds under it. Every match is highlighted and
  the current one is the selection, so Replace acts on what is seen; when
  the selection is not on a match, Replace first finds one. `$1` works in
  a regex replacement. ⌘F seeds the query from the selection or the word at
  the caret. Keys are the macOS ones, which VS Code shares: ⌘F, ⌥⌘F (⌘R in
  JetBrains; ⌃S opens it in Emacs), ⌘G / ⇧⌘G (which show the widget
  without taking the keyboard), ⌘E, Enter / ⇧Enter in the query, Enter in
  the replacement replaces, Escape closes; the toggles are ⌥⌘C, ⌥⌘W, ⌥⌘R
  and Replace All is ⌥⌘Enter. ⌥⌘W is taken from Close All while the
  editor has the keyboard, as in VS Code. The keys are taken by a local
  event monitor, since SwiftUI's sidebar filter claims ⌘F ahead of the
  editor's own key handling, and the widget's fields are the first
  responder while it is used. The matching is a pure function in Core
  (`TextFind`); the search runs off the main thread, as the formatters
  do, with a cap of 20,000 matches.

- **Table selection is asked for, and a selection of whole cells copies
  as cells** (added 2026-12-04). The need is copying a column out of a
  table in a note's source. The body stays markdown source and ordinary
  selection stays as it is: nothing about a table is inferred while the
  user selects text the usual way.
  - **What a table is:** a Markdown pipe table (a header, a `| --- |` line
    with as many cells, and the lines with a pipe under it; `\|` is text,
    and a pipe in a code span separates, as on GitHub and in the preview),
    or a run of lines with tabs between their fields, which is what Copy
    Text from Image and a paste from a spreadsheet leave. Box-drawn and
    psql tables become Markdown through Clean Up Pasted Text first; CSV is
    not recognised, since prose with commas would be.
  - **Selecting:** Edit ▸ Table has Select Cell, Select Row, Select Column
    and Select Table, which grow the selection to the cells, rows or
    columns it touches. Edit ▸ Table ▸ Drag Selects Cells, off by default,
    makes a drag inside a table select whole cells, a double click a cell
    and a Shift click the cells from where the last one began; a plain
    click still places the caret, and outside a table, or with ⌘, ⌥ or ⌃
    held, the mouse does what it always did. None has a key in a preset;
    all five are commands `keybindings.json` can bind.
  - **The selection is AppKit's own,** one range for each cell's text, so
    there is no overlay and typing, Cut and Delete act on it as on any
    selection. A selection of several ranges cannot hold an empty one, so
    a cell without text is not in it; the editor remembers the rectangle
    it selected, and Copy uses it while it is still exactly what is
    selected.
  - **Copy, Cut and a drag of the selection** write the cells when the
    selection is exactly the text of a rectangle of cells of one table,
    however it was made, and what AppKit writes otherwise. One column is a
    cell on each line, as it stands. Several columns are joined by tabs
    (the default, which a spreadsheet pastes as cells) or by commas, set
    in Settings ▸ Editor ▸ Tables; with commas a field with a comma or a
    quote in it is quoted. The `| --- |` line is never copied.
  - The preview's table is not selectable; that would be its own change.
  The parsing, the cell arithmetic and the copied text are pure functions
  in Core (`TextTable`).

## Engine spike criteria (milestone 1)

Each candidate — a raw TextKit 2 `NSTextView`, STTextView, CodeEditSourceEditor —
gets the same small test bench, and the choice goes to whichever passes, not
whichever has the best README:

1. Hide and show a line range with correct caret movement, selection and copy
   across it (folding).
2. Complete control over key handling, including chords the system normally
   claims.
3. No automatic substitution can leak through.
4. Tab / Shift-Tab over a multi-line selection, undoable as one step.
5. Tree-sitter highlighting of a 1 MB file without visible typing lag.
6. An inline chip for an image attachment.

iOS is capture, search and read with light editing, so the Mac engine does not
need to run there.

## Consequences

- Keymap presets are data, tested in Core: a table from action to key
  combination, with a resolver that applies the Linux layer and user overrides.
- Rich text never enters the store.
