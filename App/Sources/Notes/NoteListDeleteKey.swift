import AppKit

/// ⌘⌫ in the note list deletes the selection (#336). It is the list's own
/// key and not a menu's: a menu key would also fire while a title, the
/// filter or a note is being typed, where ⌘⌫ deletes text, and a delete of
/// notes cannot be undone. So the key is taken only while the window's
/// focus is the list itself.
@MainActor
final class NoteListDeleteKey {
    private var monitor: Any?

    /// Whether `event` is ⌘⌫ pressed with `window`'s note list in focus:
    /// the list is the window's one table. A text field being edited has a
    /// text view as the focus, and a sheet over the window is a window of
    /// its own.
    static func isForList(_ event: NSEvent, in window: NSWindow?) -> Bool {
        guard event.type == .keyDown, event.keyCode == 51, !event.isARepeat,
              event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
              let window, event.window === window, window.attachedSheet == nil
        else { return false }
        return window.firstResponder is NSTableView
    }

    /// Starts watching for the key in `window`. `delete` acts on the
    /// selection and returns whether there was one; with none the key goes
    /// on as if it were not watched.
    func install(window: @escaping @MainActor () -> NSWindow?, delete: @escaping @MainActor () -> Bool) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let handled = MainActor.assumeIsolated { Self.isForList(event, in: window()) && delete() }
            return handled ? nil : event
        }
    }

    func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
