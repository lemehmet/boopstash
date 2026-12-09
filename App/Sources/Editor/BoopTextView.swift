import AppKit
import os
import UniformTypeIdentifiers
import BoopstashCore

/// The note editor: a TextKit 2 `NSTextView` with every automatic
/// substitution off and key handling routed through Core's `Keymap`
/// (ADR 0003, ADR 0006).
final class BoopTextView: NSTextView {
    var keymap = Keymap()
    var indentUnit = "    "
    /// Shows a one-line message in the window (the app's banner).
    var showMessage: ((String) -> Void)?
    /// Told when the editor gains or loses keyboard focus, so menu commands
    /// that only make sense in an editor can be disabled elsewhere (#25).
    var onFocusChange: ((Bool) -> Void)?

    /// The editor's undo stack, its own and not the window's. A text
    /// view's undo actions point at it without keeping it alive, and the
    /// window outlives every editor it shows (each note gets a new one):
    /// on the window's stack, ⌘Z after the editor went called into freed
    /// memory. This one goes when the view does.
    ///
    /// The window's Undo and Redo act on the window's stack whatever this
    /// returns, so the view takes the two commands itself.
    private let ownUndoManager = UndoManager()
    override var undoManager: UndoManager? { ownUndoManager }
    @objc func undo(_ sender: Any?) { ownUndoManager.undo() }
    @objc func redo(_ sender: Any?) { ownUndoManager.redo() }

    // MARK: Chips (#52)

    /// An attachment's file, or nil when it is missing; set by the host.
    /// While nil, references show as their markdown.
    var attachmentURL: ((UUID) -> URL?)? {
        didSet { scheduleChipUpdate() }
    }
    var chipViews: [ChipView] = []
    var chipRanges: [NSRange] = []
    var chipUpdate: Task<Void, Never>?
    var quickLookSource: QuickLookSource?
    /// An image's text for Copy Text from Image and Insert Text Below
    /// (#243), read on demand when it has not been yet; set by the host.
    var imageText: (@MainActor (UUID) async -> ImageTextRead)?
    /// Told when the selection becomes, or stops being, an image whose text
    /// can be copied: the Edit menu's items follow it.
    var onImageSelectionChange: (() -> Void)?
    var hadSelectedImage = false
    /// The references pending Insert Text Below commands follow (#255).
    /// Weak: an insert owns its anchor, and is gone when it finishes.
    let insertAnchors = NSHashTable<InsertAnchor>.weakObjects()
    /// Chips are rebuilt as the view scrolls: only visible references get
    /// one (#95).
    var chipScrollObserver: NSObjectProtocol?
    /// Small thumbnails, decoded off the main thread, kept within a memory
    /// budget (#95). One per URL, with the version of the file it is of
    /// (#296): a file replaced at its URL is decoded again.
    @MainActor static let thumbnails: NSCache<NSURL, ChipThumbnail> = {
        let cache = NSCache<NSURL, ChipThumbnail>()
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    /// Every editor waiting for a thumbnail that is being decoded: all of
    /// them rebuild their chips when it is ready.
    @MainActor static var decoding: [URL: NSHashTable<BoopTextView>] = [:]
    /// The decodes under way, each for one version of its file: a rebuild
    /// does not start another for the same version, and a decode of bytes
    /// since replaced is dropped (#296).
    @MainActor static var decodes = ThumbnailDecodes<URL, FileVersion>()

    private var foldScrollObserver: NSObjectProtocol?

    isolated deinit {
        if let chipScrollObserver { NotificationCenter.default.removeObserver(chipScrollObserver) }
        if let foldScrollObserver { NotificationCenter.default.removeObserver(foldScrollObserver) }
    }

    override func didChangeText() {
        super.didChangeText()
        tableDrag = nil
        // Ranges at once, for the next keystroke's snapping and deletion;
        // only the chip views wait for layout.
        chipRanges = attachmentURL == nil ? [] : AttachmentReference.matches(in: string).map(\.range)
        scheduleChipUpdate()
        find.textDidChange()
        // An undo can bring back a reference already selected.
        imageSelectionMayHaveChanged()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { scheduleChipUpdate() }
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        let previous = selectedRange()
        if !selectingCells {
            intendedTableBlock = nil
            tableAnchor = nil
        }
        super.setSelectedRanges(stillSelecting ? ranges : snapped(ranges, from: previous), affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting {
            selectedRanges.forEach { folding.reveal($0.rangeValue) }
            find.selectionDidChange()
            imageSelectionMayHaveChanged()
        }
    }

    // MARK: - Table selection

    /// With Drag Selects Cells on, a click or drag in a table is the table
    /// code's; with a modifier other than Shift it is AppKit's as ever.
    override func mouseDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if dragSelectsCells, modifiers.isSubset(of: .shift),
           tableMouseDown(at: characterIndexForInsertion(at: convert(event.locationInWindow, from: nil)),
                          clicks: event.clickCount, extending: modifiers.contains(.shift)) {
            // What AppKit's own mouse down does first: a click from the
            // sidebar or the find widget gives the editor the keyboard.
            if window?.firstResponder !== self { window?.makeFirstResponder(self) }
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard tableDrag != nil else { return super.mouseDragged(with: event) }
        tableMouseDragged(to: characterIndexForInsertion(at: convert(event.locationInWindow, from: nil)))
        autoscroll(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard tableDrag != nil else { return super.mouseUp(with: event) }
        tableDrag = nil
    }

    /// Whole cells of a table are copied, cut and dragged as the cells
    /// they are; any other selection as AppKit writes it.
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard types.contains(where: { $0 == .string || $0.rawValue == "NSStringPboardType" }), let text = tableCopyText else {
            return super.writeSelection(to: pboard, types: types)
        }
        pboard.declareTypes([.string], owner: nil)
        return pboard.setString(text, forType: .string)
    }

    /// A reference goes in one keystroke, as one undo step.
    override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, let chip = chipRanges.first(where: { NSMaxRange($0) == selection.location }) {
            setSelectedRange(chip)
        }
        super.deleteBackward(sender)
    }

    override func deleteForward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, let chip = chipRanges.first(where: { $0.location == selection.location }) {
            setSelectedRange(chip)
        }
        super.deleteForward(sender)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocusChange?(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocusChange?(false) }
        return resigned
    }

    /// Whether this editor takes the keyboard when it comes into a window.
    private var takesKeyboardInWindow = false

