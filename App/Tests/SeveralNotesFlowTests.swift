import BoopstashCore
import Foundation
import Testing
@testable import Boopstash

/// Several notes selected in the list (#336): the selection and the open
/// note, what the context menu and the commands reach, the question before
/// a delete, one label set for all, and export of the selection. An
/// in-memory store; every note is made up.
@MainActor
@Suite(.serialized)
struct SeveralNotesFlowTests {
    let model: AppModel
    /// Oldest first; the list shows the newest first.
    let notes: [Note]

    struct Refused: Error {}

    init() throws {
        let store = try NoteStore.inMemory()
        let start = Date().addingTimeInterval(-60)
        notes = try (0..<5).map { index in
            let note = Note(title: "note \(index)", body: index < 3 ? "alpha \(index)" : "beta \(index)",
                            createdAt: start.addingTimeInterval(Double(index)))
            try store.save(note)
            return note
        }
        model = AppModel(store: store)
        // The words only: these tests have no model to find notes by meaning.
        model.semanticSearchEnabled = { false }
    }

    func settle(_ ready: () throws -> Bool) async throws {
        #expect(try await eventually(ready))
    }

    func listed() async throws {
        try await settle { model.notes.count == notes.count }
    }

    func stored() throws -> Set<UUID> {
        Set(try model.store.notes(matching: NoteQuery()).map(\.id))
    }

    func labelIDs(of note: Note) throws -> Set<UUID> {
        Set(try model.store.labels(of: note.id).map(\.id))
    }

    // MARK: Selection

    @Test func oneSelectedNoteIsOpenAndSeveralOpenNone() async throws {
        try await listed()
        model.listSelection = [notes[0].id]
        #expect(model.selection == notes[0].id)
        model.listSelection = [notes[0].id, notes[2].id]
        #expect(model.selection == nil, "several open none")
        #expect(model.selectedNotes == [notes[2].id, notes[0].id], "in the list's order, newest first")
        model.listSelection = [notes[2].id]
        #expect(model.selection == notes[2].id)
        model.listSelection = []
        #expect(model.selection == nil)
    }

    @Test func openingANoteFromElsewhereSelectsOnlyIt() async throws {
        try await listed()
        model.listSelection = [notes[0].id, notes[1].id]
        model.newNote()
        let made = try #require(model.selection)
        #expect(model.listSelection == [made], "a new note replaces the selection")
        model.selection = nil
        #expect(model.listSelection.isEmpty)
    }

    @Test func aFilterTakesHiddenNotesOutOfASelectionOfSeveral() async throws {
        try await listed()
        model.listSelection = [notes[1].id, notes[2].id, notes[3].id, notes[4].id]
        model.query.text = "alpha"
        try await settle { model.notes.count == 3 }
        #expect(model.listSelection == [notes[1].id, notes[2].id], "the beta notes left the list")
        #expect(model.selectedNotes == [notes[2].id, notes[1].id])

        model.delete(model.selectedNotes)
        #expect(try stored() == [notes[0].id, notes[3].id, notes[4].id], "the hidden ones were not deleted")
    }

    @Test func aFilterThatLeavesOneOfSeveralOpensIt() async throws {
        try await listed()
        model.listSelection = [notes[0].id, notes[3].id, notes[4].id]
        model.query.text = "alpha"
        try await settle { model.notes.count == 3 }
        #expect(model.listSelection == [notes[0].id])
        #expect(model.selection == notes[0].id)
    }

    @Test func theOpenNoteStaysOpenWhenAFilterHidesIt() async throws {
        try await listed()
        model.listSelection = [notes[4].id]
        model.query.text = "alpha"
        try await settle { model.notes.count == 3 }
        #expect(model.selection == notes[4].id, "as before several could be selected")
        #expect(model.selectedNotes == [notes[4].id])
    }

    // MARK: Context menu

    @Test func aRowInsideTheSelectionActsOnAllOfItAndOneOutsideOnItself() async throws {
        try await listed()
        let three: Set<UUID> = [notes[0].id, notes[1].id, notes[2].id]
        model.listSelection = three
        #expect(model.contextTargets(for: notes[1].id) == [notes[2].id, notes[1].id, notes[0].id])
        #expect(model.contextTargets(for: notes[4].id) == [notes[4].id])

        // Delete from the fourth row's menu: one note, so no question.
        model.requestDelete(model.contextTargets(for: notes[4].id))
        #expect(model.deleteQuestion == nil)
        #expect(try stored() == three.union([notes[3].id]))
        #expect(model.listSelection == three, "the three stay selected")
    }

