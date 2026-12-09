import AppKit
import BoopstashCore
import notify
import os
import UniformTypeIdentifiers
import Observation

@MainActor
@Observable
final class AppModel {
    let store: NoteStore
    private(set) var notes: [Note] = [] {
        didSet { narrowListSelection() }
    }
    /// The open note: one note or none, whatever the list has selected.
    /// The editor, drafts and the problem report read this (#336).
    var selection: UUID? {
        didSet {
            guard selection != oldValue else { return }
            // Only the note Previous or Next Note is opening opens quietly.
            if selection != openingQuietly { openingQuietly = nil }
            // Set from outside the list (a new note, a capture): the list
            // shows that note selected, and nothing else.
            if let selection {
                if listSelection != [selection] { listSelection = [selection] }
            } else if listSelection.count == 1 {
                listSelection = []
            }
        }
    }
    /// What the list has selected, which can be several notes (#336).
    /// Exactly one selected note is the open one; several open none.
    var listSelection: Set<UUID> = [] {
        didSet {
            guard listSelection != oldValue else { return }
            let open = NoteListSelection.openNote(in: listSelection)
            if selection != open { selection = open }
        }
    }
    /// The notes a delete is asking about, while its question is up.
    var deleteQuestion: [UUID]?
    /// The labels sheet for several notes, while it is up.
    var labelsSheet: SeveralNotesLabels?
    /// The notes Remove All Labels is asking about, while its question is
    /// up (#337).
    var removeLabelsQuestion: [UUID]?
    /// The note Previous or Next Note is opening while the keyboard is
    /// somewhere other than the editor: its editor leaves the keyboard
    /// there, where an editor otherwise takes it as its note opens (#337).
    @ObservationIgnored var openingQuietly: UUID?
    var query = NoteQuery() {
        didSet {
            guard query != oldValue else { return }
            // A new search ends "similar to" (#157).
            if query.text != oldValue.text, !query.text.isEmpty { similarTo = nil }
            observe()
        }
    }
    /// A one-line message for the window, such as why a capture was refused.
    var banner: String?
    /// Every label and which notes carry them (#183), observed as a whole so
    /// the list's chips cost no read per row.
    var labelCatalog = LabelCatalog()
    @ObservationIgnored var labelObservation: Task<Void, Never>?
    /// Whether the key window's focus is a note editor; editor-only menu
    /// commands are disabled otherwise (#25). It is worked out from the key
    /// window rather than kept from editor reports: each window keeps its
    /// own first responder, so an editor in a window that is no longer key
    /// still holds focus there.
    private(set) var editorHasFocus = false
    /// The key window's first responder; replaceable for tests.
    @ObservationIgnored var keyResponder: () -> NSResponder? = { NSApp.keyWindow?.firstResponder }

    // MARK: Sync

    /// Settings ▸ General ▸ iCloud; off until the user turns it on.
    static let syncKey = "syncWithICloud"
    /// What Settings shows about sync while it is on.
    private(set) var syncAccountProblem: String?
    private(set) var syncProblem: String?
    /// Whether the user turned sync on, in memory: true also when the
    /// engine could not start, and for a run that does not remember the
    /// setting (the schema seed).
    private(set) var syncTurnedOn = false
    var lastSynced: Date?
    @ObservationIgnored private var syncEngine: LiveSyncEngine?
    /// The engine, made only when sync is on; replaceable for tests.
    @ObservationIgnored var makeSyncEngine: (NoteStore, @escaping @Sendable (LiveSyncEngine.Event) -> Void,
                                             @escaping LiveSyncEngine.ApplyRemote) throws -> LiveSyncEngine = {
        try LiveSyncEngine(store: $0, report: $1, applyRemote: $2)
    }
    /// Counts changes from iCloud per note, so an open editor reloads
    /// text that changed under it.
    private(set) var remoteRevisions: [UUID: Int] = [:]

    /// Applies changes from iCloud between edits: drafts are saved first,
    /// so a note being edited merges (and keeps a conflict copy) instead of
    /// being overwritten by the next keystroke, then editors reload.
    @discardableResult
    func applyRemote(_ work: () -> LiveSyncEngine.RemoteOutcome) -> LiveSyncEngine.RemoteOutcome {
        _ = flushAll()
        let outcome = work()
        for id in outcome.changed { remoteRevisions[id, default: 0] += 1 }
        return outcome
    }

    var isSyncing: Bool { syncEngine != nil }
    /// Screenshots' demo mode (debug builds) shows sync on, without an engine.
    @ObservationIgnored var demoSync = false
    /// This launch's What's New (#253). Only a real launch makes one: demo
    /// mode, the screenshots and tests never show the sheet.
    @ObservationIgnored var whatsNew: ReleaseNotesOffer?
    /// Whether Settings offers sync, and shows it running.
    var canSync: Bool { syncAvailable() || demoSync }
    /// Whether this build was signed for iCloud; replaceable for tests.
    @ObservationIgnored var syncAvailable: () -> Bool = { LiveSyncEngine.isAvailable }
    var showsSyncing: Bool { isSyncing || demoSync }

