import Foundation
import GRDB

/// Several notes changed in one action (#336): deleted together, or given
/// one set of labels. Each is one transaction, so a failure changes no note,
/// and each note syncs as it does when changed alone.
extension NoteStore {
    /// The notes with these IDs that exist, in no particular order: the
    /// selection, for Export Selected Notes.
    public func notes(ids: [UUID]) throws -> [Note] {
        guard !ids.isEmpty else { return [] }
        return try writer.read { db in try Note.fetchAll(db, keys: ids) }
    }

    /// Deletes the notes, and the attachments they owned that no saved note
    /// left refers to, in one transaction. Returns the IDs deleted, in the
    /// order given: a note already gone is left out. A caller holding
    /// unsaved edits that may refer to the attachments passes false and
    /// leaves them to `removeUnreferencedAttachments`, as for one note.
    @discardableResult
    public func delete(ids: [UUID], removingOrphanedAttachments: Bool = true) throws -> [UUID] {
        var seen = Set<UUID>()
        let ids = ids.filter { seen.insert($0).inserted }
        guard !ids.isEmpty else { return [] }
        let (deleted, orphans) = try writer.write { db -> ([UUID], [NoteAttachment]) in
            var deleted: [UUID] = []
            for id in ids {
                try Self.recordTombstone(kind: .note, id: id, table: "note", db)
                if try Note.deleteOne(db, key: id) { deleted.append(id) }
            }
            guard removingOrphanedAttachments, !deleted.isEmpty else { return (deleted, []) }
            let owned = try NoteAttachment.filter(deleted.contains(Column("noteID"))).fetchAll(db)
            guard !owned.isEmpty else { return (deleted, []) }
            // Read once every note is gone: an image two of the deleted
            // notes showed is an orphan, one a remaining note shows is not.
            let referenced = try Self.referencedAttachmentIDs(db)
            let orphans = owned.filter { !referenced.contains($0.id) }
            for orphan in orphans { try Self.recordTombstone(kind: .attachment, id: orphan.id, table: "attachment", db) }
            try NoteAttachment.deleteAll(db, keys: orphans.map(\.id))
            return (deleted, orphans)
        }
        removeFiles(of: orphans)
        return deleted
    }

    /// Makes `labelIDs` the labels of every note in `noteIDs`, in one
    /// transaction: labels not in the set come off, those in it go on.
    /// Returns the notes it was set on, in the order given; a note deleted
    /// meanwhile is left out.
    ///
    /// An ID in `labelIDs` whose label is not in the catalog (deleted
    /// meanwhile) is left out. A note whose labels already are the set is
    /// not touched, so it is not sent again. On a note that does change,
    /// the set replaces everything it carried, the IDs whose label never
    /// arrived included, as the next local save of the note would (ADR
    /// 0011). As for one label, `updatedAt` stays: the note keeps its place.
    @discardableResult
    public func setLabels(_ labelIDs: Set<UUID>, onNotes noteIDs: [UUID]) throws -> [UUID] {
        var seen = Set<UUID>()
        let noteIDs = noteIDs.filter { seen.insert($0).inserted }
        guard !noteIDs.isEmpty else { return [] }
        return try writer.write { db in
            let wanted = labelIDs.isEmpty ? [] : labelIDs.intersection(try UUID.fetchSet(db, sql: "SELECT id FROM label"))
            var found: [UUID] = []
            for noteID in noteIDs {
                guard try Note.exists(db, key: noteID) else { continue }
                found.append(noteID)
                guard try Self.labelIDs(of: noteID, db) != wanted else { continue }
                try Self.setLabelIDs(wanted, of: noteID, db)
                try Self.markLabelsChanged(of: noteID, db)
            }
            return found
        }
    }
}
