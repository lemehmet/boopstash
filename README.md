# BoopStash

A scratch pad for macOS that remembers. Paste a snippet, an agent's output or a
screenshot, and find it again next week by what it was about, when you copied
it, or where it came from. An iOS companion syncs through your own iCloud.

> **Status: pre-alpha.** The plan is in
> [`docs/plan/milestones.md`](docs/plan/milestones.md) and the decisions behind
> it are in [`docs/adr/`](docs/adr/).

<!-- help:mac -->
## Install

With [Homebrew](https://brew.sh):

```sh
brew install --cask lemehmet/boopstash/boopstash
```

Naming the cask in full trusts it for Homebrew's third-party tap check. The
app is signed with Developer ID and notarized by Apple, so it opens without a
Gatekeeper prompt. Or download the `.zip` from
[releases](https://github.com/lemehmet/boopstash/releases); each ships a
SHA-256 checksum:

```sh
shasum -a 256 -c BoopStash-0.1.1.zip.sha256
```

<!-- help:end -->
## What it is for

[Boop](https://github.com/IvanMathy/Boop) is a superb scratch pad: a buffer to
paste into, format and transform. BoopStash starts from the same idea and
changes three things:

- **Buffers persist.** Every note is kept, titled for you on-device, and
  searchable by title, content and age.
- **The editor stays out of the way.** No auto-closing quotes, no smart
  punctuation, Tab indents, and key bindings follow VS Code (or JetBrains, or
  Emacs) instead of AppKit's defaults.
- **Images are notes too.** Paste a screenshot; its text is recognised on-device
  and becomes searchable, and can be copied back out, a table still in rows.

Boop's scripts keep working.

<!-- help:mac -->
## Several notes at once

In the list, ⌘ click, ⇧ click or ⌘A selects several notes. The pane beside
the list then shows how many are selected, with three things to do to all of
them; the same three are on the selection's context menu. A right click on a
note outside the selection acts on that note alone.

- **Labels…** (⌃⌘L) opens a checklist with the labels every selected note
  carries already ticked. Type to filter, ↑ and ↓ to move, Return to tick.
  **Apply** (⌘Return) replaces the labels on all the selected notes with the
  ticked ones, so a label left unticked comes off every one of them.
- **Export Selected Notes…** (File menu, ⌥⇧⌘E) writes them to a new dated
  folder as Export All Notes… does: a Markdown file per note, with its
  labels and the images it shows.
- **Delete** (⌘⌫ with the list in focus, or the Note menu) asks before it
  deletes two or more notes. There is no trash and no undo, and with iCloud
  sync on the notes go from your other devices too.

If a filter hides some of the selected notes, they leave the selection: the
actions reach only notes you can see.

## Keys

The Note menu's keys work with the editor, the list or the filter holding
the keyboard:

| Key | Command |
| --- | --- |
| ⌥⌘↑ and ⌥⌘↓ | **Previous Note** and **Next Note**: through the list as it is shown (filtered, or the similar notes), stopping at its ends. The keyboard stays where it was: in the editor it is the next note's editor, in the list or the filter it stays there. |
| ⌃⌘L | **Labels…** for the open note, or for all the selected notes. |
| ⌃⌥⌘L | **Remove All Labels** from the open note, or from every selected note; it asks first when more than one note would lose labels. |

In the editor, the keys follow the preset chosen in **Settings ▸ Keyboard**
(VS Code, JetBrains or Emacs). BoopStash's own commands have the same keys in
all three:

| Key | Command |
| --- | --- |
| ⌃⌥C, ⌃⌥R, ⌃⌥L, ⌃⌥T | **Select Cell**, **Select Row**, **Select Column** and **Select Table**, with the caret in a table (Edit ▸ Table). |
| ⌃⌘V | **Clean Up Pasted Text**. |
| ⌥⇧⌘V | **Paste as Markdown**. |
| ⌥⌘[ and ⌥⌘] | **Fold** and **Unfold** the block at the caret, in VS Code and Emacs; ⌘- and ⌘= in JetBrains. |
| ⇧⌥⌘[ and ⇧⌥⌘] | **Fold All** and **Unfold All**, in VS Code and Emacs; ⇧⌘- and ⇧⌘= in JetBrains. |

Any editor key can be changed or taken away in `keybindings.json`
(**Settings ▸ Keyboard ▸ Show keybindings.json**), which is in VS Code's
format: `{"key": "ctrl+cmd+v", "command": "-cleanUpPastedText"}` takes ⌃⌘V
away from the cleanup. A key pressed with Shift is named by the character
Shift makes of it, so ⇧⌥⌘[ is `shift+alt+cmd+{` and ⇧⌘- is `shift+cmd+_`.
While VoiceOver is on it keeps ⌃⌥ with a letter for itself, so ⌃⌥C, ⌃⌥R,
⌃⌥L and ⌃⌥T do not reach BoopStash; the table commands are then in
Edit ▸ Table, or give them keys of your own: `{"key": "ctrl+cmd+t",
"command": "selectTable"}`.

The Edit menu shows these keys beside its items (Format Document, Clean Up
Pasted Text, Edit ▸ Table and Edit ▸ Folding), as they are now: the preset's
key, or the one `keybindings.json` gives the command. When a command has
several keys the menu shows one: a key from `keybindings.json` before the
preset's, and of two from the file the later one. A command whose key was
taken away shows none and still works from the menu. A key without ⌘, ⌃ or
⌥ in it (a letter, Tab) works in the editor but is not shown, since in a
menu it would be a key that types. A key in the menu is still the editor's:
it runs the command while the editor has the keyboard and does nothing
elsewhere.

## Command line

The app carries a sandboxed `boopstash` command. The Homebrew cask puts
it on your `PATH`. Otherwise choose **BoopStash ▸ Install Command Line
Tool…** and pick a folder on your `PATH`, or link it yourself:
`ln -s /Applications/BoopStash.app/Contents/Helpers/boopstash /usr/local/bin/`.

```sh
kubectl get pods -o yaml | boopstash --title "pods before the upgrade"
boopstash < notes.txt              # the command reads only standard input
make 2>&1 | boopstash --label build-log  # makes the label if there is none
boopstash list --days 7
boopstash list --label bug -l "needs review"  # notes carrying both
boopstash search retry backoff --json
boopstash show 1a2b3c4d            # the ID list and search print
```

It works on the notes the app keeps, and the app shows what it adds at
once. Open BoopStash once first; it moves its notes where the command can
reach them. Like the app, the command has no network
access and can't read files you name; it only reads what is piped in.

<!-- help:end -->
## Privacy

- Your notes stay on your devices and in your own iCloud. There is no
  BoopStash server.
- iCloud sync is optional. Every note and image is
  encrypted on your device before it is uploaded. With
  [Advanced Data Protection](https://support.apple.com/en-us/102651) turned on,
  that encryption is end to end: only your devices hold the keys, and Apple
  cannot read your notes. Without it, iCloud uses keys Apple can access, as it
  does for most iCloud data. If you sync, consider turning it on.
- No analytics, no crash reporting service, no update checks. Help ▸ Check
  for Updates… only opens the releases page in your browser.
- Titles, search by meaning and text in images run on your device, with
  Apple's frameworks and a small bundled model. Nothing is sent to a cloud
  model.
- The one thing that can go elsewhere is off until you set it up: on the Mac,
  **Settings → Model** takes the address of a language model you run yourself
  (llama.cpp, Ollama, LM Studio and the like), and the script workbench can
  then ask it for a first draft of a script, or to fix one. Generate sends
  your instruction, the sample the workbench shows you first, and any lines
  you marked as examples; Fix sends the script, its errors and what you say
  is wrong, and some lines of the text with their output only if you tick
  that. Each goes only when you press the button, only to the address you
  typed, and only what the workbench shows first. A mark beside them says
  where that is, and warns when it is not your Mac or
  your local network. BoopStash picks no service and ships no key.
- The app never watches your clipboard. It reads it only when you paste or
  capture. If you want a clipboard history, macOS has one: turn on
  **System Settings → Spotlight → Clipboard**, then press ⌘Space, ⌘4.

[`SECURITY.md`](SECURITY.md) has the full list of what the app can and cannot
reach.

## Requirements

macOS 26 or newer. The iOS companion needs iOS 26. On-device titles need Apple
Silicon with Apple Intelligence turned on; without it, titles fall back to
simple rules.

<!-- help:mac -->
## Building from source

Requires Xcode 26 or newer and [mise](https://mise.jdx.dev), which pins
[Tuist](https://tuist.dev):

```sh
mise install
mise exec -- tuist install
mise exec -- tuist generate
```

That opens `Boopstash.xcworkspace`. The generated project is never committed.
From the command line:

```sh
mise exec -- tuist test BoopstashCore   # unit tests
mise exec -- tuist build Boopstash      # the macOS app
```

<!-- help:end -->
## Acknowledgements

BoopStash is inspired by [Boop](https://github.com/IvanMathy/Boop) by Ivan
Mathy. It is a separate project, not affiliated with Boop.

## License

[Apache-2.0](LICENSE).