    /// Starts or stops sync. Starting is the first contact with CloudKit
    /// (ADR 0008); stopping keeps everything here and the engine's place.
    /// False for a run that must leave the user's setting alone (the schema
    /// seed): starting, stopping and an automatic stop all stay in memory.
    @ObservationIgnored var remembersSyncSetting = true

    func setSyncEnabled(_ enabled: Bool) {
        if remembersSyncSetting { UserDefaults.standard.set(enabled, forKey: Self.syncKey) }
        syncTurnedOn = enabled
        guard enabled, syncAvailable() else {
            syncEngine?.stop()
            syncEngine = nil
            syncAccountProblem = nil
            syncProblem = nil
            return
        }
        guard syncEngine == nil else { return }
        do {
            syncEngine = try makeSyncEngine(store, { [weak self] event in
                Task { @MainActor in self?.handle(event) }
            }, { [weak self] work in
                await MainActor.run { self?.applyRemote(work) }
            })
            NSApp.registerForRemoteNotifications()
        } catch {
            syncProblem = "Could not start sync: \(error.localizedDescription)"
        }
    }

    func syncNow() {
        guard let syncEngine else { return }
        Task { await syncEngine.syncNow() }
    }

    private func handle(_ event: LiveSyncEngine.Event) {
        switch event {
        case .fetched(let date, let first):
            lastSynced = date
            // Synced attachments nothing refers to, now that other devices'
            // notes are in; only once every draft is saved, since the store
            // sees saved bodies only (#107).
            if first, flushAll() { _ = try? store.removeUnreferencedAttachments(includingSynced: true) }
        case .sent(let date, let failed):
            lastSynced = date
            if !failed { syncProblem = nil }
        case .account(let problem):
            syncAccountProblem = problem
        case .problem(let message):
            syncProblem = message
        case .stoppedByServer(let message):
            setSyncEnabled(false)
            banner = message
        }
    }

    // MARK: Scripts

    /// The scripts the picker offers (ADR 0005), bundled and the user's own
    /// (#59), reloaded when the Scripts folder changes.
    private(set) var scriptLibrary = ScriptLibrary.all()
    @ObservationIgnored private var scriptsWatcher: FolderWatcher?
    /// The user's Scripts folder; replaceable for tests.
    @ObservationIgnored var scriptsFolder: URL? = UserScriptsFolder.url

    /// Reads the scripts again. The folder watch sees files added, removed
    /// and renamed, but not a script edited in place, so opening the picker
    /// reloads too.
    func reloadScripts() {
        scriptLibrary = ScriptLibrary.all(userFolder: scriptsFolder)
    }

    /// Starts watching the user's Scripts folder.
    func watchScripts() {
        guard scriptsWatcher == nil, let url = scriptsFolder else { return }
        scriptsWatcher = FolderWatcher(url) { [weak self] in self?.reloadScripts() }
    }
    @ObservationIgnored let scriptRunner = LiveScriptRunner()
    private(set) var lastScript: BoopScript?

    /// The key window's editor, which a picker opened now will run in.
    /// Each picker keeps its own (#85): the model holds no shared target,
    /// so two windows' pickers cannot run in each other's notes.
    func keyEditor() -> BoopTextView? {
        guard let editor = BoopTextView.editor(for: keyResponder()) else {
            NSSound.beep()
            return nil
        }
        return editor
    }

    /// With `preview` the script's result is shown as a diff to keep or
    /// discard (#245) and not applied at once.
    func run(_ script: BoopScript, in editor: BoopTextView, preview: Bool = false) {
        lastScript = script
        Task { await editor.run(script, with: scriptRunner, preview: preview) }
    }

    /// Settings ▸ Model (ADR 0014): the model endpoint the user set up,
    /// if they did. Only `live()` gives a model the user's own, which
    /// reads their settings and, for a request, their Keychain; a model
    /// made any other way (a test's, #283) has none until it is handed
    /// one, so it reads neither.
    @ObservationIgnored var modelEndpoint: ModelEndpointStore?
    /// What writes a first draft in the script workbench (#247): the
    /// user's own model endpoint. With none configured it says so, and
    /// the workbench has no prompt field; nor has it with no endpoint
    /// store at all.
    @ObservationIgnored lazy var scriptGenerator: (any ScriptGenerator)? = modelEndpoint?.generator
    /// The script the workbench held when it last closed, in memory only,
    /// so that closing the workbench does not lose a script half written.
    @ObservationIgnored var workbenchDraft: String?
    /// Where the workbench's window remembers its frame and its split.
    @ObservationIgnored var workbenchLayout = ScriptWorkbenchLayoutStore.standard

    /// Scripts ▸ Script Workbench…: opens the workbench for `editor`'s
    /// note in a window of its own (#285), with the script it last held,
    /// or the line-by-line skeleton. Chosen again for an editor that has
    /// one, the open window comes forward.
    func openWorkbench(in editor: BoopTextView) {
        if let open = editor.workbench {
            open.bringForward()
            return
        }
        reloadScripts()
        let draft = workbenchDraft.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let session = ScriptWorkbenchSession(
            editor: editor, script: draft ?? ScriptSkeleton.lineByLine.source,
            scripts: scriptLibrary.scripts, folder: scriptsFolder,
            runner: { [scriptRunner] request in await scriptRunner.run(request) },
            generator: scriptGenerator,
            layout: workbenchLayout,
            onSaved: { [weak self] in self?.reloadScripts() },
            onClose: { [weak self] script in self?.workbenchDraft = script })
        ScriptWorkbenchSession.open(session)
    }

