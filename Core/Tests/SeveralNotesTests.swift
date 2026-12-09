import Foundation
import GRDB
import Testing
@testable import BoopstashCore

/// Several notes at once (#336): deleted in one transaction, given one set
/// of labels in one transaction, and the list's selection rules. All stores
/// are in memory and every note is made up.
@Suite struct SeveralNotesTests {
    let store: NoteStore
    static let start = Date(timeIntervalSince1970: 1_000_000)

    init() throws {
        store = try .inMemory()
    }

    @discardableResult
    func add(_ title: String, body: String? = nil, at offset: TimeInterval = 0) throws -> Note {
        let note = Note(title: title, body: body ?? title, createdAt: Self.start.addingTimeInterval(offset))
        try store.save(note)
        return note
    }

    func pending() throws -> Set<String> {
        Set(try store.pendingSyncChanges().map { change in
            switch change {
            case .save(let record, _, _): "save \(record.kind.rawValue) \(record.name)"
            case .delete(let kind, let name, _): "delete \(kind.rawValue) \(name)"
            }
        })
    }

    func acknowledgeAll() throws {
        for change in try store.pendingSyncChanges() {
            switch change {
            case .save(let record, _, let version):
                try store.acknowledgeSave(kind: record.kind, name: record.name, version: version, systemFields: Data("f".utf8))
            case .delete(let kind, let name, _):
                try store.acknowledgeDelete(kind: kind, name: name)
            }
        }
    }

    func name(_ id: UUID) -> String { id.uuidString.lowercased() }

    func labelIDs(of note: Note) throws -> Set<UUID> {
        Set(try store.labels(of: note.id).map(\.id))
    }