    @Test func withOneNoteSelectedEveryRowsMenuIsItsOwn() async throws {
        try await listed()
        model.listSelection = [notes[0].id]
        #expect(model.contextTargets(for: notes[0].id) == [notes[0].id])
        #expect(model.contextTargets(for: notes[1].id) == [notes[1].id])
        model.listSelection = []
        #expect(model.contextTargets(for: notes[1].id) == [notes[1].id])
    }

    // MARK: Delete

    @Test func oneNoteIsDeletedWithoutAQuestion() async throws {
        try await listed()
        model.listSelection = [notes[0].id]
        model.requestDelete(model.selectedNotes)
        #expect(model.deleteQuestion == nil)
        #expect(try model.store.note(id: notes[0].id) == nil)
        #expect(model.selection == nil)
        #expect(model.listSelection.isEmpty)
    }

    @Test func severalNotesAskFirstAndCancelDeletesNone() async throws {
        try await listed()
        model.listSelection = [notes[0].id, notes[1].id, notes[2].id]
        model.requestDelete(model.selectedNotes)
        #expect(model.deleteQuestion?.count == 3, "the count the question names")
        #expect(try stored().count == 5, "nothing is deleted before the answer")

        model.deleteQuestion = nil
        model.confirmDelete()
        #expect(try stored().count == 5, "Cancel: none is")
        #expect(model.listSelection.count == 3)
    }

    @Test func confirmingDeletesExactlyTheNotesAsked() async throws {
        try await listed()
        model.listSelection = [notes[0].id, notes[1].id, notes[2].id]
        model.requestDelete(model.selectedNotes)
        // The selection moves while the question is up: the question's
        // notes are the ones deleted.
        model.listSelection = [notes[4].id]
        model.confirmDelete()
        #expect(model.deleteQuestion == nil)
        #expect(try stored() == [notes[3].id, notes[4].id])
        #expect(model.selection == notes[4].id)
        #expect(model.banner == nil)
    }

    @Test func deletingTheSelectionClearsItAndTheirDrafts() async throws {
        try await listed()
        model.listSelection = [notes[0].id, notes[1].id]
        model.updateBody(notes[0].id, to: "typed and not saved")
        model.delete(model.selectedNotes)
        #expect(model.listSelection.isEmpty)
        #expect(model.selection == nil)
        #expect(model.flushAll(), "no draft of a deleted note is left to save")
        #expect(try stored() == [notes[2].id, notes[3].id, notes[4].id], "nor does saving bring one back")
    }

    @Test func aNoteGoneMeanwhileIsNamedInTheBanner() async throws {
        try await listed()
        let ids = [notes[0].id, notes[1].id, notes[2].id]
        model.requestDelete(ids)
        try model.store.delete(id: notes[1].id)
        model.confirmDelete()
        #expect(model.banner == "Deleted 2 of 3 notes: the rest were already gone.")
        #expect(try stored() == [notes[3].id, notes[4].id])
    }

    @Test func aDeleteThatFailsChangesNothingAndSaysSo() async throws {
        try await listed()
        let ids: Set<UUID> = [notes[0].id, notes[1].id]
        model.listSelection = ids
        model.updateBody(notes[0].id, to: "typed and not saved")
        model.deleteNotes = { _, _ in throw Refused() }
        model.delete(model.selectedNotes)
        #expect(model.banner?.hasPrefix("Could not delete the 2 notes, and none was deleted") == true)
        #expect(try stored().count == 5)
        #expect(model.listSelection == ids)
        #expect(model.note(id: notes[0].id)?.body == "typed and not saved", "the unsaved edit is kept")
    }

    @Test func anUnsavedReferenceInAnotherNoteKeepsTheImage() async throws {
        try await listed()
        let image = try model.store.addAttachment(Data([1, 2, 3]), contentType: "public.png", noteID: notes[0].id)
        let own = try model.store.addAttachment(Data([4]), contentType: "public.png", noteID: notes[1].id)
        // A pending edit in a note that stays: the store cannot see it yet.
        model.updateBody(notes[4].id, to: "copied " + AttachmentReference.markdown(for: image.id))
        model.delete([notes[0].id, notes[1].id])
        #expect(try model.store.attachment(id: image.id) != nil, "the other note's edit was saved before deleting")
        #expect(try model.store.attachment(id: own.id) == nil, "an image only the deleted notes showed goes")
    }

    // MARK: Labels

