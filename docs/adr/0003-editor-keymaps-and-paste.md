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
    held, the mouse does what it always did. All five are commands
    `keybindings.json` can bind. As decided on 2026-12-04 none had a key
    in a preset; the four Select commands have had one since 2026-12-08
    (the amendment below).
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

- **BoopStash's own commands have keys in every preset** (amended
  2026-12-08). A preset copies an editor's keys, and no editor has a key
  for selecting a table's column or for cleaning up a paste, so these
  were reachable only from the Edit menu or by writing `keybindings.json`.
  They now have the same keys in all three presets, bound in the shared
  table like the find keys and changed or removed in `keybindings.json`
  like any other:
  - **Table selection:** ⌃⌥C Select Cell, ⌃⌥R Select Row, ⌃⌥L Select
    Column, ⌃⌥T Select Table. Drag Selects Cells stays without a key.
    The chord is read by the key (`charactersIgnoringModifiers`), not by
    the character Option makes of it on the layout in use. VoiceOver
    keeps ⌃⌥ with a letter for itself while it is on; the Edit ▸ Table
    items remain.
  - **Clean Up Pasted Text:** ⌃⌘V, a new `cleanUpPastedText` editor
    command.
  - **Fold All and Unfold All:** ⇧⌥⌘[ and ⇧⌥⌘] in the VS Code and Emacs
    presets, beside ⌥⌘[ and ⌥⌘] for Fold and Unfold, which the Emacs
    preset now has too. VS Code's own Fold All is a key sequence
    (⌘K ⌘0), and a chord is one combination. A key pressed with Shift
    arrives as the character Shift makes of it, so these two are bound
    as `{` and `}`, as the Emacs preset's ⌥⇧< already was. The JetBrains
    preset keeps its own ⇧⌘- and ⇧⌘=, bound for the same reason as `_`
    and `+`. Until #341 they were bound as `-` and `=`, which no key
    press arrives as, and did nothing.
  - **Editor keys are not shown in the Edit menu,** as before: they come
    from the preset and reach the editor before the menus. (Superseded
    on 2026-12-09 by the amendment below.)
  The keys were checked against the three presets with and without the
  Linux layer (a Core test fails on a chord in two layers), the app's
  menus, AppKit's standard key bindings and the system's shortcuts.

- **The Edit menu shows the keys of the editor's commands** (amended
  2026-12-09, #350). With one such command a menu without keys was
  acceptable; with eleven it hid the keys. Format Document, Format JSON
  Sorting Keys, Clean Up Pasted Text and the items of Edit ▸ Table and
  Edit ▸ Folding each show the chord the keymap in force binds to their
  command (Format JSON, Sorting Keys has none in any preset and shows
  none until `keybindings.json` gives it one).
  - **One source.** The menu has no keys of its own: it asks the keymap
    (`Keymap.menuKey(for:)`, in Core), so it follows the preset, the Linux
    habits and `keybindings.json`, a binding taken away leaves the item
    without a key, and a change of preset shows the next time the menu
    opens. Paste as Markdown keeps the menu key it always had, and the
    Find submenu still shows none; neither was part of this change.
  - **Which chord, of several.** One from `keybindings.json` before one
    of the Linux habits, and that before the preset's; of two entries of
    the file, the later, as the later entry wins a key. Within a layer,
    the chord with fewer modifiers, then the one whose spelling sorts
    first. The first of these that a menu can show is shown.
  - **As the keys pressed.** A chord named by the character Shift makes
    (`shift+alt+cmd+{`) is shown as the key that character is on, with
    the one Shift: ⇧⌥⌘[. The table of shifted characters is the U.S.
    layout's, as the presets' spelling is; the key is not moved for the
    layout in use.
  - **What the menu does not show.** A chord with no ⌘, ⌃ or ⌥ (a letter,
    Tab, ⇧Enter): as a menu key it would be a key that types. A chord no
    key press arrives as on the U.S. layout (`cmd+{` without Shift,
    `shift+cmd+[`): the editor never runs it, so the menu would be the
    only thing that did. Both stay bound in the editor as before. A chord
    with Control alone (Emacs's ⌃K, if bound to one of these commands) is
    shown; no preset binds a menu command that way.
  - **The key stays the editor's.** A menu key is a real key equivalent;
    nothing else puts a key in a menu's key column. A key press is taken
    by one handler, the editor or a menu item, never both, so the command
    cannot run twice; what has to be shown is that the menu's key changes
    nothing else.
    - *With the keyboard in the editor,* the editor takes the press as it
      did before and runs the command once: AppKit asks the key window's
      views about a key before the menus, and sends a key without ⌘ or ⌃
      to the first responder first. Were the menu ever asked ahead of the
      editor, the press would be the menu's alone and the command would
      still run once.
    - *Without the editor* (the list, the filter, a title, a sheet) the
      items are disabled, as they were, and a disabled item takes no key:
      the press goes where it went.
    - *In the find widget's fields* the items are enabled, since the
      widget is part of using the editor, while the keyboard is the
      field's. There the monitor that takes the find keys ahead of the
      window also takes a key the menu shows, and gives it to the field
      as a key press, so ⇧⌥F still types its character into the query.
      Behind that, an item reached by its key while something other than
      an editor has the keyboard runs nothing and hands the press on
      (`EditorMenu.send`). One thing is lost there: a chord that
      `keybindings.json` gives one of these commands and that is also
      another menu item's key (⌃⌘L, say) no longer reaches that other
      item from a find field.
    The app's tests run without a key window, so they check each of these
    pieces against the app's real Edit menu and a real editor, not a key
    press travelling through AppKit from end to end.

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
