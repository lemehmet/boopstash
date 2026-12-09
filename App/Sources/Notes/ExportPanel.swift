import AppKit
import BoopstashCore

/// File ▸ Export All Notes… and Export Selected Notes… (#336): asks for a
/// folder, then writes the notes into a new dated folder inside it, so an
/// export never mixes with what is there.
@MainActor
enum ExportPanel {
    /// `only`: the selected notes; nil exports every note.
    static func run(model: AppModel, only ids: [UUID]? = nil) {
        // Exporting reads the store; an edit that could not be saved would be
        // missing from the export while it claimed success.
        guard model.flushAll() else {
            model.banner = "Export cancelled: some edits could not be saved. \(model.banner ?? "")"
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        panel.message = "Choose where to put the exported notes. A new folder is created inside it."
        guard panel.runModal() == .OK, let parent = panel.url else { return }

        do {
            let (folder, count) = try export(from: model.store, only: ids, into: parent)
            model.banner = "Exported \(count) note\(count == 1 ? "" : "s")."
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } catch {
            model.banner = "Export failed: \(error.localizedDescription)"
        }
    }

    /// Writes the notes, the attachments they refer to and their labels
    /// into a new dated folder in `parent`. Returns the folder and how many
    /// notes it holds: of `ids`, those still in the store.
    static func export(from store: NoteStore, only ids: [UUID]? = nil, into parent: URL, now: Date = Date()) throws -> (folder: URL, count: Int) {
        let notes = try ids.map(store.notes(ids:)) ?? store.notes(matching: NoteQuery(limit: Int(Int32.max)))
        let stamp = now.formatted(.iso8601.year().month().day().dateSeparator(.dash))
        var folder = parent.appendingPathComponent("BoopStash export \(stamp)")
        var counter = 2
        while FileManager.default.fileExists(atPath: folder.path) {
            folder = parent.appendingPathComponent("BoopStash export \(stamp) \(counter)")
            counter += 1
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        var attachments: [UUID: NoteAttachment] = [:]
        for note in notes {
            for attachment in try store.attachments(referencedBy: note.body) { attachments[attachment.id] = attachment }
        }
        let labels = try store.labelCatalog()
        for file in NoteExport.files(for: notes, attachments: attachments, labels: labels) {
            try file.contents.write(to: folder.appendingPathComponent(file.name), atomically: true, encoding: .utf8)
        }
        if !attachments.isEmpty {
            let images = folder.appendingPathComponent(NoteExport.attachmentsFolder, isDirectory: true)
            try FileManager.default.createDirectory(at: images, withIntermediateDirectories: false)
            for attachment in attachments.values {
                try FileManager.default.copyItem(at: store.fileURL(for: attachment),
                                                 to: images.appendingPathComponent(attachment.fileName))
            }
        }
        return (folder, notes.count)
    }
}
