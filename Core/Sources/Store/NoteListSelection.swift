import Foundation

/// The note list's selection on the Mac (#336). The list can hold several
/// notes; the open note stays one. These are the rules between the two, and
/// for what an action on the selection reaches.
public enum NoteListSelection {
    /// The note the detail pane opens: the selected one when exactly one
    /// is selected, none otherwise.
    public static func openNote(in selected: Set<UUID>) -> UUID? {
        selected.count == 1 ? selected.first : nil
    }

    /// The selection once the list shows `shown`. Several selected notes
    /// keep only those still listed, so an action never reaches a note the
    /// filter has hidden. One selected note stays as it is: the open note
    /// stays open when an edit or a filter takes it out of the list.
    public static func narrowed(_ selected: Set<UUID>, toShown shown: [UUID]) -> Set<UUID> {
        selected.count > 1 ? selected.intersection(shown) : selected
    }

    /// The notes an action on the selection applies to, in the list's
    /// order: with several selected, those the list shows; with one, that
    /// note.
    public static func targets(of selected: Set<UUID>, shown: [UUID]) -> [UUID] {
        guard selected.count > 1 else { return Array(selected) }
        var seen = Set<UUID>()
        return shown.filter { selected.contains($0) && seen.insert($0).inserted }
    }

    /// The notes a row's context menu acts on: the whole selection when the
    /// row is in it, that row alone when it is not.
    public static func targets(clicked: UUID, selected: [UUID]) -> [UUID] {
        selected.contains(clicked) ? selected : [clicked]
    }

    /// Which way Note ▸ Previous Note and Next Note move (#337).
    public enum Step: Sendable {
        case previous, next
    }

    /// The note Previous Note or Next Note opens: the one above or below
    /// the selection in the list as shown, nil at the list's ends, so the
    /// commands stop there and do not wrap. With several notes selected
    /// the move is from the topmost of them upward and the lowest downward,
    /// as the arrow keys move in a list. With nothing selected, or with the
    /// open note no longer in the list, Next is the first note and Previous
    /// the last, which is also what the arrow keys do.
    public static func neighbor(_ step: Step, of selected: Set<UUID>, shown: [UUID]) -> UUID? {
        let positions = shown.indices.filter { selected.contains(shown[$0]) }
        switch step {
        case .previous:
            guard let top = positions.first else { return shown.last }
            return top > shown.startIndex ? shown[top - 1] : nil
        case .next:
            guard let bottom = positions.last else { return shown.first }
            return bottom + 1 < shown.endIndex ? shown[bottom + 1] : nil
        }
    }
}
