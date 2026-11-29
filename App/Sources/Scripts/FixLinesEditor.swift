import AppKit
import SwiftUI

/// The box for the lines Fix sends: a plain text view with an undo stack
/// of its own.
///
/// A SwiftUI `TextEditor` records its steps on the window's undo manager,
/// which does not retain a step's target. The box goes whenever the lines
/// are unticked or What Fix Sends is folded, and the window stays, so ⌘Z
/// afterwards called into the freed view: the crash #307 removed from the
/// note and script editors.
struct FixLinesEditor: NSViewRepresentable {
    @Binding var text: String
    var isEnabled: Bool

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        let view = FixLinesTextView(usingTextLayoutManager: true)
        view.autoresizingMask = [.width]
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.textContainerInset = NSSize(width: 4, height: 4)
        view.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.isAutomaticTextCompletionEnabled = false
        view.smartInsertDeleteEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        view.inlinePredictionType = .no
        view.mathExpressionCompletionType = .no
        // Privacy (ADR 0001, ADR 0006): the lines are the note's, and
        // Writing Tools may leave the device.
        view.writingToolsBehavior = .none
        view.string = text
        view.delegate = context.coordinator
        view.setAccessibilityLabel("The lines Fix sends")
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let view = scroll.documentView as? FixLinesTextView else { return }
        if view.string != text {
            // Set from outside (Start from the Sample, a reset): the
            // steps recorded so far are for a text that is no longer there.
            view.string = text
            view.undoManager?.removeAllActions()
        }
        view.isEditable = isEnabled
        view.textColor = isEnabled ? .textColor : .disabledControlTextColor
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }
}

/// The text view of `FixLinesEditor`, which keeps its undo steps itself,
/// as `BoopTextView` and `ScriptTextView` do. The window's Undo and Redo
/// act on the window's stack whatever `undoManager` returns, so the view
/// takes the two commands and validates their menu items.
///
/// An undone step does not always tell the delegate the text changed, so
/// the view tells it after each: the session then holds, and Fix sends,
/// the lines the box shows. While the box cannot be edited (a request is
/// out, with the lines it showed), Undo and Redo change nothing either.
///
/// Edit ▸ Substitutions is refused as in the script editor: the lines go
/// as they are, not as the system would rewrite them.
final class FixLinesTextView: NSTextView {
    private let ownUndoManager = UndoManager()
    override var undoManager: UndoManager? { ownUndoManager }
    @objc func undo(_ sender: Any?) {
        guard isEditable else { return }
        ownUndoManager.undo()
        didChangeText()
    }
    @objc func redo(_ sender: Any?) {
        guard isEditable else { return }
        ownUndoManager.redo()
        didChangeText()
    }

    override func toggleAutomaticQuoteSubstitution(_ sender: Any?) {}
    override func toggleAutomaticDashSubstitution(_ sender: Any?) {}
    override func toggleAutomaticTextReplacement(_ sender: Any?) {}
    override func toggleAutomaticSpellingCorrection(_ sender: Any?) {}
    override func toggleAutomaticLinkDetection(_ sender: Any?) {}
    override func toggleAutomaticDataDetection(_ sender: Any?) {}
    override func toggleSmartInsertDelete(_ sender: Any?) {}
    override func toggleAutomaticTextCompletion(_ sender: Any?) {}

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if let action = item.action, ScriptTextView.refusedToggles.contains(action) { return false }
        if let undoes = ownUndoManager.validatesUndoOrRedo(item) { return undoes && isEditable }
        return super.validateUserInterfaceItem(item)
    }
}
