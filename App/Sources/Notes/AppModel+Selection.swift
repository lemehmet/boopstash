import BoopstashCore
import Foundation

/// The labels sheet for several notes: the notes it was opened for, and the
/// labels all of them carried then, which start ticked.
struct SeveralNotesLabels: Identifiable, Equatable {
    let id = UUID()
    let noteIDs: [UUID]
    let common: Set<UUID>
}

/// Several notes selected in the list (#336): what an action reaches, the
/// question before a delete of more than one, and one label set for all.
extension AppModel {
    /// The notes the list shows, in its order: the search's, then those
    /// similar in meaning, or only the similar ones for Show Similar Notes.
    var shownNoteIDs: [UUID] {
        similarTo != nil ? related.map(\.id) : notes.map(\.id) + related.map(\.id)
    }

    /// The notes an action on the selection applies to, in the list's
    /// order: of several selected notes, only those still shown.
    var selectedNotes: [UUID] {
        NoteListSelection.targets(of: listSelection, shown: shownNoteIDs)
    }

    /// The notes a row's context menu acts on: the selection when the row
    /// is in it, else that row alone, and the selection stays as it is.
    func contextTargets(for id: UUID) -> [UUID] {
        NoteListSelection.targets(clicked: id, selected: selectedNotes)
    }

    /// The list changed: of several selected notes, those no longer shown
    /// leave the selection. One selected note is the open one and stays.
    func narrowListSelection() {
        let narrowed = NoteListSelection.narrowed(listSelection, toShown: shownNoteIDs)
        if narrowed != listSelection { listSelection = narrowed }
    }

    // MARK: Delete

    /// Delete from the list, a menu or ⌘⌫. One note goes at once; two or
    /// more ask first, since there is no undo and the delete syncs.
    func requestDelete(_ ids: [UUID]) {
        if ids.count > 1 { deleteQuestion = ids } else { delete(ids) }
    }

    /// The question's Delete: exactly the notes it counted.
    func confirmDelete() {
        guard let ids = deleteQuestion else { return }
        deleteQuestion = nil
        delete(ids)
    }

    // MARK: Labels

    /// Opens the labels sheet for these notes, with the labels all of them
    /// carry ticked. Read from the store: the observed catalog may not have
    /// caught up with a change a moment ago.
    func showLabels(for ids: [UUID]) {
        guard ids.count > 1 else { return }
        let catalog = (try? store.labelCatalog()) ?? labelCatalog
        labelsSheet = SeveralNotesLabels(noteIDs: ids, common: catalog.commonLabelIDs(of: ids))
    }

    /// The sheet's Apply: exactly `labelIDs` on every one of the notes, in
    /// one transaction. False, with a banner, when nothing was changed.
    @discardableResult
    func setLabels(_ labelIDs: Set<UUID>, on ids: [UUID]) -> Bool {
        do {
            let found = try writeLabels(labelIDs, ids)
            if found.isEmpty {
                banner = "The labels were not changed: the notes are gone."
                return false
            }
            if found.count < ids.count {
                banner = "Labels set on \(found.count) of \(ids.count) notes: the rest were already gone."
            }
            return true
        } catch {
            banner = "Could not change the labels, and no note was changed: \(error.localizedDescription)"
            return false
        }
    }
}