    func runLastScript() {
        guard let script = lastScript, let editor = keyEditor() else { return }
        run(script, in: editor)
    }

    /// The focused editor's language, for the commands that depend on it.
    /// SwiftUI commands are not validated through the responder chain, so
    /// this is observable state they read.
    private(set) var editorLanguage: SyntaxLanguage?

    var canFormatDocument: Bool { editorHasFocus && DocumentFormatter.canFormat(editorLanguage) }
    var canSortJSONKeys: Bool { editorHasFocus && DocumentFormatter.canFormat(editorLanguage, style: .sortedKeys) }

    /// Whether the focused editor's selection is an image whose text can be
    /// copied (#243).
    private(set) var editorHasSelectedImage = false
    var canCopyImageText: Bool { editorHasFocus && editorHasSelectedImage }

    func refreshEditorFocus() {
        // The find widget's fields count as the editor: its menu items
        // stay usable while the query is typed, and the editor-only
        // commands reach the editor through the widget (supplementalTarget).
        let editor = BoopTextView.editor(for: keyResponder())
        editorHasFocus = editor != nil
        // The keyboard is in an editor: no note is opening quietly any more.
        if editorHasFocus { openingQuietly = nil }
        editorLanguage = editor?.syntax.currentLanguage
        editorHasSelectedImage = editor?.selectedImage != nil
    }

    /// Bumped when an attachment's row or file arrived or went, so every
    /// open editor draws its chips again (#251).
    private(set) var attachmentsRevision = 0
    @ObservationIgnored private var attachmentsWatcher: FolderWatcher?
    @ObservationIgnored private var attachmentRows: Task<Void, Never>?

    /// Keeps what depends on an image being here current while nothing in
    /// the editor changes (#251): iCloud brings or removes an attachment
    /// without a note revision, and a file can go underneath the app. The
    /// commands are SwiftUI's, which read the model's state when it changes
    /// and are not asked again when their menu opens, so the state itself
    /// is refreshed: on a change in the attachments folder, and on a commit
    /// to the attachment table, since a file is in place before its row is.
    func watchAttachments() {
        guard attachmentRows == nil else { return }
        attachmentsWatcher = FolderWatcher(store.attachmentsDirectory) { [weak self] in self?.attachmentsMayHaveChanged() }
        let changes = store.attachmentChanges()
        attachmentRows = Task { [weak self] in
            for await _ in changes { self?.attachmentsMayHaveChanged() }
        }
    }

    func attachmentsMayHaveChanged() {
        attachmentsRevision &+= 1
        // The focused editor now, not when SwiftUI next updates it: its
        // record of the selection and the model's stay in step.
        BoopTextView.editor(for: keyResponder())?.attachmentsMayHaveChanged()
        refreshEditorFocus()
    }

    /// An editor gained or lost focus, or went away. The window's first
    /// responder settles only after the change, so look on the next turn.
    func editorFocusMayHaveChanged() {
        DispatchQueue.main.async { [weak self] in self?.refreshEditorFocus() }
    }

    @ObservationIgnored private let sources = SourceAppTracker()
    @ObservationIgnored private var observation: Task<Void, Never>?
    /// Unsaved edits, saved after a pause (Core's, shared with iOS, #75).
    @ObservationIgnored let drafts: NoteDrafts
    @ObservationIgnored private var dayObserver: NSObjectProtocol?
    @ObservationIgnored private var keyObservers: [NSObjectProtocol] = []
    @ObservationIgnored private let notifications: NotificationCenter
    /// Requests in flight, so leaving and re-entering a note does not ask
    /// twice. What was titled is persisted on the note (`modelTitledHash`).
    @ObservationIgnored private var modelTitleRequests: Set<UUID> = []

    /// Settings ▸ "Name notes with Apple Intelligence"; on by default where
    /// the on-device model is available.
    static let modelTitlesKey = "modelTitles"
    private var usesModelTitles: Bool {
        modelTitlesEnabled() && modelTitlesAvailable()
    }

    /// The setting, the model's availability and the model itself, behind
    /// closures so tests can stand in for Apple Intelligence.
    @ObservationIgnored var modelTitlesEnabled: () -> Bool = {
        UserDefaults.standard.object(forKey: AppModel.modelTitlesKey) as? Bool ?? true
    }
    @ObservationIgnored var modelTitlesAvailable: () -> Bool = { LiveModelTitler.isAvailable }
    @ObservationIgnored var modelTitler: @MainActor (String, ContentKind) async -> String? = { body, kind in
        await LiveModelTitler().modelTitle(for: body, kind: kind)
    }

    /// Edits are saved after typing pauses for this long, and immediately
    /// when the selection changes or the app quits.

