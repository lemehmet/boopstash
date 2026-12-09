# Changelog

Notable changes, newest first. This project follows
[semantic versioning](https://semver.org); while the major version is 0,
breaking changes may land in a minor release.

## Unreleased

## v0.5.4 — 2026-12-09

### New

- **Mac: select several notes to delete, export or label.** ⌘ click,
  ⇧ click and ⌘A select several notes in the list; the pane beside it then
  says how many and offers the three actions, which are also on the
  selection's context menu. Delete (⌘⌫ in the list, or Note ▸ Delete)
  removes them together and asks first for two or more, since a delete
  cannot be undone and syncs; one note is still deleted at once. File ▸
  Export Selected Notes… (⌥⇧⌘E) writes what Export All Notes… writes, for
  the selected notes and the images they show. Labels… (⌃⌘L) opens a
  checklist with the labels every selected note carries ticked, and Apply
  replaces the labels on all of them with the ticked ones. A right click
  on a note outside the selection acts on that note only, and after a
  filter change the actions reach only the selected notes still listed
  (#336).
- **Mac: keys for table selection, cleanup, folding, moving between notes
  and labels.** In every key-binding preset ⌃⌥C, ⌃⌥R, ⌃⌥L and ⌃⌥T select
  the cell, row, column or table at the caret, and ⌃⌘V runs Clean Up Pasted
  Text. Fold All and Unfold All are ⇧⌥⌘[ and ⇧⌥⌘] in the VS Code and Emacs
  presets, and the Emacs preset gets VS Code's ⌥⌘[ and ⌥⌘] for Fold and
  Unfold. Note ▸ Previous Note (⌥⌘↑) and Next Note (⌥⌘↓) move through the
  list as it is shown and stop at its ends, from the editor, the list or
  the filter, and leave the keyboard where it was. Note ▸ Remove All Labels
  (⌃⌥⌘L) takes every label off the open note or the selected notes, and
  asks first when more than one note would change. The editor's new keys
  can be changed in `keybindings.json` like any other; Clean Up Pasted
  Text is the new `cleanUpPastedText` command there. Help lists the keys.
  Known conflict: while VoiceOver is on it keeps ⌃⌥ with a letter for
  itself, so the four table keys do not reach the app; the commands stay
  in Edit ▸ Table, and `keybindings.json` can give them other keys
  (#337).

### Fixed

- **Mac: Clean Up Pasted Text joins lines a terminal wrapped.** A
  paragraph or list item cut at the terminal's width comes back as one
  line, and a list a few spaces in under an unindented line of prose or a
  heading moves to the margin: what a copy that starts behind the
  terminal's gutter leaves, and which used to come back unchanged
  ("Nothing to clean up."). Lines are joined only where the next word
  would not have fitted on the line above, so short lines, code fences,
  tables and lines that read as code stay as they are; a list is moved
  only when nothing about it reads as a diff or as code, so a diff's
  context lines and code that starts with `- ` or `+ ` stay where they
  stand (#335, #339).
- **Mac: Fold All and Unfold All have working keys in the JetBrains
  preset.** ⇧⌘- and ⇧⌘= did nothing: they were bound as `-` and `=`, and a
  key pressed with Shift arrives as the character Shift makes of it. They
  are now bound as `_` and `+`, which is also how `keybindings.json` names
  them (`shift+cmd+_`, `shift+cmd++`) (#341).
- **Mac: the editor has the keyboard every time a note opens.** Now and
  then a note opened and nothing had the keyboard until a click in the
  text: after Next Note or Previous Note from the editor, a click in the
  list, or a new note. The editor asked for the keyboard a moment after
  its note loaded, which was sometimes before it was in the window. It
  now takes the keyboard as it comes into the window (#345).
- **Mac: the Edit menu shows the keys of the editor's commands.** Format
  Document, Clean Up Pasted Text and the items of Edit ▸ Table and Edit ▸
  Folding showed no key, so the keys could not be found from the menu. Each
  now shows the key that runs it: the key-binding preset's, or the one
  `keybindings.json` gives it, and none when the key was taken away there.
  The menu follows a change of preset without a restart. A key is the
  editor's as before: it does nothing new while the list, the filter or a
  sheet has the keyboard (#350).

## v0.5.3 — 2026-12-04

### New

- **Mac: select and copy a table's column, row or cells.** Edit ▸ Table
  has Select Cell, Select Row, Select Column and Select Table for the
  table the caret or selection is in: a Markdown table, or lines with tabs
  between their fields (what Copy Text from Image and a paste from a
  spreadsheet give). Copy then takes the cells: one column is a cell on
  each line, and several columns are joined by tabs, or by commas if
  Settings ▸ Editor ▸ Tables says so. Edit ▸ Table ▸ Drag Selects Cells,
  off by default, makes a drag inside a table select whole cells (double
  click for one cell, Shift click to extend); ordinary selection is
  unchanged. The commands have no keys of their own and can be given some
  in `keybindings.json` (`selectTableColumn` and the like).
- **Mac: Help ▸ Check for Updates… opens the releases page.** The page
  on GitHub lists each version with its notes; it opens in the browser,
  and the app itself makes no request (ADR 0001). A copy from the App
  Store or TestFlight, which the store updates, does not show the item.

### Fixed

- **Text in images is read where Vision's accurate recogniser cannot
  load.** Its model is compiled for the machine's hardware, which fails on
  a macOS 27 virtual machine; the fast recogniser, which still reads,
  is now tried next instead of the image giving no text.
- **Mac: ⌘Z after the Fix lines box went no longer crashes.** The box for
  the lines Fix sends kept its undo steps on the window's stack, which
  outlives it, so Undo after unticking Include input and output could
  call into the freed box: the 0.5.0 crash (#307) by another way. The box
  now keeps its steps itself, as the note and script editors do.

## v0.5.2 — 2026-11-28

### New

- **Mac: the workbench can ask your model to fix a script (#315, ADR
  0016).** With a model endpoint set up in Settings ▸ Model, the script
  workbench has Fix beside Generate. It sends the script, the errors of
  its last run (while the script is the one that ran), what you typed
  under What's wrong?, your instruction and marked examples, and, only
  when you tick Include input and output, some lines of the text you
  choose with what the script made of them. What Fix Sends shows all of
  it, the error messages word for word, before anything goes; the
  messages can be left out, as they can quote the note. The fixed script
  replaces the one in the editor without running, and Undo brings the
  old one back. A draft or a fix that comes back after you edited the
  script is not put in, so your edit stays (#318), and a model's script
  is not run for the lines' output until you choose Run (#319, #324).

### Fixed

- **Mac: a script whose error could not be read is reported (#312).** A
  thrown object whose `toString` throws itself ran the script service's
  error handler again and again until the run was stopped, so the
  workbench and the picker said the script had stopped instead of
  showing its error. The error is now reported.

## v0.5.1 — 2026-11-28

### New

- **Mac: a script's error says where it is (#309).** A syntax error or
  an exception in a script is shown with its line and column in the
  script, "SyntaxError: Unexpected token '}' (line 12, column 5)", in
  the workbench and when a script is run from the picker. In the
  workbench, double-clicking the error puts the caret there; Go to Error
  in its menu does the same, and Copy copies the message. An error the
  script posted itself, or one raised outside the script, has no place
  and is shown as before.

- **iOS: paste an image, and take its text (#310).** With an image on
  the clipboard and no text, Paste in a note stores the image and puts
  its reference at the caret, and From Clipboard makes a note of it, as
  the Mac does; text still wins when both are there. With the caret on
  an image's reference, the edit menu has Copy Text from Image and
  Insert Text Below, which puts the text read from the image on the line
  under it. The clipboard is read only inside Paste and From Clipboard,
  and the image's text is read on the device.

### Fixed

- **Mac: a crash on ⌘Z.** The editor's undo steps were kept on the
  window's undo stack, which outlives the editor of any one note, so
  Undo could reach an editor that was gone. Each note editor, and the
  script workbench's, now has an undo stack of its own. Undo while the
  keyboard is in the title or the find field no longer undoes edits in
  the note.

## v0.5.0 — 2026-11-26

### New

- **Mac: a model you run yourself can draft scripts in the workbench
  (#269, ADR 0014).** Settings ▸ Model takes the base URL of an
  OpenAI-compatible endpoint (llama.cpp, llama-swap, Ollama, LM Studio,
  vLLM, MLX servers), an optional API key kept in the Keychain, and the
  model, picked from the service's own list or typed when the list cannot
  be fetched. It is empty by default, and while it is empty nothing
  changes and nothing is sent. With an endpoint set up the workbench has a
  prompt field and Generate: the draft goes into the editor and runs only
  when you run it. A mark beside Generate says what is sent and to which
  host, and is the stronger one when the host is not this Mac or the local
  network; What Is Sent shows the exact sample beforehand, which now grows
  to what fits the model's context, and lets you mark lines as examples,
  with what each should become. Generation settings (context length,
  reply limit, temperature, top-p, time limit, extra request fields) have
  defaults and a reset, and the help beside the extra fields lists how
  each kind of server switches reasoning off. A reply cut off at the token
  limit says so. The request is made by a separate sandboxed helper, the
  only part of BoopStash with a network entitlement; the app itself still
  has none. This changes the privacy baseline: see `SECURITY.md`.
- **Mac: the script workbench is a window of its own (#285).** It was a
  sheet on the note's window, bound to that window's place and size. Now
  it can be moved to any display, sized past the note's window, zoomed
  and made full screen, and its frame is remembered for the next time;
  so is the divider between the script and the diff, which can be
  dragged. It is still one note's: its title names the note, Keep applies
  to that note only, and it closes when the note's window closes or
  another note is opened in it (the script is kept for next time).
  Choosing Script Workbench… again brings the open one forward. The note
  stays usable while the workbench is open, so Keep over a note that was
  edited since the run applies nothing and says so; Refresh (⌘R) reads
  the selection, or the whole note, again and runs the script on it.
  What Is Sent is read from the note when the workbench learns where a
  request goes (shortly after it opens) and again only on Refresh or
  Check Again, so Generate still sends exactly what is
  on show. Escape no longer closes the workbench: it is a window, closed
  with ⌘W, its close button or Discard. Run Script with Preview keeps its
  sheet, and can be up at the same time; whichever of the two is kept
  second is refused, as its diff was made for the text before.
- **Mac: a script workbench (#247).** Scripts ▸ Script Workbench… (⌃⌘B)
  opens a workbench with a script on the left, highlighted as JavaScript, and
  on the right the diff of what it would change in the selection, or in
  the whole note when nothing is selected. Run (⌘↩) runs it in the script
  service and touches nothing; errors, what the script posted and the
  two-second limit are shown under the script. Edit and run again until
  the diff is right, then Keep (⇧⌘↩) applies it as one undo step, through
  the same check as the review: over a note that changed since the run it
  refuses, and Run makes the diff again. Discard leaves the
  note as it was, and the script is offered again the next time the
  workbench opens. Start From offers a blank script, a line-by-line
  skeleton, one for rows whose descriptions wrap over several lines, and
  any script in the library as a base to adapt. Save as Script writes the
  script with a Boop header into your Scripts folder, where the picker
  finds it; a name that one of your scripts or a bundled one already has
  is asked about first. There is no model in it (ADR 0013): the place
  where one that writes a first draft would plug in is there, and with
  none the workbench has no prompt field.
- **Mac: review a script's changes before keeping them (#245).** Scripts ▸
  Run Script with Preview… (⌥⌘B) runs the script you pick and shows what
  it would change as a diff: removed and added lines with a few lines of
  context, and the words that differ inside a changed line marked. Keep
  applies the result as one undo step; Discard, or Escape, leaves the note
  exactly as it was. With a selection, only the selection is diffed. A
  script that would change nothing shows no sheet and says so, and Keep
  refuses over a note that changed while the sheet was open. Clean Up
  Pasted Text can be previewed the same way from the picker. Run Script
  (⌘B) applies at once, as before.
- **Help in the app (#254).** Help ▸ BoopStash Help on the Mac, also in
  Settings, and Settings ▸ Help on iOS show the project's README, drawn
  by the note preview. It is the repository's own file, bundled at build
  time and never fetched: there is no web view, a picture it may gain is
  named and not loaded, and a link opens in the browser only when
  clicked. Links to the repository's files (`SECURITY.md`, `docs/adr/`)
  lead to them on GitHub. The system's Help item, which looked for a help
  book the app does not have, is gone.
- **What's New (#253).** On the first launch after an update, BoopStash
  shows once what changed since the version last run on that device: the
  notes of every version in between, newest first, with only the lines
  for that platform. A first install is shown nothing. The same notes
  are always in Help ▸ What's New and Settings on the Mac and in
  Settings ▸ What's New on iOS, and can be copied as Markdown or saved as
  a note. They are bundled with the app (`ReleaseNotes.json`), never
  fetched, and which version was seen is kept per device. The App Store's
  What's New text is now written from the same file, and a release or an
  App Store build stops when its version has no entry there.
- **Mac: Clean Up Pasted Text (#244).** Edit ▸ Clean Up Pasted Text, also
  in the script picker (⌘B), tidies text copied from a terminal or an
  agent's window: box-drawing and ASCII tables become Markdown tables, the
  indent every line shares and trailing spaces go, and so do ANSI colour
  and cursor codes. It works on the selection, or on the whole note when
  nothing is selected, as one undo step. A table inside a code fence is
  left as it is (the fence still loses the shared indent, trailing spaces
  and escape codes), and text with nothing to clean is left untouched.
- **Copy the text in an image (#243).** On the Mac, right-click an image
  in the editor (or select it and use the Edit menu) for Copy Text from
  Image, or Insert Text Below to put the text into the note under the
  image as one undo step. On iOS, touch and hold an image in a note's
  preview for Copy Text. An image whose text has not been read yet is
  read then, on device as always; one with no text says so and leaves
  the clipboard alone.
- **Text read from images keeps its rows.** What stands on one line in
  the picture is one line of text, and the cells of a table are a tab
  apart, so a screenshot of a table pastes into a spreadsheet as a
  table. This applies to images added from now on; text already read is
  kept as it is.

### Fixed

- **Mac: Report a Problem with the script workbench in front is about
  the note (#289).** Since the workbench became a window of its own, a
  report asked for from it pictured the workbench and read no editor, so
  the note's facts lacked its folds and its highlighting as shown. The
  workbench now stands for its note's window, by choice: the screenshot
  is of the note's window (what the sheet's words promise, and without
  the script, the diff or what would be sent to a model), the facts come
  from that window's editor, and the sheet hangs on the note's window,
  which comes forward, out of the Dock if it was there. From the note's
  window, or a sheet on it, nothing changes.
- **Mac: an image chip shows the new picture when its file is replaced
  (#296).** A chip's thumbnail was kept by the file's address alone, so
  an image iCloud replaced, or one removed and written again, kept its
  old picture. The thumbnail is now of the file as it is (its number,
  date and size are compared, nothing more is read), and a thumbnail
  still being made of the old file is dropped when it arrives. A file
  that is no longer an image loses the old picture, also when the
  picture had meanwhile been dropped from memory.
- **iOS: Help leaves out what is only for the Mac (#263).** Settings ▸
  Help showed the whole README: installing with Homebrew, the
  command-line tool and building from source among it. Those parts are
  now marked in the README with comments GitHub does not show, and the
  iOS page leaves them out; the Mac's page and the README on GitHub read
  as before.
- **Mac: Clean Up Pasted Text on a selection keeps the code fence the
  selection starts in (#259).** A table selected inside a fence was
  converted, although cleaning the whole note leaves it alone, in two
  cases: when the fence's opening line stood behind a colour code, and
  when the selection began with an indented line of backticks or tildes
  that is code, which read as the fence's closing line once the
  selection's shared indent was removed.
- **Mac: Clean Up Pasted Text converts a table that has a line with a
  pipe straight above or below it (#258).** A line such as
  ``Output of `ls | wc`:`` right above a table drawn with `+---+` and
  `|`, or with box-drawing characters, read as one of its rows, and the
  table was left as it was. The table is now converted and the line
  stays as it is.
- **Mac: Clean Up Pasted Text no longer takes a code fence's opening
  line for a table row (#260).** An opening line with a pipe after the
  backticks or tildes, straight under a row and a rule, was rewritten as
  a row together with the code under it. It now ends the table above it
  and the fence is left as it is.
- **Mac: Copy Text from Image and Insert Text Below in the Edit menu
  follow the image's file (#251).** With an image selected, the two
  commands stayed off when iCloud brought the image afterwards, and stayed
  on when it was deleted on another device or its file went, until the
  selection or the focus changed. They now follow the image as it arrives
  and goes, and the image's chip in every open note is drawn again then:
  an image whose file is gone is shown as missing.
- **With iCloud sync on, a label, syntax setting or generated title
  changed and put back on another device is no longer taken for this
  device's own upload (#291, ADR 0015).** A note sent from here whose
  confirmation was lost, and which was edited here again, was recognised
  when it came back by its content and edit date. A change that keeps the
  edit date, made and undone elsewhere, left a note equal to the one sent,
  so it passed for it and the edit here was sent over it without a merge.
  Each note record now carries a random value naming that upload,
  encrypted like every other field, and only a record with a value this
  device made, and the content and date it was sent with, is its own;
  anything else is merged, with a "(conflict)" copy when the text
  differs. Devices on 0.4.5 or 0.4.6 keep syncing and leave the value
  alone; on a note a newer version has saved they can make a "(conflict)"
  copy where they would have recognised their own upload.
  The new field `Note.uploadID` was deployed to the CloudKit Production
  schema on 2026-11-26, which a release with this change needs (see
  `docs/plan/milestones.md`).
- **With iCloud sync on, a note a newer BoopStash has added a field to no
  longer gets a needless "(conflict)" copy.** A note sent from here whose
  confirmation was lost, and which was edited here again, is recognised
  as this device's own when it comes back. A field this version does not
  know, written by a newer version on another device and kept on the
  server, made it look like another device's edit, so the edit here was
  set aside as a copy. Only the fields this version writes are compared
  now; the other field stays on the server untouched (#233).
- **With iCloud sync on, another device putting a note back as it was is
  no longer overwritten without notice.** After an upload whose
  confirmation was lost, a note edited here again could be sent over
  another device's later save when that save had the same text as the
  upload (a change there, then a revert). Such a save is now merged like
  any other: its text wins and the edit made here is kept as a
  "(conflict)" copy (#232).
- **Mac: the workbench's script keeps its font and text colour after the
  editor was emptied.** A draft from Generate or a starting point from
  Start From that went into an editor with nothing in it (after deleting
  or cutting everything, or undoing back to nothing) came out in a
  proportional font with black text, unreadable in dark appearance. Text
  now takes the editor's monospaced font and the system's text colour
  however it gets there (#286).
- **Mac: a result is never applied over a note that changed only in how a
  character is encoded.** A script, Clean Up Pasted Text, Format, Replace
  All or a review's Keep that finished after an "é" in the note went from
  a letter plus a combining accent to the single letter (or back) took the
  note for unchanged and could ask for text past its end. Such a note now
  counts as changed, and the result is dropped with the usual message
  (#266).
- **Mac: the diff review shows a change of whitespace alone.** A line
  that went from a space to a tab, or from empty to a few spaces, was
  shown as a removed and an added row that looked the same. Whitespace
  that changed is now marked and drawn as glyphs under the mark ("·" for
  a space, "→" for a tab), also in a line of nothing else, and VoiceOver
  names it ("only 1 tab", "changed whitespace: 2 spaces") (#267).
- **Mac: Find searches for the query its field shows, also when only the
  encoding changed.** A query replaced by the same characters in another
  encoding (an "é" as one letter pasted over one made of a letter and a
  combining accent, or back) was taken for unchanged, so the matches,
  Replace and Replace All stayed with the old one. It is now searched
  again, and the fields show the query and replacement as they are
  (#273).
- **Mac: letting go of the preview divider where you grabbed it no longer
  changes the split.** With the editor at its narrowest, such a drag
  stored the narrowest width over the size you had set, so a wider window
  later split differently (#226). A VoiceOver decrement at the narrowest
  width no longer does either.
- **Mac: Insert Text Below still inserts when the note is merged from
  iCloud while the image is being read.** The text was dropped with "The
  image is no longer in this note" although the image was still there. It
  now goes under the image in the merged note; when the note has the
  image more than once, before or after the merge, nothing is inserted
  and the message says so (#255).
- **Mac: a drafted script that mentions `<think>` tags arrives whole.**
  A model asked for a script that strips those tags writes them in the
  script, and BoopStash took that for the model's reasoning and cut the
  script there, leaving half of it or "no script". Reasoning is now
  dropped only outside the reply's code blocks (#281).
- **Mac: in the workbench, Check Again's answer stays.** A slower check
  it had cancelled could finish afterwards and put its older answer in
  the window, leaving Generate enabled or disabled wrongly until the next
  check (#282). A request cancelled while the sample is taken is not made
  (#277).

## v0.4.6 — 2026-11-10

### Fixed

- **Mac: a closed window can be brought back from the menus.** Window ▸
  BoopStash (⌘0) shows the main window, opening one when the last was
  closed. File ▸ New Note and New Note from Clipboard open it too, so the
  new note is in view. Until now only the Dock icon brought it back, which
  App Review turned 0.4.4 down for.

## v0.4.5 — 2026-11-06

### New

- **Mac: find and replace in a note, as in VS Code (#235).** While editing, ⌘F
  opens a widget at the editor's top right with Match Case, Whole Word
  and Regular Expression toggles and the match count; ⌥⌘F unfolds the
  replace row. Enter and ⇧Enter step through the matches, Escape closes.
  Regular expression replacements take `$1`. The query is seeded from
  the selection or the word at the caret, and ⌘G steps to the next match
  without taking the keyboard from the note. With the note list focused,
  ⌘F still goes to the sidebar's Filter.

### Fixed

- **With iCloud sync on, a note could be emptied into a "(conflict)" copy.**
  Editing a note soon after it was first synced, for example pasting into
  a new note and running Format or a script, then moving to another note,
  could leave the note as it was first uploaded and put the edit in a
  conflict copy. The upload coming back from iCloud was taken for an edit
  made on another device (#215, #216). The same could happen when iCloud
  saved an upload but the reply never reached the device, for example on a
  dropped connection (#229).
- **The note list could stay on an old filter.** Changing the filter
  twice in quick succession, as New Note does when it clears a label
  filter, could leave the list showing the first filter's notes until the
  next edit, on the Mac, iPhone and iPad. The label list had the same
  race (#200).

## v0.4.4 — 2026-11-01

### New

- **Mac: install the `boopstash` command from the app.** BoopStash ▸
  Install Command Line Tool…, or Settings ▸ General, links it into a folder
  on your `PATH`, for installs from the GitHub download, TestFlight or the
  App Store; the Homebrew cask already does (#212).

## v0.4.3 — 2026-10-31

### Fixed

- **Mac: the preview beside the editor keeps its size.** Dragging the
  divider now lasts through switching notes, hiding and showing the
  preview, and relaunching; it starts at half each (#207).
- **iPhone: notes after the first stayed blank with the preview on.** The
  first note opened rendered; every later one showed only its title (#206).

## v0.4.2 — 2026-10-31

### New

- **Labels on the Mac.** Put coloured labels on notes, as on GitHub
  issues: Note ▸ Labels… (⌃⌘L) or the tag button in the toolbar lists them,
  filters as you type and creates a label you name. Labels show as chips in
  the note list; click one, or check labels in the Filter menu, to list only
  the notes carrying all of them. Settings ▸ Labels creates, renames,
  recolours and deletes them.
- **Labels everywhere else.** On iPhone and iPad, notes show their labels
  as chips, and the Filter menu lists only the notes carrying every checked
  label; labels are made and assigned on the Mac. Exported files list a
  note's labels in their front matter. The `boopstash` command takes
  `--label NAME` (or `-l`) to list or search only notes carrying every
  named label, or to label a captured note, making the label if there is
  none; `--json` output includes each note's labels.
- **Report a Problem** on the Mac. Help ▸ Report a Problem… makes a note
  labelled `bug` describing the app and what is on screen: versions, sync
  state and the open note's settings, but not the note's text. A screenshot
  of the window, which shows whatever is open, and recent log lines are
  included unless you leave them out. You add what happened, and
  Help ▸ Copy as GitHub Issue copies it for an issue. The report is an
  ordinary note: it syncs if sync is on, and nothing is sent anywhere else.

### Fixed

- **The folding arrows were dots.** They are chevrons now, sized from the
  editor's font, with a gutter that grows to match.

- **Clearing a note's setting syncs.** Setting a note's highlighting back to
  automatic on one device left the old language on the others.

## v0.4.1 — 2026-10-30

### Fixed

- **The Mac editor showed no text.** The folding gutter painted over the
  note beside it, so the editor looked empty; the text was there all along.

## v0.4.0 — 2026-10-30

### New

- **Search by meaning.** A search also lists notes that say the same thing
  in other words, under "Similar in meaning": "invoice" finds "bill for
  March". Show Similar Notes on a note lists the notes closest to it. A
  small language model bundled with BoopStash reads each note on your
  device. Nothing leaves it, and the index is never synced. On the Mac,
  Settings ▸ General ▸ Search ▸ Find notes by meaning turns it off.
- **Folding** on the Mac. Blocks of code, JSON, XML and HTML elements,
  Markdown sections and indented text fold from an arrow beside their
  first line, or with Edit ▸ Folding (⌥⌘[ and ⌥⌘] in VS Code's bindings,
  ⌘- and ⌘= in JetBrains'). Folding only hides lines: the note's text,
  search, copy and export are unchanged.
- **A `boopstash` command** on the Mac. `some-command | boopstash` keeps
  the output as a note, and `boopstash list`, `search` and `show` read
  notes in a terminal, with `--json`. The Homebrew cask puts it on your
  PATH. It is sandboxed like the app: it reads only what is piped to it.
- **Format Document for Python, Go, shell, C, C++ and Java**, with Ruff,
  gofmt, shfmt and clang-format, run in BoopStash's sandboxed script
  process.
- **The language in use** shows in the language menu, marked when it was
  detected rather than chosen.
- **Toolbar buttons** for Paste as Markdown, Run Script, Show Preview and
  Preview Beside the Editor.

### Changed

- The preview renders Markdown notes only. Other notes show a placeholder,
  with a button to treat the note as Markdown.
- On the Mac, notes move into a folder shared with the `boopstash`
  command (an App Group container) on first launch. Your scripts and
  `keybindings.json` stay where they were.

### Fixed

- XML formatting keeps text, CDATA and processing instructions exactly,
  and leaves documents using `xml:space="preserve"` alone.
- Image chips are built for the visible part of a note only, with small
  thumbnails decoded off the main thread, so long notes with many images
  scroll smoothly.
- Formatting a large document can be cancelled at any point, and uses the
  indent width setting everywhere.

### Privacy

- No new network access. The language model, the formatters and the
  command all run on your device, inside the sandbox. The script process
  still has only the sandbox: WebAssembly runs without JIT (ADR 0010).
- The App Group is the only new entitlement (ADR 0009).

## v0.3.0 — 2026-10-29

### New

- **iCloud sync.** Settings ▸ General ▸ iCloud ▸ Sync with iCloud keeps your
  notes and images the same on every Mac, iPhone and iPad signed in to your
  Apple Account. It is off until you turn it on; until then BoopStash does
  not contact iCloud at all, not even to check your account. Every field of
  every note is encrypted on your device before it is uploaded; with
  Advanced Data Protection that encryption is end to end. A note changed on
  two devices at once keeps both versions: the other device's text, and
  yours as a conflict copy. Sync Now and the last sync time are in Settings.
- **BoopStash for iPhone and iPad.** The same notes, search and age filter,
  syntax highlighting and light editing (plain text, no smart punctuation),
  the Markdown preview, New Note from Clipboard, and text recognised in
  images, all on the device.
- **Share to BoopStash** on iPhone and iPad: share text, a link or up to ten
  images from any app and they become a note. Anything it cannot keep (an
  image over 20 MB, say) is named rather than dropped silently.
- **On the Mac App Store** as well as Homebrew, as one free app for Mac,
  iPhone and iPad.

### Fixed

- A note was not titled by Apple Intelligence when its text had only
  reference-style images, and images referenced that way, or from inside
  a quote, could be removed by the clean-up of unused images.
- Detecting what kind of text was pasted no longer reads all of a very
  large paste.

### Privacy

- The only network access is your own iCloud, and only with sync on. The
  app has no network entitlement: iCloud is reached through the system
  (ADR 0008).
- The App Store listing says Data Not Collected, and the iOS app's privacy
  manifest records the same.

## v0.2.0 — 2026-10-29

### New

- **Images.** Paste an image into a note (⌘V with an image on the
  clipboard), drop one on the editor or the note list, or capture an
  image-only clipboard with New Note from Clipboard, ⌃⌥⌘V or Services.
  Images are kept with the note, up to 20 MB each. In the editor each one
  shows as a chip with a thumbnail: one Backspace removes it, the caret
  steps over it, copying it copies its markdown, and a double-click opens
  it in Quick Look. Export writes images beside the notes and links them.
- **Text in images is searchable.** BoopStash reads the text of each image
  with Apple's on-device text recognition, so a word in a screenshot finds
  its note; such a match is marked "in image" in the list. Nothing leaves
  the Mac.
- **Markdown preview.** View ▸ Show Preview (⌥⌘P) shows the note rendered,
  beside the editor or in its place: headings, emphasis, lists and task
  lists, quotes, tables, highlighted code and the note's images. It is drawn
  natively and never loads anything: remote images are named, not
  fetched, and HTML in a note is shown as text.
- **Format Document** (Edit menu; ⇧⌥F with VS Code keys, ⌥⌘L with
  JetBrains keys) formats the note, or the selection, by its language:
  JSON and XML natively (JSON keeps every number, escape and key order;
  Format JSON, Sorting Keys orders keys), JavaScript, TypeScript, CSS,
  HTML, YAML and Markdown with Prettier, and SQL with sql-formatter.
  Settings ▸ Editor ▸ Formatting has the indent width, quote style, SQL
  dialect and keyword case. Text that cannot be parsed is left as it is,
  with the line and column of the problem.
- **Boop scripts.** Scripts ▸ Run Script… (⌘B) runs Boop's 71 scripts on
  the selection, each part of a multiple selection, or the whole note:
  Base64, URL and HTML encoding, hashes, case changes, sorting, JSON and
  YAML conversion and more. Run Last Script is ⇧⌘B. Your own Boop scripts go
  in the Scripts folder (Settings ▸ General ▸ Show Scripts Folder); one
  named like a built-in replaces it.

### Privacy

- Scripts and the JavaScript formatters run in a separate sandboxed
  process with no network, no files and none of your notes beyond the text
  they are given; one that runs too long is stopped (ADR 0007).
- Text recognition and the preview add no network access; the app still
  has no network entitlement.

## v0.1.1 — 2026-10-28

### New

- The app is now spelled BoopStash: BoopStash.app, its menus and the
  Services item "Save to BoopStash". Your notes and settings carry over, as
  the bundle identifier is unchanged; `brew upgrade` replaces Boopstash.app.
- BoopStash has its own icon.
- Settings ▸ Editor: the editor's font and size, and a theme for light and
  dark appearance from Solarized, GitHub, One, Gruvbox, Dracula and Nord, or
  the system's colours. A theme sets the background, text, selection and
  highlighting together. Settings are now in General, Editor and Keyboard tabs.

### Fixes

- The app reports its real version (0.1.0 called itself 1.0 in About and
  Finder).
- Line commands (move, duplicate, delete line) keep each line's own ending,
  including Windows CRLF.
- Paste as Markdown: link addresses with spaces, parentheses, backslashes or
  control characters no longer break the link; brackets in link text are
  escaped; spaces at a link's edges stay in the sentence; and the command is
  available only while a note's editor has focus.
- Dropped files: a file that grows, or comes from a pipe, is read in full up
  to the 5 MB limit and no further, and a drop is credited to the app it came
  from at the moment of the drop.
- Titles: indented JSON is still recognised as JSON, a failed Apple
  Intelligence title is retried rather than recorded, and turning that
  setting off discards replies still on their way. Notes that start with a
  very long run of blank lines are titled without reading all of them.
- Export: titles with characters YAML cannot hold as written (such as
  U+FFFE) are escaped in the front matter.
- A save from ⌃⌥⌘V that fails brings the window forward so the reason is
  visible.

## v0.1.0 — 2026-10-28

The first release: a scratch pad for macOS that keeps what you paste.

### Install

- `brew install --cask lemehmet/boopstash/boopstash`, or the `.zip` from the
  release. Signed with Developer ID and notarized; universal (Apple Silicon
  and Intel); macOS 26 or newer.

### Notes

- A list of notes, newest edit first, with a filter that matches anywhere
  inside words, a title/content scope and an edited-within choice (today, 7
  or 30 days).
- Notes name themselves, with Apple's on-device model where available and
  from their first meaningful line otherwise; a title you type is kept.
- File ▸ Export All Notes… writes every note as a markdown file with its dates
  and source app in front matter.

### Editing

- An editor that leaves your text alone: no smart quotes, dashes or
  auto-pairing, ⌘V always pastes plain text, Tab and Shift-Tab indent, and
  key bindings follow VS Code (or JetBrains, or Emacs) with an optional
  Linux-habits layer and a VS Code-style `keybindings.json`.
- Syntax highlighting for JSON, YAML, TOML, XML, HTML, CSS, Markdown, SQL,
  JavaScript, TypeScript, Python, Ruby, shell, Go, Rust, C, C++, Java, Swift
  and diffs, picked from the note's content and kept up as you type. The
  toolbar's language menu forces a language, or plain text, for a note.
- Paste as Markdown (⌥⇧⌘V) turns copied web pages, Slack or Google Docs into
  markdown.

### Capture

- File ▸ New Note from Clipboard (⌥⌘N), a global ⌃⌥⌘V from any app,
  Services ▸ Save to Boopstash, and dropping text or a text file on the list.
- Password-manager and transient clipboard items are never stored, by any of
  these or by pasting into a note.