    /// Makes the store refuse a write that touches the note titled `title`.
    func refuse(_ event: String, on table: String, when condition: String) throws {
        try store.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER refuse BEFORE \(event) ON \(table) WHEN \(condition)
                BEGIN SELECT RAISE(ABORT, 'refused'); END
                """)
        }
    }

    // MARK: Delete

    @Test func deletingSeveralNotesRemovesThemAndSendsEachDeletion() throws {
        let a = try add("a"), b = try add("b"), c = try add("c"), kept = try add("kept")
        try acknowledgeAll()
        #expect(try store.delete(ids: [a.id, b.id, c.id]) == [a.id, b.id, c.id])
        #expect(try store.notes(matching: NoteQuery()).map(\.id) == [kept.id])
        #expect(try pending() == ["delete Note \(name(a.id))", "delete Note \(name(b.id))", "delete Note \(name(c.id))"],
                "each as a note deleted alone is sent")
    }

    @Test func aNoteAlreadyGoneIsLeftOutOfTheCount() throws {
        let a = try add("a"), b = try add("b")
        try store.delete(id: a.id)
        #expect(try store.delete(ids: [a.id, b.id, b.id, UUID()]) == [b.id], "gone, repeated and unknown IDs")
        #expect(try store.delete(ids: []).isEmpty)
        #expect(try store.notes(matching: NoteQuery()).isEmpty)
    }

    @Test func aDeleteThatFailsDeletesNoNote() throws {
        let a = try add("a"), refused = try add("refused"), c = try add("c")
        let image = try store.addAttachment(Data([1]), contentType: "public.png", noteID: a.id)
        try acknowledgeAll()
        try refuse("DELETE", on: "note", when: "OLD.title = 'refused'")
        #expect(throws: (any Error).self) { try store.delete(ids: [a.id, refused.id, c.id]) }
        #expect(Set(try store.notes(matching: NoteQuery()).map(\.id)) == [a.id, refused.id, c.id])
        #expect(try store.attachment(id: image.id) != nil)
        #expect(store.hasFile(for: image))
        #expect(try pending().isEmpty, "no deletion to send either")
    }

    @Test func imagesOnlyTheDeletedNotesShowedGoAndSharedOnesStay() throws {
        let a = try add("a"), b = try add("b")
        let onlyA = try store.addAttachment(Data([1]), contentType: "public.png", noteID: a.id)
        let both = try store.addAttachment(Data([2]), contentType: "public.png", noteID: a.id)
        let shared = try store.addAttachment(Data([3]), contentType: "public.png", noteID: b.id)
        // `both` is shown by the two deleted notes only; `shared` also by
        // a note that stays.
        var first = a, second = b
        first.body = AttachmentReference.markdown(for: onlyA.id) + AttachmentReference.markdown(for: both.id)
        second.body = AttachmentReference.markdown(for: both.id) + AttachmentReference.markdown(for: shared.id)
        try store.save(first)
        try store.save(second)
        let kept = try add("kept", body: "see " + AttachmentReference.markdown(for: shared.id))
        try acknowledgeAll()

        try store.delete(ids: [a.id, b.id])
        #expect(try store.attachment(id: onlyA.id) == nil)
        #expect(try store.attachment(id: both.id) == nil, "no note left shows it")
        #expect(!store.hasFile(for: onlyA) && !store.hasFile(for: both))
        #expect(try store.attachment(id: shared.id) != nil, "the note that stays shows it")
        #expect(store.hasFile(for: shared))
        #expect(try store.note(id: kept.id) != nil)
        #expect(try pending() == ["delete Note \(name(a.id))", "delete Note \(name(b.id))",
                                  "delete Attachment \(name(onlyA.id))", "delete Attachment \(name(both.id))"])
    }

    /// The app passes false while another note has an edit it could not
    /// save: the store sees saved bodies only.
    @Test func attachmentsAreLeftWhenTheCallerHoldsUnsavedEdits() throws {
        let a = try add("a"), b = try add("b")
        let image = try store.addAttachment(Data([1]), contentType: "public.png", noteID: a.id)
        #expect(try store.delete(ids: [a.id, b.id], removingOrphanedAttachments: false) == [a.id, b.id])
        #expect(try store.attachment(id: image.id) != nil)
        #expect(store.hasFile(for: image))
    }

    @Test func deletedNotesLeaveNoLabelRows() throws {
        let a = try add("a"), b = try add("b")
        let work = try store.createLabel(name: "work")
        try store.setLabels([work.id], onNotes: [a.id, b.id])
        try store.delete(ids: [a.id, b.id])
        #expect(try store.labelCatalog().labelIDsByNote.isEmpty)
        #expect(try store.labelUseCounts().isEmpty)
    }

    @Test func theSelectionsNotesAreReadByID() throws {
        let a = try add("a"), b = try add("b"), c = try add("c")
        try store.delete(id: c.id)
        #expect(Set(try store.notes(ids: [a.id, b.id, c.id]).map(\.id)) == [a.id, b.id])
        #expect(try store.notes(ids: []).isEmpty)
    }

    // MARK: Labels

    @Test func settingLabelsReplacesEachNotesSet() throws {
        let a = try add("a"), b = try add("b")
        let x = try store.createLabel(name: "x"), y = try store.createLabel(name: "y"), z = try store.createLabel(name: "z")
        try store.setLabels([x.id, y.id], onNotes: [a.id])
        try store.setLabels([y.id, z.id], onNotes: [b.id])
        #expect(try store.labelCatalog().commonLabelIDs(of: [a.id, b.id]) == [y.id], "what the sheet ticks")

        #expect(try store.setLabels([x.id, y.id], onNotes: [a.id, b.id]) == [a.id, b.id])
        #expect(try labelIDs(of: a) == [x.id, y.id])
        #expect(try labelIDs(of: b) == [x.id, y.id], "z came off, x went on")
    }

    @Test func settingNoLabelsClearsThem() throws {
        let a = try add("a"), b = try add("b"), other = try add("other")
        let x = try store.createLabel(name: "x")
        try store.setLabels([x.id], onNotes: [a.id, b.id, other.id])
        try store.setLabels([], onNotes: [a.id, b.id])
        #expect(try labelIDs(of: a).isEmpty)
        #expect(try labelIDs(of: b).isEmpty)
        #expect(try labelIDs(of: other) == [x.id], "a note not named keeps its labels")
    }

    @Test func onlyNotesWhoseLabelsChangedAreSentAndKeepTheirPlace() throws {
        let a = try add("a", at: 1), b = try add("b", at: 2)
        let x = try store.createLabel(name: "x"), y = try store.createLabel(name: "y")
        try store.setLabels([x.id, y.id], onNotes: [a.id])
        try acknowledgeAll()

        try store.setLabels([x.id, y.id], onNotes: [a.id, b.id])
        #expect(try pending() == ["save Note \(name(b.id))"], "a already carried exactly these")
        for change in try store.pendingSyncChanges() {
            guard case .save(let record, _, _) = change else { continue }
            #expect(SyncMapping.labelIDs(from: record) == [x.id, y.id], "the record carries the IDs, as for one label")
        }
        #expect(try store.note(id: b.id)?.updatedAt == b.updatedAt, "labelling is not an edit")
    }

    @Test func aLabelUnknownToTheCatalogIsLeftOut() throws {
        let a = try add("a")
        let x = try store.createLabel(name: "x"), gone = try store.createLabel(name: "gone")
        try store.deleteLabel(id: gone.id)
        #expect(try store.setLabels([x.id, gone.id, UUID()], onNotes: [a.id]) == [a.id])
        #expect(try labelIDs(of: a) == [x.id])
        #expect(try store.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM noteLabel") } == 1,
                "no row for a label that is not there")
    }

    /// ADR 0011: an ID whose label has not arrived is kept until the note's
    /// next local change. Replacing the set is one; a note the set leaves
    /// as it is, is not.
    @Test func idsWhoseLabelNeverArrivedGoOnlyFromNotesThatChange() throws {
        let same = try add("same"), changed = try add("changed")
        let x = try store.createLabel(name: "x")
        try store.setLabels([x.id], onNotes: [same.id])
        let early = UUID()
        try store.writer.write { db in
            for note in [same, changed] {
                try db.execute(sql: "INSERT INTO noteLabel (noteID, labelID) VALUES (?, ?)", arguments: [note.id, early])
            }
        }
        try store.setLabels([x.id], onNotes: [same.id, changed.id])
        let rows = try store.writer.read { db in try UUID.fetchAll(db, sql: "SELECT noteID FROM noteLabel WHERE labelID = ?", arguments: [early]) }
        #expect(rows == [same.id])
        #expect(try labelIDs(of: changed) == [x.id])
    }

    @Test func aNoteDeletedMeanwhileIsLeftOut() throws {
        let a = try add("a"), gone = try add("gone")
        let x = try store.createLabel(name: "x")
        try store.delete(id: gone.id)
        #expect(try store.setLabels([x.id], onNotes: [gone.id, a.id, a.id]) == [a.id])
        #expect(try labelIDs(of: a) == [x.id])
        #expect(try store.labelCatalog().labelIDsByNote.keys.sorted { $0.uuidString < $1.uuidString } == [a.id])
        #expect(try store.setLabels([x.id], onNotes: []).isEmpty)
    }

    @Test func aLabelChangeThatFailsChangesNoNote() throws {
        let a = try add("a"), b = try add("b")
        let x = try store.createLabel(name: "x"), y = try store.createLabel(name: "y")
        try store.setLabels([x.id], onNotes: [a.id, b.id])
        try acknowledgeAll()
        // The first note's rows are written before the second's are refused.
        try refuse("INSERT", on: "noteLabel", when: "NEW.noteID = (SELECT id FROM note WHERE title = 'b')")
        #expect(throws: (any Error).self) { try store.setLabels([y.id], onNotes: [a.id, b.id]) }
        #expect(try labelIDs(of: a) == [x.id])
        #expect(try labelIDs(of: b) == [x.id])
        #expect(try pending().isEmpty)
    }

    // MARK: What the sheet ticks

    @Test func theLabelsEveryNoteCarriesAreTheCommonOnes() {
        let a = UUID(), b = UUID(), c = UUID(), bare = UUID()
        let x = UUID(), y = UUID(), z = UUID()
        let catalog = LabelCatalog(labelIDsByNote: [a: [x, y], b: [y, z], c: [y]])
        #expect(catalog.commonLabelIDs(of: []).isEmpty, "no notes")
        #expect(catalog.commonLabelIDs(of: [a]) == [x, y], "one note: its own")
        #expect(catalog.commonLabelIDs(of: [a, b]) == [y])
        #expect(catalog.commonLabelIDs(of: [a, b, c]) == [y])
        #expect(catalog.commonLabelIDs(of: [a, bare]).isEmpty, "a note without labels shares none")
        #expect(catalog.commonLabelIDs(of: [bare]).isEmpty)
    }

    @Test func thePickerForSeveralNotesOffersNoLabelToCreate() {
        let bug = NoteLabel(name: "bug", color: "#d73a4a", createdAt: Self.start)
        let picker = LabelPicker(labels: [bug], typed: "review", offersCreate: false)
        #expect(picker.rows.isEmpty)
        #expect(picker.target(highlighted: nil) == nil)
        #expect(LabelPicker(labels: [bug], typed: "review").rows == [.create("review")], "the popover's still does")
        #expect(LabelPicker(labels: [bug], typed: "BU", offersCreate: false).rows == [.label(bug)])
    }

    // MARK: Selection

    @Test func exactlyOneSelectedNoteIsTheOpenOne() {
        let a = UUID(), b = UUID()
        #expect(NoteListSelection.openNote(in: []) == nil)
        #expect(NoteListSelection.openNote(in: [a]) == a)
        #expect(NoteListSelection.openNote(in: [a, b]) == nil, "several open none")
    }

    @Test func severalSelectedNotesNarrowToThoseStillListed() {
        let a = UUID(), b = UUID(), c = UUID()
        #expect(NoteListSelection.narrowed([a, b, c], toShown: [c, a]) == [a, c])
        #expect(NoteListSelection.narrowed([a, b, c], toShown: [b]) == [b], "one left: it opens")
        #expect(NoteListSelection.narrowed([a, b], toShown: []).isEmpty)
        #expect(NoteListSelection.narrowed([a], toShown: []) == [a], "the open note stays open off the list")
        #expect(NoteListSelection.narrowed([], toShown: [a]).isEmpty)
    }

    @Test func actionsReachTheSelectedNotesStillListedInListOrder() {
        let a = UUID(), b = UUID(), c = UUID(), hidden = UUID()
        #expect(NoteListSelection.targets(of: [a, c, hidden], shown: [c, b, a, c]) == [c, a])
        #expect(NoteListSelection.targets(of: [a], shown: []) == [a], "the open note, listed or not")
        #expect(NoteListSelection.targets(of: [], shown: [a]).isEmpty)
    }

    @Test func aContextMenuActsOnTheSelectionOnlyFromInsideIt() {
        let a = UUID(), b = UUID(), c = UUID(), outside = UUID()
        #expect(NoteListSelection.targets(clicked: b, selected: [a, b, c]) == [a, b, c])
        #expect(NoteListSelection.targets(clicked: outside, selected: [a, b, c]) == [outside])
        #expect(NoteListSelection.targets(clicked: a, selected: []) == [a])
    }

    // MARK: Previous and Next Note (#337)

    @Test func previousAndNextMoveThroughTheListAndStopAtItsEnds() {
        let shown = (0..<5).map { _ in UUID() }
        #expect(NoteListSelection.neighbor(.next, of: [shown[2]], shown: shown) == shown[3])
        #expect(NoteListSelection.neighbor(.previous, of: [shown[2]], shown: shown) == shown[1])
        #expect(NoteListSelection.neighbor(.previous, of: [shown[0]], shown: shown) == nil, "the first note")
        #expect(NoteListSelection.neighbor(.next, of: [shown[0]], shown: shown) == shown[1])
        #expect(NoteListSelection.neighbor(.next, of: [shown[4]], shown: shown) == nil, "the last note")
        #expect(NoteListSelection.neighbor(.previous, of: [shown[4]], shown: shown) == shown[3])
    }

    @Test func aListOfOneNoteOrNoneHasNowhereToGo() {
        let only = UUID()
        #expect(NoteListSelection.neighbor(.next, of: [only], shown: [only]) == nil)
        #expect(NoteListSelection.neighbor(.previous, of: [only], shown: [only]) == nil)
        #expect(NoteListSelection.neighbor(.next, of: [only], shown: []) == nil)
        #expect(NoteListSelection.neighbor(.previous, of: [], shown: []) == nil)
    }

    @Test func withNoNoteOfTheListOpenNextIsTheFirstAndPreviousTheLast() {
        let shown = (0..<3).map { _ in UUID() }
        #expect(NoteListSelection.neighbor(.next, of: [], shown: shown) == shown[0])
        #expect(NoteListSelection.neighbor(.previous, of: [], shown: shown) == shown[2])
        // The open note stays open when a filter takes it out of the list.
        let hidden = UUID()
        #expect(NoteListSelection.neighbor(.next, of: [hidden], shown: shown) == shown[0])
        #expect(NoteListSelection.neighbor(.previous, of: [hidden], shown: shown) == shown[2])
    }

    @Test func fromSeveralSelectedNotesTheMoveIsFromTheirEnds() {
        let shown = (0..<5).map { _ in UUID() }
        #expect(NoteListSelection.neighbor(.next, of: [shown[1], shown[3]], shown: shown) == shown[4])
        #expect(NoteListSelection.neighbor(.previous, of: [shown[1], shown[3]], shown: shown) == shown[0])
        #expect(NoteListSelection.neighbor(.next, of: [shown[3], shown[4]], shown: shown) == nil)
        #expect(NoteListSelection.neighbor(.previous, of: [shown[0], shown[4]], shown: shown) == nil)
    }

    // MARK: Remove All Labels (#337)

    @Test func onlyNotesThatCarryALabelWouldChange() {
        let a = UUID(), b = UUID(), bare = UUID(), x = UUID()
        let catalog = LabelCatalog(labelIDsByNote: [a: [x], b: [x], bare: []])
        #expect(catalog.labelled(among: [bare, b, a]) == [b, a], "in the order given")
        #expect(catalog.labelled(among: [bare, UUID()]).isEmpty)
        #expect(catalog.labelled(among: []).isEmpty)
    }
}