    @Test func theSheetOpensWithTheCommonLabelsAndApplyReplaces() async throws {
        try await listed()
        let a = notes[0], b = notes[1]
        let x = try model.store.createLabel(name: "x"), y = try model.store.createLabel(name: "y"), z = try model.store.createLabel(name: "z")
        try model.store.setLabels([x.id, y.id], onNotes: [a.id])
        try model.store.setLabels([y.id, z.id], onNotes: [b.id])

        model.showLabels(for: [a.id, b.id])
        let sheet = try #require(model.labelsSheet)
        #expect(sheet.noteIDs == [a.id, b.id])
        #expect(sheet.common == [y.id], "only y is ticked")

        #expect(model.setLabels(sheet.common.union([x.id]), on: sheet.noteIDs))
        #expect(try labelIDs(of: a) == [x.id, y.id])
        #expect(try labelIDs(of: b) == [x.id, y.id])
        #expect(model.banner == nil)

        #expect(model.setLabels([], on: sheet.noteIDs), "everything unticked")
        #expect(try labelIDs(of: a).isEmpty)
        #expect(try labelIDs(of: b).isEmpty)
    }

    @Test func theSheetIsForSeveralNotesOnly() async throws {
        try await listed()
        model.showLabels(for: [notes[0].id])
        #expect(model.labelsSheet == nil, "one note has its popover")
        model.showLabels(for: [])
        #expect(model.labelsSheet == nil)
    }

    @Test func aLabelChangeThatFailsChangesNothingAndSaysSo() async throws {
        try await listed()
        let x = try model.store.createLabel(name: "x"), y = try model.store.createLabel(name: "y")
        try model.store.setLabels([x.id], onNotes: [notes[0].id, notes[1].id])
        model.writeLabels = { _, _ in throw Refused() }
        #expect(!model.setLabels([y.id], on: [notes[0].id, notes[1].id]))
        #expect(model.banner?.hasPrefix("Could not change the labels, and no note was changed") == true)
        #expect(try labelIDs(of: notes[0]) == [x.id])
        #expect(try labelIDs(of: notes[1]) == [x.id])
    }

    @Test func labelsForNotesThatAreGoneSaySo() async throws {
        try await listed()
        let x = try model.store.createLabel(name: "x")
        let ids = [notes[0].id, notes[1].id]
        try model.store.delete(id: notes[0].id)
        #expect(model.setLabels([x.id], on: ids))
        #expect(model.banner == "Labels set on 1 of 2 notes: the rest were already gone.")
        try model.store.delete(id: notes[1].id)
        #expect(!model.setLabels([x.id], on: ids))
        #expect(model.banner == "The labels were not changed: the notes are gone.")
    }

    // MARK: Export

    @Test func exportingASelectionWritesThoseNotesAndOnlyTheirImages() async throws {
        let store = model.store
        let shown = try store.addAttachment(Data([1, 2, 3]), contentType: "public.png", noteID: notes[0].id)
        let elsewhere = try store.addAttachment(Data([4, 5, 6]), contentType: "public.png", noteID: notes[4].id)
        var first = notes[0], last = notes[4]
        first.body = "alpha " + AttachmentReference.markdown(for: shown.id)
        last.body = "beta " + AttachmentReference.markdown(for: elsewhere.id)
        try store.save(first)
        try store.save(last)
        let label = try store.createLabel(name: "kept")
        try store.setLabels([label.id], onNotes: [notes[1].id])

        let parent = FileManager.default.temporaryDirectory.appendingPathComponent("boopstash-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }

        let selected = [notes[0].id, notes[1].id, notes[2].id]
        let (folder, count) = try ExportPanel.export(from: store, only: selected, into: parent)
        #expect(count == 3)
        #expect(folder.deletingLastPathComponent().standardizedFileURL == parent.standardizedFileURL)
        #expect(folder.lastPathComponent.hasPrefix("BoopStash export "))

        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        let documents = files.filter { $0.hasSuffix(".md") }
        #expect(documents.count == 3)
        #expect(Set(documents.map { String($0.dropFirst(11)) }) == ["note 0.md", "note 1.md", "note 2.md"])
        #expect(files.count == 4, "three notes and the attachments folder")
        let images = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(NoteExport.attachmentsFolder).path)
        #expect(images == [shown.fileName], "not the image of a note that was not selected")
        let labelled = try #require(documents.first { $0.hasSuffix("note 1.md") })
        #expect(try String(contentsOf: folder.appendingPathComponent(labelled), encoding: .utf8).contains("labels: [kept]"))

        // A second export the same day gets its own folder, and with no
        // selection named it is every note, as Export All Notes….
        let (again, all) = try ExportPanel.export(from: store, into: parent)
        #expect(again != folder)
        #expect(all == 5)
    }
}