    /// `notifications` carries the window-key changes; tests pass their own
    /// so their posts never reach the rest of the app.
    init(store: NoteStore, notifications: NotificationCenter = .default) {
        self.store = store
        self.notifications = notifications
        drafts = NoteDrafts(store: store)
        drafts.onError = { [weak self] in self?.banner = $0 }
        observe()
        observeLabels()
        if semanticSearchEnabled() { watchPendingEmbeddings() }
        // The store re-evaluates "last N days" on every fetch, but with no
        // edits nothing fetches; at midnight, start over so "Today" is today.
        dayObserver = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.observe() }
        }
        // Another window becoming key (another note window, Settings) moves
        // focus without any editor resigning.
        keyObservers = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map { name in
            notifications.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshEditorFocus() }
            }
        }
    }

    isolated deinit {
        if let dayObserver { NotificationCenter.default.removeObserver(dayObserver) }
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        if changeToken != NOTIFY_TOKEN_INVALID { notify_cancel(changeToken) }
        keyObservers.forEach(notifications.removeObserver)
        attachmentRows?.cancel()
    }

    /// The app's own model: the user's notes, and their settings.
    static func live() throws -> AppModel {
        let model = try opened()
        model.modelEndpoint = .live()
        return model
    }

    private static func opened() throws -> AppModel {
        #if DEBUG
        // Screenshots (#69): made-up notes in memory; the real store, sync
        // and the Scripts folder are never touched.
        // The CloudKit schema (CONTRIBUTING ▸ iCloud schema): a note with every
        // field, synced from memory to a development build's Development
        // environment; the real store is never opened.
        if UserDefaults.standard.bool(forKey: "BoopStashSeedSchema") {
            let model = AppModel(store: try DemoNotes.schemaSeedStore())
            // For this run only: the user's own setting stays as it was.
            model.remembersSyncSetting = false
            model.setSyncEnabled(true)
            return model
        }
        if UserDefaults.standard.bool(forKey: "BoopStashDemo") {
            let model = AppModel(store: try DemoNotes.store())
            // Bundled scripts only: the user's folder and its file names stay
            // out of the shots.
            model.scriptsFolder = nil
            model.reloadScripts()
            model.demoSync = true
            model.lastSynced = Date().addingTimeInterval(-120)
            let index = UserDefaults.standard.integer(forKey: "BoopStashDemoNote")
            model.selection = try model.store.notes(matching: NoteQuery()).dropFirst(index).first?.id
            // The search shot: "invoice" finds the hosting bill by meaning.
            if let search = UserDefaults.standard.string(forKey: "BoopStashDemoSearch") { model.query.text = search }
            // The workbench shot: no model endpoint and no remembered frame
            // of the user's (a debug build shares the installed app's
            // preferences): the workbench's layout goes to a scratch domain,
            // emptied first, so that one shot's layout is not the next one's.
            model.scriptGenerator = nil
            let demoDomain = "com.lemehmet.boopstash.demo"
            UserDefaults.standard.removePersistentDomain(forName: demoDomain)
            if let scratch = UserDefaults(suiteName: demoDomain) {
                model.workbenchLayout = ScriptWorkbenchLayoutStore(defaults: scratch)
            }
            return model
        }
        #endif
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let own = support.appendingPathComponent("Boopstash", isDirectory: true)
        // In the App Group, where the `boopstash` command reaches it too
        // (ADR 0009): moved there once, merged if both have a store, and
        // left at home if the move cannot happen. Only a build signed by the
        // team may use the group; an ad hoc one (Debug) stays at home.
        var folder = own, shared = false, merged = 0
        if let group = SharedStore.folder {
            // Scripts and key bindings are the app's alone: they stay home.
            (folder, shared, merged) = try NoteStore.sharedStoreFolder(own: own, group: group, keepingAtHome: ["Scripts", "keybindings.json"])
        }
        let store = try NoteStore.open(at: folder.appendingPathComponent(SharedStore.fileName), shared: shared)
        // Attachments nothing refers to any more, after a day's grace so an
        // undo can still bring a deleted image back within a session.
        _ = try? store.removeUnreferencedAttachments()
        Log.store.info("store opened: in the App Group \(shared), \(merged) notes merged")
        let model = AppModel(store: store)
        // Asked before anything is written: notes already here mean an
        // update, none a first install, which is shown nothing (#253).
        model.whatsNew = LiveReleaseNotes.offer(for: store)
        if merged > 0 {
            model.banner = "\(merged) notes from an earlier copy of BoopStash on this Mac were added to your notes."
        } else if SharedStore.folder != nil, !shared {
            // The command finds no store in the group and says so; it never
            // works on other notes than these.
            model.banner = "The boopstash command cannot reach your notes: they could not be moved to the folder it shares with BoopStash."
        }
        if shared { model.watchOtherProcesses() }
        model.watchScripts()
        model.watchAttachments()
        if UserDefaults.standard.bool(forKey: syncKey) { model.setSyncEnabled(true) }
        return model
    }

    /// Notes another process wrote (the `boopstash` command): GRDB's
    /// observation sees only this process's commits.
    func refresh() {
        observe()
        // Labels the command created or put on a note: their own stream.
        observeLabels()
        syncEngine?.takeChangesFromElsewhere()
        recognizePendingImages()
        // The pending-embedding count is observed in this process only.
        embedPendingNotes()
    }

    /// The command's notes arrive with rule titles (ADR 0009): each list
    /// asks for model titles for those in it, once per note per launch, so
    /// a model that cannot title one is not asked on every change.
    @ObservationIgnored private var commandNotesTitled: Set<UUID> = []

    private func titleCommandNotes(_ notes: [Note]) {
        guard usesModelTitles else { return }
        for note in notes.prefix(50) where note.sourceAppName == CommandLineTool.sourceAppName && !note.titleIsUserSet
            && !note.hasCurrentModelTitle && !commandNotesTitled.contains(note.id) {
            commandNotesTitled.insert(note.id)
            requestModelTitle(for: note)
        }
    }

    @ObservationIgnored private var changeToken: Int32 = NOTIFY_TOKEN_INVALID
    @ObservationIgnored private var activeObserver: NSObjectProtocol?

    /// The command posts `SharedStore.changedNotification` after a write;
    /// coming to the front catches one missed while suspended.
    func watchOtherProcesses() {
        guard changeToken == NOTIFY_TOKEN_INVALID else { return }
        notify_register_dispatch(SharedStore.changedNotification, &changeToken, .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// The list's results for a query, and the label catalog, as the store
    /// delivers them; replaceable so a test can deliver them by hand (#221).
    @ObservationIgnored lazy var noteResults: (NoteQuery) -> any AsyncSequence<[Note], any Error> = { [store] in store.results($0) }
    @ObservationIgnored lazy var labelCatalogResults: () -> any AsyncSequence<LabelCatalog, any Error> = { [store] in store.labelCatalogs() }

    private func observe() {
        observation?.cancel()
        let values = noteResults(query)
        observation = Task { [weak self] in
            do {
                for try await notes in values {
                    // A value the replaced observation had already received
                    // would otherwise overwrite the new query's list, and
                    // nothing re-delivers until the next change (#200).
                    guard !Task.isCancelled else { return }
                    self?.notes = notes
                    self?.titleCommandNotes(notes)
                    // A change may have added an image to read.
                    self?.recognizePendingImages()
                    self?.findRelated()
                }
            } catch {
                self?.banner = "Could not read notes: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Semantic search (#157)

    /// Settings ▸ General ▸ Search; on unless turned off.
    static let semanticSearchKey = "semanticSearch"
    @ObservationIgnored var semanticSearchEnabled: () -> Bool = {
        UserDefaults.standard.object(forKey: AppModel.semanticSearchKey) as? Bool ?? true
    }
    /// Notes close in meaning to the search that its words did not find,
    /// listed after them.
    private(set) var related: [Note] = [] {
        didSet { narrowListSelection() }
    }
    /// The note whose similar notes the list shows, instead of a search.
    var similarTo: UUID? {
        didSet {
            guard similarTo != oldValue else { return }
            narrowListSelection()
            findRelated()
        }
    }
    /// The bundled model, on device; replaceable for tests.
    @ObservationIgnored var embed: Embedder = { await LiveEmbedder.shared.embed($0) }
    @ObservationIgnored private var embedding: Task<Void, Never>?
    @ObservationIgnored private var embeddingRequested = false
    @ObservationIgnored private var relating: Task<Void, Never>?
    @ObservationIgnored private var pendingWatch: Task<Void, any Error>?

    /// Keeps every note's embedding current, off the main actor, as the
    /// image-text worker does.
    func embedPendingNotes() {
        guard semanticSearchEnabled() else { return }
        guard embedding == nil else {
            embeddingRequested = true
            return
        }
        embeddingRequested = false
        let store = self.store, embed = self.embed
        let work = Task.detached(priority: .utility) { await store.embedPendingNotes(with: embed) }
        embedding = Task { [weak self] in
            await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled else { return }
            self.embedding = nil
            if self.embeddingRequested { self.embedPendingNotes() } else { self.findRelated() }
        }
    }

    /// Runs the worker whenever notes await embedding: new or changed
    /// notes, here or synced, but not a change of search.
    func watchPendingEmbeddings() {
        pendingWatch?.cancel()
        let counts = store.pendingEmbeddings()
        pendingWatch = Task { [weak self] in
            for try await count in counts where count > 0 {
                self?.embedPendingNotes()
            }
        }
    }

    /// Settings ▸ General ▸ Search ▸ Find notes by meaning, changed: start
    /// or stop now, not at the next edit.
    func semanticSearchChanged() {
        if semanticSearchEnabled() {
            watchPendingEmbeddings()
            findRelated()
        } else {
            pendingWatch?.cancel()
            pendingWatch = nil
            embedding?.cancel()
            embedding = nil
            embeddingRequested = false
            relating?.cancel()
            related = []
            similarTo = nil
        }
    }

    /// Fills `related`: notes similar to the open "similar to" note, or to
    /// the search text (three or more characters) and not already found by
    /// its words. After a short pause, so typing is not held up.
    func findRelated() {
        relating?.cancel()
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard semanticSearchEnabled(), similarTo != nil || text.count >= 3 else {
            related = []
            return
        }
        let store = self.store, embed = self.embed, query = self.query, similarTo = self.similarTo
        let shown = similarTo.map { Set([$0]) } ?? Set(notes.map(\.id))
        relating = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            // Cancelling this search (the next keystroke, the setting off)
            // stops the detached work too, not only the wait for it (#165).
            let work = Task.detached(priority: .userInitiated) { () -> [Note] in
                let vector: [Float]?
                if let similarTo { vector = try? store.embedding(of: similarTo) } else { vector = await embed(text) }
                guard let vector, !Task.isCancelled else { return [] }
                return (try? store.notesSimilar(to: vector, within: similarTo == nil ? query : NoteQuery(), excluding: shown, limit: similarTo == nil ? 10 : 20))?.map(\.note) ?? []
            }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled else { return }
            self.related = found
        }
    }

    /// Note ▸ Show Similar Notes: the list shows the notes closest in
    /// meaning to this one.
    func showSimilar(to id: UUID) {
        flush(id)
        query.text = ""
        similarTo = id
    }

    // MARK: Image text

    /// Reads an image's text on device (#53); replaceable for tests.
    @ObservationIgnored var recognizeText: @Sendable (Data) async -> String? = { await LiveTextRecognizer.text(in: $0) }
    @ObservationIgnored private var recognition: Task<Void, Never>?
    /// A request that came while the worker was finishing: run again.
    @ObservationIgnored private var recognitionRequested = false
    /// Called between the worker's last empty query and its end; for tests.
    @ObservationIgnored var recognitionWillFinish: () -> Void = {}

    /// Reads the text of images not read yet, one at a time at low
    /// priority, so screenshots become searchable. Images from before this
    /// existed are read too. An image deleted meanwhile is skipped.
    func recognizePendingImages() {
        guard recognition == nil else {
            recognitionRequested = true
            return
        }
        recognitionRequested = false
        let store = self.store
        let recognize = recognizeText
        recognition = Task { [weak self] in
            // Reading a file of up to 20 MB and recognising its text both
            // happen off the main actor; the store is safe from any thread.
            await Task.detached(priority: .utility) {
                await store.recognizePendingImages(with: recognize)
            }.value
            guard let self else { return }
            // The worker has found nothing left and is about to finish: the
            // window the rerun flag covers. Tests add an image here.
            self.recognitionWillFinish()
            self.recognition = nil
            // An image added after the worker's last look would otherwise
            // wait for the next change or launch.
            if self.recognitionRequested { self.recognizePendingImages() }
        }
    }

    /// An image's text for Copy Text from Image (#243): what is stored, or
    /// read now, off the main actor, when the worker has not got to it.
    func imageText(of id: UUID) async -> ImageTextRead {
        let store = self.store
        let recognize = recognizeText
        return await Task.detached(priority: .userInitiated) {
            await store.recognizedText(of: id, recognizing: recognize)
        }.value
    }

    /// The current version of a note: the unsaved draft if there is one,
    /// otherwise the store. Not the observed list, which lags a save by a
    /// delivery and would hand back the previous version as the base for the
    /// next edit.
    func note(id: UUID) -> Note? {
        drafts.note(id: id) ?? notes.first { $0.id == id }
    }

    // MARK: Creating

    func newNote() {
        let note = Note(title: "", body: "", createdAt: Date())
        insert(note)
    }

    /// Where a capture came from, which decides how loudly to report it.
    enum CaptureOrigin {
        /// File ▸ New Note from Clipboard, with BoopStash in front.
        case menu
        /// The global shortcut or a service, with another app in front:
        /// the window may not be visible, so success is a sound.
        case hotKey, service
        /// Dropped on the note list: the window is in view.
        case drop
    }

    func captureClipboard(origin: CaptureOrigin = .menu) {
        capture(from: .general, origin: origin)
    }

    /// Returns why nothing was saved, or nil on success.
    @discardableResult
    func capture(from pasteboard: NSPasteboard, origin: CaptureOrigin) -> String? {
        let message: String
        switch ClipboardCapture.read(from: pasteboard) {
        case .text(let text):
            Log.capture.info("capture (\(String(describing: origin), privacy: .public)): text, \(text.count) characters")
            let source = sources.lastOtherApp
            return save(text, origin: origin, sourceBundleID: source?.bundleID, sourceAppName: source?.name)
        case .image(let data, let type):
            Log.capture.info("capture (\(String(describing: origin), privacy: .public)): \(type.identifier, privacy: .public), \(data.count) bytes")
            let source = sources.lastOtherApp
            return saveImage(data, type: type, origin: origin, sourceBundleID: source?.bundleID, sourceAppName: source?.name)
        case .refused(.refuseConcealed):
            message = "Not saved: the clipboard holds a password manager item."
        case .refused:
            message = "Not saved: the app that copied this marked it as not to be kept."
        case .empty:
            message = origin == .service ? "The selection has no text to save." : "The clipboard has no text or image to save."
        }
        banner = message
        Log.capture.notice("capture (\(String(describing: origin), privacy: .public)) not saved: \(message, privacy: .public)")
        if origin == .hotKey {
            // A beep alone does not say why. The capture was the user's own
            // action, so bringing the window forward to show the reason is
            // fair; the Services menu reports through its error instead.
            NSSound.beep()
            NSApp.activate()
        }
        return message
    }

    /// Where a drop came from: a drag usually starts in the app that is in
    /// front (Finder, a browser); failing that, the last one that was.
    /// Replaceable so tests do not depend on what else is running.
    @ObservationIgnored lazy var dropSource: () -> (bundleID: String?, name: String?)? = { [sources] in
        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != Bundle.main.bundleIdentifier {
            return (front.bundleIdentifier, front.localizedName)
        }
        return sources.lastOtherApp
    }

    /// Stores a captured text as a new note. Returns why it failed, or nil.
    @discardableResult
    func save(_ text: String, origin: CaptureOrigin, title: String? = nil, sourceBundleID: String? = nil, sourceAppName: String? = nil) -> String? {
        // A drop's source is the one DropCapture saw when it happened (#31),
        // nil included: looking it up again now could name whatever app
        // came forward since.
        var note = Note(body: text, createdAt: Date(), sourceBundleID: sourceBundleID, sourceAppName: sourceAppName)
        if let title {
            note.title = title
            note.titleIsUserSet = true
        } else {
            note.title = RuleTitler.title(for: text, kind: ContentKind.detect(text))
        }
        return finishCapture(note, origin: origin)
    }

    /// Stores an image as a new note holding it (#51), titled by `title`
    /// (a file name) or "Image". Returns why it failed, or nil.
    @discardableResult
    func saveImage(_ data: Data, type: UTType, origin: CaptureOrigin, title: String? = nil, sourceBundleID: String? = nil, sourceAppName: String? = nil) -> String? {
        if case .failure(let refusal) = ImageImport.check(data, type: type) {
            banner = ImageImport.message(for: refusal, name: title)
            if origin == .hotKey { NSSound.beep(); NSApp.activate() }
            return banner
        }
        var note = Note(body: "", createdAt: Date(), sourceBundleID: sourceBundleID, sourceAppName: sourceAppName)
        let attachment: NoteAttachment
        do {
            attachment = try store.addAttachment(data, contentType: type.identifier, noteID: note.id)
            note.body = AttachmentReference.markdown(for: attachment.id) + "\n"
        } catch {
            banner = "Could not save the image: \(error.localizedDescription)"
            if origin == .hotKey { NSSound.beep(); NSApp.activate() }
            return banner
        }
        if let title {
            note.title = title
            note.titleIsUserSet = true
        } else {
            note.title = RuleTitler.title(for: note.body, kind: .plain)
        }
        let failure = finishCapture(note, origin: origin)
        // No note to show it: the image goes too, not just at the next sweep.
        if failure != nil { try? store.deleteAttachment(id: attachment.id) }
        return failure
    }

    /// An image added to an open note (paste or drop into the editor):
    /// stored as the note's attachment; returns the markdown to insert, or
    /// nil with the reason in the banner.
    func addImage(_ data: Data, type: UTType, to noteID: UUID) -> String? {
        if case .failure(let refusal) = ImageImport.check(data, type: type) {
            banner = ImageImport.message(for: refusal)
            return nil
        }
        do {
            return AttachmentReference.markdown(for: try store.addAttachment(data, contentType: type.identifier, noteID: noteID).id)
        } catch {
            banner = "Could not save the image: \(error.localizedDescription)"
            return nil
        }
    }

    private func finishCapture(_ note: Note, origin: CaptureOrigin) -> String? {
        // With another app in front the sound is the only feedback, so it
        // must not say "saved" when the write failed.
        let background = origin == .hotKey || origin == .service
        guard insert(note) else {
            if background { NSSound.beep() }
            // With another app in front the banner is out of sight; the
            // shortcut was the user's own action, so show why (#19). A
            // service reports through its error instead.
            if origin == .hotKey { NSApp.activate() }
            return banner
        }
        if !note.titleIsUserSet { requestModelTitle(for: note) }
        if background { NSSound(named: "Pop")?.play() }
        return nil
    }

    /// Writes a new note; replaceable so tests can make it fail.
    @ObservationIgnored lazy var writeNote: (Note) throws -> Void = { [store] in try store.save($0) }

    /// False when the note could not be saved; the banner says why.
    @discardableResult
    func insert(_ note: Note) -> Bool {
        do {
            try writeNote(note)
            // A filter that would hide the new note is cleared, so the
            // capture is visible where the user expects it: at the top.
            if !query.text.isEmpty || query.days != nil || !query.labels.isEmpty {
                query.text = ""
                query.days = nil
                query.labels = []
            }
            // Show Similar lists only related notes: back to the list (#166).
            similarTo = nil
            selection = note.id
            return true
        } catch {
            Log.store.error("new note not saved: \(error.localizedDescription, privacy: .private)")
            banner = "Could not save: \(error.localizedDescription)"
            return false
        }
    }

    // MARK: Editing

    /// Called on every keystroke, so it only records the text; the title
    /// is regenerated once typing pauses, when the draft is saved.
    func updateBody(_ id: UUID, to body: String) {
        // The listed note, if the store cannot be read just now: the typing
        // is kept either way.
        drafts.edit(id, body: body, fallback: notes.first { $0.id == id })
    }

    /// The note's highlighting setting. Not an edit: saved at once, and the
    /// note keeps its place in the list.
    func setSyntax(_ id: UUID, to choice: SyntaxChoice) {
        if drafts.amend(id, { $0.syntaxChoice = choice }) { return }
        guard var note = try? store.note(id: id), note.syntaxChoice != choice else { return }
        note.syntaxChoice = choice
        do { try store.save(note) } catch { banner = "Could not save: \(error.localizedDescription)" }
    }

    /// An empty title hands naming back to the generator.
    func rename(_ id: UUID, to title: String) {
        drafts.rename(id, to: title, fallback: notes.first { $0.id == id })
    }

    /// Saves a note's pending edits. The draft is dropped only once the
    /// write succeeds: on a failed write (disk full, say) it stays, so the
    /// next edit, selection change or quit tries again.
    func flush(_ id: UUID) {
        drafts.flush(id)
    }

    // MARK: Model titles

    /// Asks the on-device model for a better title. The rule-based one is
    /// already showing; this replaces it only if, when the answer arrives,
    /// the user has not named the note and its text is what was titled.
    func requestModelTitle(for note: Note) {
        // Image references are not text: a note of only images has nothing
        // for the model to read, whoever asks (capture or leaving the note).
        guard usesModelTitles, !note.titleIsUserSet,
              AttachmentReference.hasText(besidesImages: note.body),
              !note.hasCurrentModelTitle, !modelTitleRequests.contains(note.id)
        else { return }
        modelTitleRequests.insert(note.id)
        let body = note.body
        Task { [weak self] in
            guard let self else { return }
            let title = await self.modelTitler(body, ContentKind.detect(body))
            self.modelTitleRequests.remove(note.id)
            // No reply means no model title: the rule title stays and the
            // text is not marked as titled, so it is asked again later (#15).
            if let title { self.applyModelTitle(title, to: note.id, body: body) }
        }
    }

    /// Reads only the draft or the store, never the observed list: a note
    /// deleted or re-saved since the request must not be written back.
    private func applyModelTitle(_ title: String, to id: UUID, body: String) {
        // Turning the setting off also discards replies already on their way
        // (#16).
        guard usesModelTitles,
              var current = drafts.note(id: id),
              !current.titleIsUserSet, current.body == body
        else { return }
        current.title = title
        current.modelTitledHash = Note.contentHash(body)
        let named = current
        if drafts.amend(id, { $0 = named }) {
            return
        } else {
            // Not an edit: keep updatedAt so the note does not jump to the top.
            do { try store.save(current) } catch { banner = "Could not save: \(error.localizedDescription)" }
        }
    }

    /// Saves every pending draft; false if any write failed (the failed
    /// drafts are kept, see `flush`).
    @discardableResult
    func flushAll() -> Bool {
        drafts.flushAll()
    }

    /// Deletes notes in the store, all or none; replaceable so tests can
    /// make it fail.
    @ObservationIgnored lazy var deleteNotes: ([UUID], Bool) throws -> [UUID] = { [store] in
        try store.delete(ids: $0, removingOrphanedAttachments: $1)
    }

    /// Sets one label set on several notes in the store, all or none;
    /// replaceable so tests can make it fail.
    @ObservationIgnored lazy var writeLabels: (Set<UUID>, [UUID]) throws -> [UUID] = { [store] in
        try store.setLabels($0, onNotes: $1)
    }

    func delete(_ id: UUID) {
        delete([id])
    }

    /// Deletes the notes in one transaction (#336). The drafts and the
    /// selection go only once the rows are gone, so a failed delete leaves
    /// every note exactly as it was, unsaved edits included.
    func delete(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        // Other notes' unsaved edits may refer to these notes' images; the
        // store can only see saved bodies. Save them first, and if any will
        // not save, leave the images to the launch sweep's grace period.
        let othersSaved = drafts.draftIDs.filter { !ids.contains($0) }.allSatisfy { drafts.flush($0) }
        let deleted: [UUID]
        do {
            deleted = try deleteNotes(ids, othersSaved)
        } catch {
            Log.store.error("delete failed: \(error.localizedDescription, privacy: .private)")
            banner = ids.count == 1 ? "Could not delete: \(error.localizedDescription)"
                : "Could not delete the \(ids.count) notes, and none was deleted: \(error.localizedDescription)"
            return
        }
        for id in ids {
            drafts.discard(id)
            modelTitleRequests.remove(id)
        }
        listSelection.subtract(ids)
        // The question named a count: say so when fewer were there to
        // delete (one removed from another device meanwhile).
        if ids.count > 1, deleted.count < ids.count {
            banner = "Deleted \(deleted.count) of \(ids.count) notes: the rest were already gone."
        }
    }
}