    /// Its note has loaded: the editor takes the keyboard, or leaves it
    /// where it is. SwiftUI loads a new editor before putting it in the
    /// window, and how much later that is varies, so an editor in no window
    /// takes the keyboard as it comes into one (#345). Asking the window on
    /// the next turn of the main queue was sometimes too early, and then
    /// nothing had the keyboard.
    func noteLoaded(takingKeyboard: Bool) {
        takesKeyboardInWindow = takingKeyboard && window == nil
        if takingKeyboard { window?.makeFirstResponder(self) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard takesKeyboardInWindow, let window else { return }
        takesKeyboardInWindow = false
        window.makeFirstResponder(self)
    }
    let syntax = SyntaxPainter()
    /// Folded blocks (#155), the view's alone.
    let folding = Folding()
    private(set) var foldGutter: FoldGutter?

    // Table selection (TableSelection.swift).
    /// Where the editor's own settings are read; a test gives its own.
    var settings = UserDefaults.standard
    /// The rectangle of cells the selection was last made from, which
    /// Copy takes while it is still what is selected.
    var intendedTableBlock: TextTable.Block?
    /// Where the last click or drag in a table began, for a Shift click.
    var tableAnchor: Int?
    /// The drag over cells under way, between mouse down and mouse up.
    /// `moved` once it has left the character it began on. It is the
    /// text's at mouse down, so a change of text ends it.
    var tableDrag: (table: TextTable, anchor: Int, moved: Bool)?
    /// True while the table code sets the selection; any other change of
    /// selection forgets the block and the anchor.
    var selectingCells = false
    /// Find and replace, VS Code's way; in place of AppKit's find bar.
    let find = FindController()

    /// Always `init(usingTextLayoutManager: true)`: the frame-based
    /// initializers can build a TextKit 1 view (ADR 0006).
    static func makeScrollable() -> (NSScrollView, BoopTextView) {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let view = BoopTextView(usingTextLayoutManager: true)
        view.autoresizingMask = [.width]
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.textContainerInset = NSSize(width: 12, height: 12)
        view.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        view.drawsBackground = false
        view.allowsUndo = true
        view.disableSubstitutions()
        scroll.documentView = view
        view.syntax.attach(to: view)
        view.attachFolding(to: scroll)
        view.find.attach(to: scroll, view: view)
        FindKeys.install()
        assert(view.textLayoutManager != nil, "the editor fell back to TextKit 1")
        return (scroll, view)
    }

    // MARK: - Folding (#155)

    private func attachFolding(to scroll: NSScrollView) {
        folding.view = self
        textLayoutManager?.textContentManager?.delegate = folding
        let gutter = FoldGutter(scrollView: scroll, editor: self)
        foldGutter = gutter
        scroll.verticalRulerView = gutter
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        folding.onChange = { [weak gutter] in gutter?.needsDisplay = true }
        syntax.onFoldRegions = { [weak self] in self?.folding.setRegions($0) }
        syntax.onEdit = { [weak self] edited, delta, text in self?.folding.edited(edited, delta: delta, text: text) }
        if let clip = scroll.contentView as NSClipView? {
            clip.postsBoundsChangedNotifications = true
            foldScrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak gutter] _ in
                MainActor.assumeIsolated { gutter?.needsDisplay = true }
            }
        }
    }

    private var caretLine: Int { folding.line(at: selectedRange().location) }

    /// View ▸ Fold: the innermost open block around the caret.
    @objc func fold(_ sender: Any?) { folding.fold(at: caretLine) }
    @objc func unfold(_ sender: Any?) { folding.unfold(at: caretLine) }
    @objc func foldAll(_ sender: Any?) { folding.foldAll() }
    @objc func unfoldAll(_ sender: Any?) { folding.unfoldAll() }

    // MARK: - Appearance

    /// The font and themes from Settings ▸ Editor.
    var editorAppearance = EditorAppearance() {
        didSet { if editorAppearance != oldValue { applyAppearance() } }
    }

    /// The theme for the appearance macOS is in now; nil is the system's.
    var activeTheme: Theme? {
        editorAppearance.theme(dark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    }

    func applyAppearance() {
        let font = EditorSettings.font(for: editorAppearance)
        let theme = activeTheme
        let text = theme.map { NSColor($0.foreground) } ?? .textColor
        self.font = font
        foldGutter?.fontDidChange()
        if let storage = textStorage, storage.length > 0 {
            storage.beginEditing()
            storage.addAttributes([.font: font, .foregroundColor: text], range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }
        typingAttributes = [.font: font, .foregroundColor: text]
        textColor = text
        if let theme {
            drawsBackground = true
            backgroundColor = NSColor(theme.background)
            insertionPointColor = NSColor(theme.caret)
            selectedTextAttributes = [.backgroundColor: NSColor(theme.selection)]
        } else {
            drawsBackground = false
            backgroundColor = .textBackgroundColor
            insertionPointColor = .textInsertionPointColor
            selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]
        }
        enclosingScrollView?.drawsBackground = theme != nil
        enclosingScrollView?.backgroundColor = backgroundColor
        syntax.theme = theme
        SyntaxPainter.markForRedisplay(self)
        // Chips take the theme's colours.
        scheduleChipUpdate()
    }

    /// Light and dark themes switch with the system appearance.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
    }

    /// Replaces the whole text with another note's, and highlights it.
    /// `sameNote` says the text is another version of the note already
    /// shown (an iCloud merge, #255). It is a load like any other, and
    /// `documentGeneration` counts it: only a pending Insert Text Below
    /// tells the two apart, to find its image again in the merged text.
    func load(_ text: String, syntax choice: SyntaxChoice = .automatic, sameNote: Bool = false) {
        tableDrag = nil
        // A format still running belongs to the previous note.
        formatting?.cancel()
        documentGeneration += 1
        // A workbench is one note's (#285). Another version of the same
        // note leaves it open, and its Keep refuses until it has run again.
        if !sameNote, let workbench {
            workbench.close(refocus: false)
            showMessage?("The script workbench closed with its note. Its script is there the next time it opens.")
        }
        // Pending inserts, and those whose reference is still in the text:
        // replacing the text loses every one of them. One that lost its
        // reference to an edit stays lost, so a reload does not put the
        // text under another copy of the image.
        let pending = insertAnchors.allObjects
        let followed = pending.filter { $0.range != nil }
        let previous = followed.isEmpty ? "" : string
        syntax.replacingDocument { string = text }
        if sameNote {
            followed.forEach { $0.reloaded(from: previous, to: text) }
        } else {
            pending.forEach { $0.anotherNoteLoaded() }
        }
        // Folds are offsets into one note (ADR 0006).
        folding.load(text)
        find.documentReplaced()
        // The previous note's chips and ranges go now, not after the
        // deferred rebuild: a keystroke in between would act on them (#94).
        chipViews.forEach { $0.removeFromSuperview() }
        chipViews = []
        chipRanges = attachmentURL == nil ? [] : AttachmentReference.matches(in: text).map(\.range)
        // A replaced document sends no didChangeText.
        scheduleChipUpdate()
        imageSelectionMayHaveChanged()
        // The new text arrives in the default font and colour.
        applyAppearance()
        syntax.load(text, choice: choice)
    }

    // MARK: - Substitutions

    func disableSubstitutions() {
        isRichText = false
        importsGraphics = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        smartInsertDeleteEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        inlinePredictionType = .no
        mathExpressionCompletionType = .no
        writingToolsBehavior = .none
    }

    // Edit ▸ Substitutions would turn these back on, and AppKit persists the
    // choice in user defaults for every text view. Refuse and grey them out.
    override func toggleAutomaticQuoteSubstitution(_ sender: Any?) {}
    override func toggleAutomaticDashSubstitution(_ sender: Any?) {}
    override func toggleAutomaticTextReplacement(_ sender: Any?) {}
    override func toggleAutomaticSpellingCorrection(_ sender: Any?) {}
    override func toggleAutomaticLinkDetection(_ sender: Any?) {}
    override func toggleAutomaticDataDetection(_ sender: Any?) {}
    override func toggleSmartInsertDelete(_ sender: Any?) {}
    override func toggleAutomaticTextCompletion(_ sender: Any?) {}

    private static let refusedToggles: Set<Selector> = [
        #selector(toggleAutomaticQuoteSubstitution(_:)),
        #selector(toggleAutomaticDashSubstitution(_:)),
        #selector(toggleAutomaticTextReplacement(_:)),
        #selector(toggleAutomaticSpellingCorrection(_:)),
        #selector(toggleAutomaticLinkDetection(_:)),
        #selector(toggleAutomaticDataDetection(_:)),
        #selector(toggleSmartInsertDelete(_:)),
        #selector(toggleAutomaticTextCompletion(_:)),
    ]

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if let action = item.action, Self.refusedToggles.contains(action) { return false }
        if let undoes = ownUndoManager.validatesUndoOrRedo(item) { return undoes }
        if item.action == #selector(formatDocument(_:)) {
            return isEditable && DocumentFormatter.canFormat(syntax.currentLanguage)
        }
        if item.action == #selector(formatJSONSortingKeys(_:)) {
            return isEditable && DocumentFormatter.canFormat(syntax.currentLanguage, style: .sortedKeys)
        }
        if item.action == #selector(cleanUpPastedText(_:)) {
            return isEditable
        }
        if item.action == #selector(copyTextFromImage(_:)) {
            return imageText != nil && selectedImage != nil
        }
        if item.action == #selector(insertImageTextBelow(_:)) {
            return isEditable && imageText != nil && selectedImage != nil
        }
        if item.action == #selector(pasteAsMarkdown(_:)) {
            return isEditable && NSPasteboard.general.availableType(from: [.html, .rtf, .string]) != nil
        }
        // The standard find actions drive the find widget; AppKit would
        // refuse them with its find bar off.
        if item.action == #selector(performTextFinderAction(_:)) {
            return validatesFindItem(NSTextFinder.Action(rawValue: item.tag))
        }
        if item.action == #selector(performFindPanelAction(_:)) {
            return validatesFindItem(Self.textFinderAction(for: NSFindPanelAction(rawValue: UInt(item.tag))))
        }
        return super.validateUserInterfaceItem(item)
    }

    // MARK: - Find and replace

    private func validatesFindItem(_ action: NSTextFinder.Action?) -> Bool {
        switch action {
        case .setSearchString: selectedRange().length > 0
        case .replace, .replaceAll, .replaceAndFind: isEditable
        // The widget has no "in selection" scope: these would act on the
        // whole note under a narrower name, so they are refused.
        case .replaceAllInSelection, .selectAll, .selectAllInSelection: false
        default: true
        }
    }

    /// The editor a responder stands for: the view itself, or the one
    /// whose find widget's field has the keyboard (the field editor is the
    /// first responder then, and the widget is part of using the editor).
    static func editor(for responder: NSResponder?) -> BoopTextView? {
        responder as? BoopTextView ?? FindPanel.focused(by: responder)?.controller.view
    }

    /// Edit ▸ Find ▸ Find…, Find and Replace…, Find Next, Find Previous,
    /// Use Selection for Find: the menu's items, with the standard tags.
    override func performTextFinderAction(_ sender: Any?) {
        guard let tag = (sender as? (any NSValidatedUserInterfaceItem))?.tag else { return }
        perform(NSTextFinder.Action(rawValue: tag))
    }

    func perform(_ action: NSTextFinder.Action?) {
        switch action {
        case .showFindInterface: find.show(replace: false)
        case .showReplaceInterface: find.show(replace: true)
        case .nextMatch: find.next()
        case .previousMatch: find.previous()
        case .setSearchString: find.useSelection()
        case .replace, .replaceAndFind: find.replaceCurrent()
        case .replaceAll: find.replaceAll()
        case .hideFindInterface, .hideReplaceInterface: find.hide()
        default: break
        }
    }

    /// The older find-panel selector, translated case by case rather than
    /// by tag, so nothing rests on the two enums' numbering.
    override func performFindPanelAction(_ sender: Any?) {
        guard let tag = (sender as? (any NSValidatedUserInterfaceItem))?.tag else { return }
        perform(Self.textFinderAction(for: NSFindPanelAction(rawValue: UInt(tag))))
    }

    static func textFinderAction(for action: NSFindPanelAction?) -> NSTextFinder.Action? {
        switch action {
        case .showFindPanel: .showFindInterface
        case .next: .nextMatch
        case .previous: .previousMatch
        case .replaceAll: .replaceAll
        case .replace: .replace
        case .replaceAndFind: .replaceAndFind
        case .setFindString: .setSearchString
        case .replaceAllInSelection: .replaceAllInSelection
        case .selectAll: .selectAll
        case .selectAllInSelection: .selectAllInSelection
        default: nil
        }
    }

    /// Edit ▸ Find's items, which SwiftUI's menu sends to the first
    /// responder; the keys go through `FindKeys` instead.
    @objc func showFind(_ sender: Any?) { find.show(replace: false) }
    @objc func showFindAndReplace(_ sender: Any?) { find.show(replace: true) }
    @objc func findNextMatch(_ sender: Any?) { find.next() }
    @objc func findPreviousMatch(_ sender: Any?) { find.previous() }
    @objc func useSelectionForFind(_ sender: Any?) { find.useSelection() }

    /// Escape in the editor closes the widget, as in VS Code.
    override func cancelOperation(_ sender: Any?) {
        if find.isShown {
            find.hide()
        } else {
            nextResponder?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: sender)
        }
    }

    /// Match highlights go under the text. With a background of the
    /// view's own they follow its fill; without one nothing draws a
    /// background, so they go first in `draw`.
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        if drawsBackground { find.drawHighlights(in: rect) }
    }

    override func draw(_ dirtyRect: NSRect) {
        if !drawsBackground { find.drawHighlights(in: dirtyRect) }
        super.draw(dirtyRect)
    }

    // MARK: - Scripts

    /// Runs a Boop script (ADR 0005) on each selected range, or on the whole
    /// note, in the script service (ADR 0007). The result is one undoable
    /// edit named after the script; what the script posts goes to the
    /// banner. If the note changed while the script ran, the result is
    /// dropped rather than written over the newer text.
    ///
    /// With `preview` the result is not applied: it is shown as a diff
    /// (#245), and applied only when Keep is chosen there.
    func run(_ script: BoopScript, with runner: LiveScriptRunner, preview: Bool = false) async {
        // A built-in command (#244) is Swift in Core, not a script.
        if let command = script.builtIn {
            await run(command, preview: preview).value
            return
        }
        let fullText = string
        let selections = selectedRanges.map(\.rangeValue)
        // Another note loaded while the script runs is another note even
        // when its text is the same.
        let generation = documentGeneration
        let request = ScriptRequest(scriptName: script.name, source: script.source,
                                    states: ScriptEdits.states(fullText: fullText, selections: selections))
        let started = Date()
        let response = await runner.run(request)
        let elapsed = Date().timeIntervalSince(started)
        if script.isBundled {
            Log.scripts.info("script \(script.name, privacy: .public): \(response.outputs.count) outputs, \(response.errors.count) errors, \(elapsed, format: .fixed(precision: 2)) s")
        } else {
            Log.scripts.info("user script \(script.name, privacy: .private): \(response.outputs.count) outputs, \(response.errors.count) errors, \(elapsed, format: .fixed(precision: 2)) s")
        }
        if !response.errors.isEmpty {
            NSSound.beep()
            showMessage?(response.shownErrors.joined(separator: " "))
        } else if let info = response.infos.last {
            showMessage?(info)
        }
        guard !response.outputs.isEmpty else { return }
        // The note was closed (another one selected) while the script ran.
        guard window != nil else {
            showMessage?("\(script.name) finished after its note was closed, so its result was not applied.")
            return
        }
        guard documentGeneration == generation, TextDiff.identical(string, fullText) else {
            showMessage?("\(script.name) finished after the note changed, so its result was not applied.")
            return
        }
        guard let edits = ScriptEdits.replacements(fullText: fullText, selections: selections, response: response) else { return }
        if preview {
            await review(edits, of: fullText, named: script.name, generation: generation).value
        } else {
            apply(edits, actionName: script.name)
        }
    }

    // MARK: - Review before applying

    /// Shows what `edits` would do to the note as a diff, on a sheet, and
    /// applies them only if Keep is chosen (#245). The note is untouched
    /// until then, and stays untouched on Discard. When the edits change
    /// nothing there is nothing to review: no sheet, and the banner says
    /// so. `snapshot` is the text the edits were made for.
    ///
    /// The diff is worked out off the main thread, as a long one takes a
    /// moment. A sheet on its way out is waited for: the script picker
    /// that started this is still closing when a fast result arrives.
    /// The task ends when the sheet is up, or when it is known not to be.
    ///
    /// `generation` is the editor's document generation when the edits'
    /// text was read, for a caller that waited on something since (a
    /// script running in the service): another note loaded meanwhile is
    /// another note even with the same text. Without it, now.
    @discardableResult
    func review(_ edits: [(NSRange, String)], of snapshot: String, named name: String, generation: Int? = nil) -> Task<Void, Never> {
        let generation = generation ?? documentGeneration
        guard documentGeneration == generation, TextDiff.identical(string, snapshot) else {
            showMessage?("\(name) finished after the note changed, so its result was not shown.")
            return Task {}
        }
        // One review at a time. The script workbench is a window of its
        // own (#285) and does not stand in the way: whichever of the two
        // is kept second is refused by `applyReviewed`.
        guard pendingReview == nil, !reviewStarting else {
            NSSound.beep()
            showMessage?("\(name) could not show its changes while another sheet is open.")
            return Task {}
        }
        reviewStarting = true
        let wait = reviewSheetWait
        return Task { [weak self] in
            let content = await Task.detached(priority: .userInitiated) {
                DiffReviewContent.make(fullText: snapshot, edits: edits)
            }.value
            guard let self else { return }
            defer { self.reviewStarting = false }
            guard !content.isEmpty else {
                self.showMessage?("\(name) would change nothing.")
                return
            }
            let deadline = ContinuousClock.now + wait
            while self.window?.attachedSheet != nil, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(25))
            }
            guard self.documentGeneration == generation, TextDiff.identical(self.string, snapshot) else {
                self.showMessage?("\(name) finished after the note changed, so its result was not shown.")
                return
            }
            // Never over a sheet that is staying.
            guard let window = self.window, window.attachedSheet == nil else {
                NSSound.beep()
                self.showMessage?("\(name) could not show its changes while another sheet is open.")
                return
            }
            let sheet = DiffReviewPresenter.present(
                title: name, content: content, over: window,
                keep: { [weak self] in self?.keepPendingReview() },
                discard: { [weak self] in self?.discardPendingReview() })
            self.pendingReview = PendingReview(name: name, edits: edits, snapshot: snapshot, generation: generation,
                                               content: content, sheet: sheet)
        }
    }

    /// Keep: closes the review and applies its edits as one undoable edit
    /// named after what made them, unless the note is no longer the text
    /// they were made for; then nothing is applied and the banner says so.
    func keepPendingReview() {
        guard let review = endPendingReview() else { return }
        guard applyReviewed(review.edits, of: review.snapshot, generation: review.generation, named: review.name) else {
            NSSound.beep()
            showMessage?("The note changed while \(review.name) was being reviewed, so nothing was applied.")
            return
        }
    }

    /// The check every reviewed change passes before it reaches the note,
    /// the review sheet's and the script workbench's (#247) alike: the
    /// edits are applied, as one undoable edit named `name`, only if the
    /// note is still the document (`generation`) and the text (`snapshot`,
    /// code unit for code unit) they were made for. False when it is not,
    /// and then nothing is applied.
    @discardableResult
    func applyReviewed(_ edits: [(NSRange, String)], of snapshot: String, generation: Int, named name: String) -> Bool {
        guard documentGeneration == generation, TextDiff.identical(string, snapshot) else { return false }
        apply(edits, actionName: name)
        return true
    }

    /// Discard, or Escape: closes the review. The note and its undo stack
    /// are as they were.
    func discardPendingReview() {
        endPendingReview()
    }

    @discardableResult
    private func endPendingReview(refocus: Bool = true) -> PendingReview? {
        guard let review = pendingReview else { return nil }
        pendingReview = nil
        if let sheet = review.sheet, let parent = sheet.sheetParent {
            parent.endSheet(sheet)
        }
        review.sheet?.orderOut(nil)
        if refocus { window?.makeFirstResponder(self) }
        return review
    }

    /// An editor leaving its window takes its review with it: the sheet
    /// would otherwise stay on a window whose note it no longer belongs
    /// to. Its workbench closes too.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window {
            endPendingReview(refocus: false)
            workbench?.close(refocus: false)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    /// Edit ▸ Clean Up Pasted Text (#244), also in the script picker.
    @objc func cleanUpPastedText(_ sender: Any?) {
        run(.cleanUpPastedText)
    }

    /// Runs a built-in command on each selected range, or on the whole
    /// note, the way a script runs: one undoable edit named after the
    /// command. The work is done off the main thread, as formatting is,
    /// and applied only if the note and selection are as they were. When
    /// nothing would change, nothing is applied (the undo stack stays as
    /// it is) and the banner says so.
    @discardableResult
    func run(_ command: BuiltInCommand, preview: Bool = false) -> Task<Void, Never> {
        guard isEditable else {
            NSSound.beep()
            return Task {}
        }
        let snapshot = string
        let selections = selectedRanges.map(\.rangeValue)
        let generation = documentGeneration
        return Task { [weak self] in
            let edits = await Task.detached(priority: .userInitiated) { () -> [(NSRange, String)]? in
                let outputs = switch command {
                case .cleanUpPastedText: PastedTextCleanup.outputs(fullText: snapshot, selections: selections)
                }
                return ScriptEdits.replacements(fullText: snapshot, selections: selections, response: ScriptResponse(outputs: outputs))
            }.value
            guard let self, let edits else { return }
            guard self.window != nil, self.documentGeneration == generation, TextDiff.identical(self.string, snapshot),
                  self.selectedRanges.map(\.rangeValue) == selections else {
                Log.editor.notice("\(command.rawValue, privacy: .public) dropped: the note changed meanwhile")
                self.showMessage?("The note changed while \(command.name) ran, so it was left as it is.")
                return
            }
            let ns = snapshot as NSString
            let changed = edits.contains { !TextDiff.identical(ns.substring(with: $0.0), $0.1) }
            Log.editor.info("\(command.rawValue, privacy: .public): \(edits.count) ranges, \(changed ? "changed" : "unchanged", privacy: .public)")
            guard changed else {
                switch command {
                case .cleanUpPastedText: self.showMessage?("Nothing to clean up.")
                }
                return
            }
            if preview {
                await self.review(edits, of: snapshot, named: command.name, generation: generation).value
            } else {
                self.apply(edits, actionName: command.name)
            }
        }
    }

    /// Replaces each range with its text as one undoable edit, then selects
    /// the replacements (or keeps the caret, for a whole-note edit, or when
    /// asked: Replace All leaves the caret where it was, moved by the
    /// replacements before it).
    func apply(_ edits: [(NSRange, String)], actionName: String, selectingReplacements: Bool = true) {
        let ns = string as NSString
        let edits = edits.sorted { $0.0.location < $1.0.location }
        let changed = edits.filter { !TextDiff.identical(ns.substring(with: $0.0), $0.1) }
        guard !changed.isEmpty, let storage = textStorage else { return }
        let caret = selectedRange().location
        guard shouldChangeText(inRanges: changed.map { NSValue(range: $0.0) }, replacementStrings: changed.map(\.1)) else { return }
        storage.beginEditing()
        for (range, text) in changed.reversed() { storage.replaceCharacters(in: range, with: text) }
        storage.endEditing()
        didChangeText()
        undoManager?.setActionName(actionName)
        let wholeNote = changed.count == 1 && changed[0].0 == NSRange(location: 0, length: ns.length)
        if wholeNote {
            setSelectedRange(NSRange(location: min(caret, (string as NSString).length), length: 0))
        } else if !selectingReplacements {
            var moved = caret
            for (range, text) in changed where range.location < caret {
                let length = (text as NSString).length
                if NSMaxRange(range) <= caret {
                    moved += length - range.length
                } else {
                    // Inside a replacement: after it, where it now is.
                    moved = range.location + (moved - caret) + length
                    break
                }
            }
            setSelectedRange(NSRange(location: min(moved, (string as NSString).length), length: 0))
        } else {
            // Every range stays selected, changed or not, shifted by the
            // changes before it.
            var delta = 0
            let ranges = edits.map { range, text -> NSValue in
                let length = (text as NSString).length
                defer { delta += length - range.length }
                return NSValue(range: NSRange(location: range.location + delta, length: length))
            }
            selectedRanges = ranges
        }
    }

    // MARK: - Formatting

    /// Edit ▸ Format Document (ADR 0005): the selection, or the whole note,
    /// reformatted for the note's language as one undoable edit.
    @objc func formatDocument(_ sender: Any?) {
        format(style: .standard)
    }

    /// Edit ▸ Format JSON, Sorting Keys.
    @objc func formatJSONSortingKeys(_ sender: Any?) {
        format(style: .sortedKeys)
    }

    /// Formats on another thread (#81): detection and a large JSON or XML
    /// document must not stall the window (ADR 0006). The result is applied
    /// only if the text and selection are as they were when it started.
    @discardableResult
    func format(style: DocumentFormatter.Style) -> Task<Void, Never> {
        let snapshot = string
        let selection = selectedRange()
        let whole = selection.length == 0
        let range = whole ? NSRange(location: 0, length: (snapshot as NSString).length) : selection
        let choice = syntax.choice
        let formatter = self.formatter
        let jsFormat = self.jsFormat
        let settings = EditorSettings.formatSettings()
        let generation = documentGeneration
        formatting?.cancel()
        let task = Task { [weak self] in
            // Everything that reads the whole text (the source, the
            // formatting, where the caret goes) happens in the worker, so a
            // large note never stalls the window (#97). It is cancelled with
            // this task, so a superseded format stops instead of running on.
            let worker = Task.detached(priority: .userInitiated) { () -> Result<Formatted, FormatError> in
                let source = (snapshot as NSString).substring(with: range)
                let language = choice.resolve(for: snapshot)
                // Prettier and sql-formatter run in the script service (#56,
                // #57); JSON and XML natively.
                let result: Result<String, FormatError>
                // A selection inside an element that keeps its whitespace
                // would lose it, though the selection itself says nothing (#149).
                if language == .xml, !whole, XMLFormatter.preservesSpace(snapshot) {
                    return .failure(FormatError(message: #"The document keeps its whitespace (xml:space="preserve"), so it is left as it is"#, line: nil, column: nil))
                }
                if !DocumentFormatter.canFormatNatively(language, style: style), let jsFormat,
                   let request = JSFormatting.request(for: source, as: language, settings: settings) {
                    result = await jsFormat(request)
                } else {
                    result = await formatter(source, language, style, settings.tabWidth)
                }
                return result.map { formatted in
                    var text = formatted
                    // A selection keeps its own trailing newline, or lack of one.
                    if !whole, !source.hasSuffix("\n"), text.hasSuffix("\n") { text.removeLast() }
                    // Sorting moves keys, so no character keeps its place; the
                    // caret goes to the start rather than onto some other key.
                    let caret = !whole || style == .sortedKeys ? 0 : DocumentFormatter.caret(selection.location, from: snapshot, to: text)
                    return Formatted(text: text, unchanged: TextDiff.identical(text, source), caret: caret)
                }
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard let self, !Task.isCancelled else { return }
            // Another note in this reused editor, even one with the same
            // text, is not the note that was formatted.
            guard self.documentGeneration == generation, TextDiff.identical(self.string, snapshot), self.selectedRange() == selection else {
                Log.editor.notice("format dropped: the note changed meanwhile")
                self.showMessage?("The note changed while it was being formatted, so it was left as it is.")
                return
            }
            self.apply(result, range: range, whole: whole)
        }
        formatting = task
        return task
    }

    /// A format's result, worked out off the main actor.
    struct Formatted: Sendable {
        var text: String
        var unchanged: Bool
        var caret: Int
    }

    /// The native formatter Format Document uses, with the indent width;
    /// replaceable for tests.
    var formatter: @Sendable (String, SyntaxLanguage?, DocumentFormatter.Style, Int) async -> Result<String, FormatError> = {
        DocumentFormatter.format($0, as: $1, style: $2, indent: $3)
    }
    /// The script service's formatters, set by the host; nil leaves only
    /// the native ones.
    var jsFormat: (@Sendable (JSFormatRequest) async -> Result<String, FormatError>)?
    private var formatting: Task<Void, Never>?
    /// Counts loaded documents, so work started for one is not applied to
    /// the next.
    private(set) var documentGeneration = 0

    /// The change being reviewed on a sheet, if any (#245).
    private(set) var pendingReview: PendingReview?
    /// A review is on its way to its sheet.
    private var reviewStarting = false
    /// The script workbench open for this editor's note (#247), in a
    /// window of its own (#285). One at a time.
    var workbench: ScriptWorkbenchSession?
    /// The note's title, for the workbench's window to name.
    var noteTitle = "" {
        didSet { if noteTitle != oldValue { workbench?.noteTitleChanged() } }
    }
    /// How long a review waits for a sheet that is closing before it
    /// gives up: the picker's own sheet animates out. Tests shorten it.
    var reviewSheetWait: Duration = .seconds(2)

    struct PendingReview {
        let name: String
        let edits: [(NSRange, String)]
        /// The text the edits were made for.
        let snapshot: String
        let generation: Int
        let content: DiffReviewContent
        weak var sheet: NSWindow?
    }

    private func apply(_ result: Result<Formatted, FormatError>, range: NSRange, whole: Bool) {
        switch result {
        case .failure(let error):
            Log.editor.notice("format failed (\(self.syntax.currentLanguage?.displayName ?? "plain text", privacy: .public)): \(error.description, privacy: .private)")
            NSSound.beep()
            showMessage?("Not formatted. \(error.description)")
        case .success(let formatted):
            Log.editor.info("formatted (\(self.syntax.currentLanguage?.displayName ?? "plain text", privacy: .public)), \(whole ? "whole note" : "selection", privacy: .public), \(formatted.unchanged ? "unchanged" : "changed", privacy: .public)")
            guard !formatted.unchanged else { return }
            guard shouldChangeText(in: range, replacementString: formatted.text) else { return }
            textStorage?.replaceCharacters(in: range, with: formatted.text)
            didChangeText()
            undoManager?.setActionName("Format")
            setSelectedRange(whole
                ? NSRange(location: formatted.caret, length: 0)
                : NSRange(location: range.location, length: (formatted.text as NSString).length))
            scrollRangeToVisible(selectedRange())
        }
    }

    // MARK: - Paste

    /// ⌘V is always plain text (ADR 0003). The body is markdown source, so
    /// there is no style to match; rich text never enters the store.
    override func paste(_ sender: Any?) {
        pastePlainText(from: .general)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        pastePlainText(from: .general)
    }

    /// Reads the text and inserts it ourselves rather than through AppKit's
    /// paste machinery, whose readable-type negotiation silently pasted
    /// nothing here. Taking the pasteboard as a parameter lets tests use a
    /// private one, which never triggers macOS's paste-privacy prompt.
    func pastePlainText(from pasteboard: NSPasteboard) {
        guard !refusesSecret(on: pasteboard) else { return }
        // No text but an image: stored with the note, referenced here (#51).
        // Blank text, which some apps add beside an image, is no text, as
        // for clipboard capture (#90). An image that was refused stops the
        // paste too, rather than pasting the blank text over the selection
        // (#89).
        if isEditable, Self.isBlank(pasteboard.string(forType: .string)), insertImage(from: pasteboard) != .none { return }
        guard isEditable, let text = pasteboard.string(forType: .string) else {
            NSSound.beep()
            // macOS's paste privacy can deny every read; say so instead of
            // looking broken.
            if pasteboard == .general, pasteboard.accessBehavior == .alwaysDeny {
                showMessage?("macOS is not letting BoopStash read the clipboard. Allow it in System Settings ▸ Privacy & Security ▸ Paste from Other Apps.")
            }
            return
        }
        insertText(text, replacementRange: selectedRange())
    }

    /// Stores an image's bytes for this note and returns the markdown that
    /// shows it, or nil (the reason goes to the banner). Set by the host.
    var storeImage: ((Data, UTType) -> String?)?

    /// Inserts references for the images on `pasteboard`: image files (a
    /// Finder drag) or image data. False when there were none.
    enum ImageInsertion { case none, inserted, refused }

    /// Text that is missing or only whitespace, which an image beside it
    /// outranks.
    static func isBlank(_ text: String?) -> Bool {
        text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }

    func insertImage(from pasteboard: NSPasteboard) -> ImageInsertion {
        guard let storeImage else { return .none }
        var offered = false
        var references: [String] = []
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        // Every refusal says why: storeImage reports what it refuses; the
        // cases it never sees are reported here.
        for url in urls {
            guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) else { continue }
            offered = true
            guard ImageImport.accepts(type) else {
                showMessage?(ImageImport.message(for: .unsupported(type: type.localizedDescription ?? type.identifier), name: url.lastPathComponent))
                continue
            }
            guard let data = DropCapture.readPrefix(of: url, limit: ImageImport.sizeLimit + 1) else {
                showMessage?("Could not read \(url.lastPathComponent).")
                continue
            }
            if let reference = storeImage(data, type) { references.append(reference) }
        }
        let types = pasteboard.types?.map(\.rawValue) ?? []
        if urls.isEmpty, let type = ImageImport.preferredType(among: types) {
            offered = true
            if let data = pasteboard.data(forType: NSPasteboard.PasteboardType(type.identifier)) {
                if let reference = storeImage(data, type) { references.append(reference) }
            } else {
                showMessage?("Could not read the image on the clipboard.")
            }
        } else if urls.isEmpty, let other = types.compactMap(UTType.init).first(where: { $0.conforms(to: .image) }) {
            // An image of a type not kept (BMP, say) is still an image: it
            // outranks blank text, and is refused with its reason.
            offered = true
            showMessage?(ImageImport.message(for: .unsupported(type: other.localizedDescription ?? other.identifier)))
        }
        guard !references.isEmpty else {
            if offered { NSSound.beep() }
            return offered ? .refused : .none
        }
        insertText(references.joined(separator: "\n"), replacementRange: selectedRange())
        return .inserted
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + ImageImport.supported.map { NSPasteboard.PasteboardType($0.identifier) }
    }

    /// Drags into the editor (and Services that insert) arrive here rather
    /// than through paste, so the same rule is applied before AppKit reads.
    /// Images, as files or data, are stored with the note and referenced.
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard !refusesSecret(on: pboard) else { return false }
        if Self.isBlank(pboard.string(forType: .string)) || type == .fileURL, insertImage(from: pboard) != .none { return true }
        return super.readSelection(from: pboard, type: type)
    }

    override func readSelection(from pboard: NSPasteboard) -> Bool {
        guard !refusesSecret(on: pboard) else { return false }
        return super.readSelection(from: pboard)
    }

    /// What is pasted into a note is stored, so every paste follows the
    /// capture rule: password-manager and transient items are refused with a
    /// beep and a visible reason (ADR 0001, #21). True when refused.
    func refusesSecret(on pasteboard: NSPasteboard) -> Bool {
        switch CapturePolicy.decide(types: pasteboard.types?.map(\.rawValue) ?? []) {
        case .accept:
            return false
        case .refuseConcealed:
            NSSound.beep()
            showMessage?("Not pasted: the clipboard holds a password manager item.")
            return true
        case .refuseTransient:
            NSSound.beep()
            showMessage?("Not pasted: the app that copied this marked it as not to be kept.")
            return true
        }
    }

    /// ⌥⇧⌘V: the pasteboard's rich text as markdown source (ADR 0003).
    /// HTML goes straight to Core's converter. RTF-only sources (TextEdit,
    /// some mail) go through AppKit's HTML export first, which only writes
    /// and never fetches; that export styles with CSS classes, so emphasis
    /// from RTF may not survive. Without either, this is a plain paste.
    @objc func pasteAsMarkdown(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        // What is pasted into a note is stored, so the capture rule applies:
        // password-manager and transient items are refused (ADR 0001).
        guard !refusesSecret(on: pasteboard) else { return }
        let markdown = Self.html(from: pasteboard).map(HTMLToMarkdown.convert) ?? ""
        guard !markdown.isEmpty else {
            // Nothing representable (an image without alt text, say): paste
            // the plain text if there is any rather than delete the selection.
            if pasteboard.string(forType: .string)?.isEmpty == false {
                pasteAsPlainText(sender)
            } else {
                NSSound.beep()
            }
            return
        }
        insertText(markdown, replacementRange: selectedRange())
    }

    private static func html(from pasteboard: NSPasteboard) -> String? {
        if let html = pasteboard.string(forType: .html) { return html }
        guard let rtf = pasteboard.data(forType: .rtf),
              let text = NSAttributedString(rtf: rtf, documentAttributes: nil),
              let data = try? text.data(from: NSRange(location: 0, length: text.length),
                                        documentAttributes: [.documentType: NSAttributedString.DocumentType.html])
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Key handling

    override func keyDown(with event: NSEvent) {
        if let chord = KeyChord(event: event), let command = keymap.command(for: chord), perform(command) {
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, let chord = KeyChord(event: event),
           let command = keymap.command(for: chord), perform(command) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Runs a command; false when it does not apply here, so the event falls
    /// through to AppKit.
    @discardableResult
    func perform(_ command: EditorCommand) -> Bool {
        switch command {
        case .moveToLineStart: doCommand(by: #selector(moveToBeginningOfLine(_:)))
        case .moveToLineEnd: doCommand(by: #selector(moveToEndOfLine(_:)))
        case .selectToLineStart: doCommand(by: #selector(moveToBeginningOfLineAndModifySelection(_:)))
        case .selectToLineEnd: doCommand(by: #selector(moveToEndOfLineAndModifySelection(_:)))
        case .moveToDocumentStart: doCommand(by: #selector(moveToBeginningOfDocument(_:)))
        case .moveToDocumentEnd: doCommand(by: #selector(moveToEndOfDocument(_:)))
        case .moveWordLeft: doCommand(by: #selector(moveWordLeft(_:)))
        case .moveWordRight: doCommand(by: #selector(moveWordRight(_:)))
        case .selectWordLeft: doCommand(by: #selector(moveWordLeftAndModifySelection(_:)))
        case .selectWordRight: doCommand(by: #selector(moveWordRightAndModifySelection(_:)))
        case .moveUp: doCommand(by: #selector(moveUp(_:)))
        case .moveDown: doCommand(by: #selector(moveDown(_:)))
        case .moveCharacterLeft: doCommand(by: #selector(moveLeft(_:)))
        case .moveCharacterRight: doCommand(by: #selector(moveRight(_:)))
        case .deleteWordBackward: doCommand(by: #selector(deleteWordBackward(_:)))
        case .deleteWordForward: doCommand(by: #selector(deleteWordForward(_:)))
        case .deleteToLineEnd: doCommand(by: #selector(deleteToEndOfLine(_:)))
        case .deleteForward: doCommand(by: #selector(deleteForward(_:)))
        case .deleteLine: deleteLines()
        case .duplicateLineDown: duplicateLines(above: false)
        case .duplicateLineUp: duplicateLines(above: true)
        case .swapLineUp: swapLines(up: true)
        case .swapLineDown: swapLines(up: false)
        case .indentLines: indentLines()
        case .unindentLines: unindentLines()
        case .pasteAsMarkdown: pasteAsMarkdown(nil)
        case .formatDocument: formatDocument(nil)
        case .formatJSONSortingKeys: formatJSONSortingKeys(nil)
        case .cleanUpPastedText: cleanUpPastedText(nil)
        case .fold: fold(nil)
        case .unfold: unfold(nil)
        case .foldAll: foldAll(nil)
        case .unfoldAll: unfoldAll(nil)
        case .find: find.show(replace: false)
        case .findAndReplace: find.show(replace: true)
        case .findNext: find.next()
        case .findPrevious: find.previous()
        case .useSelectionForFind: find.useSelection()
        case .toggleMatchCase: find.toggleMatchCase()
        case .toggleWholeWord: find.toggleWholeWord()
        case .toggleRegex: find.toggleRegex()
        case .replaceOne: find.replaceCurrent()
        case .replaceAll: find.replaceAll()
        case .selectTableCell: selectTableCell(nil)
        case .selectTableRow: selectTableRow(nil)
        case .selectTableColumn: selectTableColumn(nil)
        case .selectTable: selectTable(nil)
        case .toggleDragSelectsCells: toggleDragSelectsCells(nil)
        case .toggleComment:
            // Comments need the note's language. Unbound until then, so the
            // key does what AppKit does.
            return false
        }
        return true
    }

    // MARK: - Line editing

    private var selectedLines: NSRange {
        (string as NSString).lineRange(for: selectedRange())
    }

    /// Tab with a selection spanning lines indents every line it touches;
    /// otherwise it inserts the indent unit at the caret, as in VS Code.
    override func insertTab(_ sender: Any?) {
        let selection = selectedRange()
        guard LineEditing.spansLines(string, selection) else {
            insertText(indentUnit, replacementRange: selection)
            return
        }
        indentLines()
    }

    override func insertBacktab(_ sender: Any?) {
        unindentLines()
    }

    /// The explicit commands (⌘] / ⌘[) always work on whole lines, so they
    /// never replace selected text.
    private func indentLines() {
        rewriteLines(in: selectedLines) { indentUnit + $0 }
    }

    private func unindentLines() {
        let width = indentUnit.count
        rewriteLines(in: selectedLines) { line in
            if line.hasPrefix("\t") { return String(line.dropFirst()) }
            return String(line.dropFirst(min(line.prefix(while: { $0 == " " }).count, width)))
        }
    }

    private func rewriteLines(in range: NSRange, _ transform: (String) -> String) {
        let original = (string as NSString).substring(with: range)
        let rewritten = LineEditing.mapLines(original, transform)
        guard rewritten != original else { return }
        replace(range, with: rewritten)
        // Select the rewritten lines without their final terminator.
        let ns = rewritten as NSString
        var contentsEnd = 0
        ns.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: max(ns.length - 1, 0), length: 0))
        setSelectedRange(NSRange(location: range.location, length: contentsEnd))
    }

    private func deleteLines() {
        replace(selectedLines, with: "")
    }

    private func duplicateLines(above: Bool) {
        let edit = LineEditing.duplicate(string, lines: selectedLines, above: above)
        let selection = selectedRange()
        replace(edit.range, with: edit.replacement)
        setSelectedRange(NSRange(location: selection.location + edit.caretShift, length: selection.length))
    }

    private func swapLines(up: Bool) {
        guard let edit = LineEditing.swap(string, lines: selectedLines, up: up) else { return }
        // Taken before the replacement, which collapses the selection.
        let selection = selectedRange()
        replace(edit.range, with: edit.replacement)
        setSelectedRange(NSRange(location: selection.location + edit.caretShift, length: selection.length))
    }

    /// Every programmatic edit goes through `insertText`, the path typing
    /// takes: one undo step, the typing attributes, and the delegate told.
    private func replace(_ range: NSRange, with text: String) {
        insertText(text, replacementRange: range)
    }
}

extension UndoManager {
    /// Whether an Undo or Redo menu item can act on this stack, naming
    /// the item after the step ("Undo Format") as a window does for its
    /// own; nil for any other item. For a view with a stack of its own.
    @MainActor
    func validatesUndoOrRedo(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        switch item.action {
        case Selector(("undo:")):
            (item as? NSMenuItem)?.title = undoMenuItemTitle
            return canUndo
        case Selector(("redo:")):
            (item as? NSMenuItem)?.title = redoMenuItemTitle
            return canRedo
        default:
            return nil
        }
    }
}
