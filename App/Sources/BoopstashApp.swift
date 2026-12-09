import BoopstashCore
import SwiftUI

@main
struct BoopstashApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("keymapPreset") private var preset: KeymapPreset = .vsCode
    @AppStorage("linuxHabits") private var linuxHabits = false
    @AppStorage(PreviewSettings.shownKey) private var previewShown = false
    @AppStorage(PreviewSettings.sideBySideKey) private var previewSideBySide = true
    @AppStorage(EditorSettings.fontFamilyKey) private var fontFamily = ""
    @AppStorage(EditorSettings.fontSizeKey) private var fontSize = 13.0
    @AppStorage(EditorSettings.lightThemeKey) private var lightTheme = Theme.systemID
    @AppStorage(EditorSettings.darkThemeKey) private var darkTheme = Theme.systemID
    @AppStorage(EditorSettings.dragSelectsCellsKey) private var dragSelectsCells = false

    private var appearance: EditorAppearance {
        EditorAppearance(fontFamily: fontFamily, fontSize: fontSize, lightThemeID: lightTheme, darkThemeID: darkTheme)
    }

    private var keymap: Keymap {
        let file = KeybindingsFile.load()
        return Keymap(preset: preset, linuxHabits: linuxHabits, overrides: file.overrides, fileProblems: file.problems)
    }

    var body: some Scene {
        WindowGroup(id: MainWindowReopen.sceneID) {
            Group {
                if let model = delegate.model {
                    MainWindow(model: model, keymap: keymap, appearance: appearance)
                        .frame(minWidth: 720, minHeight: 420)
                    #if DEBUG
                        .modifier(DemoSettingsOpener(enabled: model.demoSync && UserDefaults.standard.bool(forKey: "BoopStashDemoSettings")))
                        .modifier(DemoWorkbenchOpener(model: model, enabled: model.demoSync && UserDefaults.standard.bool(forKey: "BoopStashDemoWorkbench")))
                    #endif
                } else {
                    ContentUnavailableView("BoopStash could not open its notes", systemImage: "exclamationmark.triangle",
                                           description: Text(delegate.openError ?? ""))
                }
            }
            .background(MainWindowMarker())
        }
        .commands {
            CommandGroup(after: .appSettings) {
                Button("Install Command Line Tool…") { CommandLineInstaller.run() }
            }
            MainWindowCommands(model: delegate.model)
            CommandGroup(before: .sidebar) {
                // ⇧⌘V belongs to Paste as Markdown, so the preview is ⌥⌘P.
                Toggle("Show Preview", isOn: $previewShown)
                    .keyboardShortcut("p", modifiers: [.command, .option])
                Toggle("Preview Beside the Editor", isOn: $previewSideBySide)
                Divider()
            }
            CommandGroup(after: .saveItem) {
                Button("Export All Notes…") {
                    if let model = delegate.model { ExportPanel.run(model: model) }
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                // The notes selected in the list (#336). No key-binding
                // preset uses ⌥⇧⌘E.
                Button("Export Selected Notes…") {
                    if let model = delegate.model { ExportPanel.run(model: model, only: model.selectedNotes) }
                }
                .keyboardShortcut("e", modifiers: [.command, .option, .shift])
                .disabled(delegate.model?.selectedNotes.isEmpty ?? true)
            }
            CommandGroup(after: .pasteboard) {
                Button("Paste as Markdown") {
                    NSApp.sendAction(#selector(BoopTextView.pasteAsMarkdown(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("v", modifiers: [.command, .option, .shift])
                // A SwiftUI command is not validated through the responder
                // chain, so it follows the editor's focus explicitly (#25).
                .disabled(!(delegate.model?.editorHasFocus ?? false))
                // The text Vision read in the selected image (#243); also
                // on the image's context menu.
                Button("Copy Text from Image") {
                    NSApp.sendAction(#selector(BoopTextView.copyTextFromImage(_:)), to: nil, from: nil)
                }
                .disabled(!(delegate.model?.canCopyImageText ?? false))
                Button("Insert Text Below") {
                    NSApp.sendAction(#selector(BoopTextView.insertImageTextBelow(_:)), to: nil, from: nil)
                }
                .disabled(!(delegate.model?.canCopyImageText ?? false))
                // Find and replace in the note (ADR 0003). The keys (⌘F,
                // ⌥⌘F, ⌘G, ⇧⌘G, ⌘E) come from the key-binding preset and
                // reach the editor before the menu, so the menu shows none.
                Menu("Find") {
                    Button("Find…") { NSApp.sendAction(#selector(BoopTextView.showFind(_:)), to: nil, from: nil) }
                    Button("Find and Replace…") { NSApp.sendAction(#selector(BoopTextView.showFindAndReplace(_:)), to: nil, from: nil) }
                    Divider()
                    Button("Find Next") { NSApp.sendAction(#selector(BoopTextView.findNextMatch(_:)), to: nil, from: nil) }
                    Button("Find Previous") { NSApp.sendAction(#selector(BoopTextView.findPreviousMatch(_:)), to: nil, from: nil) }
                    Button("Use Selection for Find") { NSApp.sendAction(#selector(BoopTextView.useSelectionForFind(_:)), to: nil, from: nil) }
                }
                .disabled(!(delegate.model?.editorHasFocus ?? false))
            }
            ScriptCommands(model: delegate.model)
            NoteCommands(model: delegate.model)
            CommandGroup(after: .textEditing) {
                // Shortcuts come from the key-binding preset (⇧⌥F in VS Code,
                // ⌥⌘L in JetBrains), so the menu shows none of its own.
                Button("Format Document") {
                    NSApp.sendAction(#selector(BoopTextView.formatDocument(_:)), to: nil, from: nil)
                }
                .disabled(!(delegate.model?.canFormatDocument ?? false))
                Button("Format JSON, Sorting Keys") {
                    NSApp.sendAction(#selector(BoopTextView.formatJSONSortingKeys(_:)), to: nil, from: nil)
                }
                .disabled(!(delegate.model?.canSortJSONKeys ?? false))
                // Tables to Markdown and terminal leftovers removed (#244);
                // also in the script picker. ⌃⌘V in every preset.
                Button(BuiltInCommand.cleanUpPastedText.name) {
                    NSApp.sendAction(#selector(BoopTextView.cleanUpPastedText(_:)), to: nil, from: nil)
                }
                .disabled(!(delegate.model?.editorHasFocus ?? false))
                // Cells, rows and columns of a table in the note's source,
                // selected a range a cell and copied as cells (ADR 0003).
                // ⌃⌥C, ⌃⌥R, ⌃⌥L and ⌃⌥T in every key-binding preset.
                Menu("Table") {
                    Button("Select Cell") { NSApp.sendAction(#selector(BoopTextView.selectTableCell(_:)), to: nil, from: nil) }
                    Button("Select Row") { NSApp.sendAction(#selector(BoopTextView.selectTableRow(_:)), to: nil, from: nil) }
                    Button("Select Column") { NSApp.sendAction(#selector(BoopTextView.selectTableColumn(_:)), to: nil, from: nil) }
                    Button("Select Table") { NSApp.sendAction(#selector(BoopTextView.selectTable(_:)), to: nil, from: nil) }
                    Divider()
                    Toggle("Drag Selects Cells", isOn: $dragSelectsCells)
                }
                .disabled(!(delegate.model?.editorHasFocus ?? false))
                Divider()
                // Folding (#155); shortcuts from the key-binding preset
                // (⌥⌘[ and ⌥⌘] in VS Code and Emacs, with ⇧ for Fold All
                // and Unfold All; ⌘- and ⌘= in JetBrains, with ⇧ for Fold
                // All and Unfold All).
                Menu("Folding") {
                    Button("Fold") { NSApp.sendAction(#selector(BoopTextView.fold(_:)), to: nil, from: nil) }
                    Button("Unfold") { NSApp.sendAction(#selector(BoopTextView.unfold(_:)), to: nil, from: nil) }
                    Button("Fold All") { NSApp.sendAction(#selector(BoopTextView.foldAll(_:)), to: nil, from: nil) }
                    Button("Unfold All") { NSApp.sendAction(#selector(BoopTextView.unfoldAll(_:)), to: nil, from: nil) }
                }
                .disabled(!(delegate.model?.editorHasFocus ?? false))
            }
            // One entry: a commands block takes at most ten on the SDK CI
            // builds with.
            Group {
                HelpCommands()
                WhatsNewCommands()
            }
            // A local note for bug reports (#185); nothing is sent anywhere.
            CommandGroup(after: .help) {
                Divider()
                Button("Report a Problem…") {
                    if let model = delegate.model { ProblemReportSheet.run(model: model) }
                }
                .disabled(delegate.model == nil)
                Button("Copy as GitHub Issue") { delegate.model?.copySelectionAsGitHubIssue() }
                    .disabled(delegate.model?.selection == nil)
            }
        }

        // Help ▸ BoopStash Help (#254): the README, from the bundle.
        Window(HelpWindow.title, id: HelpWindow.windowID) {
            HelpView(appearance: appearance)
                .frame(minWidth: 480, idealWidth: 680, minHeight: 320, idealHeight: 720)
        }
        .windowResizability(.contentMinSize)
        // Opened only when asked for, never back by itself at launch.
        .restorationBehavior(.disabled)

        // Help ▸ What's New (#253): every version's notes, from the bundle.
        Window("What's New", id: WhatsNew.windowID) {
            WhatsNewWindow(model: delegate.model)
        }
        .windowResizability(.contentMinSize)
        // Opened only when asked for, never back by itself at launch.
        .restorationBehavior(.disabled)

        Settings {
            SettingsView(model: delegate.model, preset: $preset, linuxHabits: $linuxHabits)
        }
    }
}

/// File ▸ New Note and New Note from Clipboard, and Window ▸ BoopStash (⌘0).
/// The File items replace SwiftUI's New Window, so without the Window item
/// a closed main window could not be brought back from the menus. No
/// key-binding preset uses ⌘0.
struct MainWindowCommands: Commands {
    let model: AppModel?
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            // With the window closed the new note would not be seen.
            Button("New Note") {
                showMainWindow()
                model?.newNote()
            }
            .keyboardShortcut("n")
            Button("New Note from Clipboard") {
                showMainWindow()
                model?.captureClipboard()
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
        }
        // Above the window list, which is empty once the window is closed.
        CommandGroup(after: .windowSize) {
            Divider()
            Button("BoopStash") { showMainWindow() }
                .keyboardShortcut("0")
        }
    }

    private func showMainWindow() {
        if let window = MainWindowRegistry.front(among: NSApp.orderedWindows) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: MainWindowReopen.sceneID)
        }
    }
}

/// The windows showing the main scene, noted as each appears, so that
/// Window ▸ BoopStash does not depend on how SwiftUI names its windows.
@MainActor
enum MainWindowRegistry {
    private static let windows = NSHashTable<NSWindow>.weakObjects()

    static func add(_ window: NSWindow) { windows.add(window) }
    static func contains(_ window: NSWindow) -> Bool { windows.contains(window) }

    /// The main window in front, of `windows` in front-to-back order: one on
    /// screen before one in the Dock, nil when none is left
    /// (`MainWindowReopen`).
    static func front(among windows: [NSWindow]) -> NSWindow? {
        let candidates = windows.map {
            MainWindowReopen.Candidate(isMain: contains($0), isVisible: $0.isVisible, isMiniaturized: $0.isMiniaturized)
        }
        if case .front(let index) = MainWindowReopen.action(for: candidates) { return windows[index] }
        return nil
    }

    /// Whether `window` is the one to show what was asked of the model all
    /// main windows share (a sheet, a question): the main window in front.
    /// True too when that cannot be told (the view is in no window yet, or
    /// in one that is not a main window), so a request is always shown.
    static func shows(_ window: NSWindow?, among windows: [NSWindow]) -> Bool {
        guard let window, contains(window), let front = front(among: windows) else { return true }
        return front === window
    }
}

/// Sits behind the main scene's content and reports the window it lands in.
struct MainWindowMarker: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { MainWindowRegistry.add(window) }
        }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel?
    let openError: String?

    override init() {
        // As the test host the app shares the installed app's container;
        // tests make their own stores, so the real one is left alone.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            model = nil
            openError = nil
            super.init()
            return
        }
        do {
            model = try AppModel.live()
            openError = nil
        } catch {
            model = nil
            openError = error.localizedDescription
        }
        super.init()
    }

    private var hotKey: GlobalHotKey?
    private var reportedHotKeyFailure = false
    private var services: ServicesProvider?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Screenshots (#69): a window of 1440 × 900 points, which is the App
        // Store's 2880 × 1800 on a Retina display, centred on the sharpest
        // screen: beside an external display that is not Retina, the window
        // may open there and the shot would be half the size.
        if UserDefaults.standard.bool(forKey: "BoopStashDemo") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
                let size = NSSize(width: 1440, height: 900)
                guard let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor })?.visibleFrame else {
                    window.setFrame(NSRect(origin: .zero, size: size), display: true)
                    window.center()
                    return
                }
                window.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2, width: size.width, height: size.height), display: true)
            }
        }
        #endif
        guard let model else { return }
        let provider = ServicesProvider(model: model)
        services = provider
        NSApp.servicesProvider = provider
        NSUpdateDynamicServices()
        updateHotKey()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHotKey() }
        }
    }

    static let hotKeyKey = "globalCaptureShortcut"

    /// Settings ▸ "⌃⌥⌘V saves the clipboard from any app", on by default.
    private func updateHotKey() {
        let enabled = UserDefaults.standard.object(forKey: Self.hotKeyKey) as? Bool ?? true
        if enabled, hotKey == nil, let model {
            hotKey = GlobalHotKey.captureClipboard { model.captureClipboard(origin: .hotKey) }
            // Left nil on failure, so the next settings change tries again.
            if hotKey == nil, !reportedHotKeyFailure {
                reportedHotKeyFailure = true
                model.banner = "⌃⌥⌘V is taken by another app. Capture with ⌥⌘N or Services ▸ Save to BoopStash instead."
            }
        } else if !enabled, let hotKey {
            hotKey.unregister()
            self.hotKey = nil
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.flushAll()
    }
}

struct MainWindow: View {
    @Bindable var model: AppModel
    /// This window's script picker; every window has its own.
    @State private var scriptPicker: PickerTarget?
    /// What's New, once after an update (#253).
    @State private var whatsNew: WhatsNewItem?
    /// The window this view is in, which its sheets hang on.
    @State private var host = HostWindowReader.Host()
    /// ⌘⌫ with the list in focus deletes the selection (#336).
    @State private var deleteKey = NoteListDeleteKey()
    /// Whether this window shows the model's labels sheet and its delete
    /// question. Every main window is on the one model, so each of the two
    /// is shown by one window: the one in front when it was asked for.
    @State private var showsLabelsSheet = false
    @State private var asksDelete = false
    @State private var asksRemoveLabels = false
    let keymap: Keymap
    let appearance: EditorAppearance

    var body: some View {
        NavigationSplitView {
            NoteList(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280)
        } detail: {
            if let id = model.selection, let note = model.note(id: id) {
                NoteDetail(model: model, note: note, keymap: keymap, appearance: appearance)
                    .id(id)
            } else if model.selectedNotes.count > 1 {
                SelectedNotesPane(model: model, noteIDs: model.selectedNotes)
            } else {
                ContentUnavailableView("No note selected", systemImage: "note.text")
            }
        }
        // Several notes at once (#336): their labels sheet, and the question
        // before more than one note is deleted. Both are asked of the model,
        // which every main window shares; only one window shows each.
        .sheet(item: Binding(get: { showsLabelsSheet ? model.labelsSheet : nil }, set: { model.labelsSheet = $0 })) { request in
            SeveralNotesLabelsSheet(model: model, request: request)
        }
        .confirmationDialog(model.deleteQuestion.map { "Delete \($0.count) notes?" } ?? "",
                            isPresented: Binding(get: { asksDelete && model.deleteQuestion != nil },
                                                 set: { if !$0 { model.deleteQuestion = nil } })) {
            Button("Delete", role: .destructive) { model.confirmDelete() }
            Button("Cancel", role: .cancel) { model.deleteQuestion = nil }
        } message: {
            Text("This cannot be undone. With iCloud sync on, the notes are deleted on your other devices too.")
        }
        .onChange(of: model.labelsSheet, initial: true) { _, request in
            showsLabelsSheet = request != nil && MainWindowRegistry.shows(host.window, among: NSApp.orderedWindows)
        }
        .onChange(of: model.deleteQuestion, initial: true) { _, ids in
            asksDelete = ids != nil && MainWindowRegistry.shows(host.window, among: NSApp.orderedWindows)
        }
        // Note ▸ Remove All Labels for two or more notes that carry some
        // (#337): asked of the model as the delete is, and by one window.
        .confirmationDialog(model.removeLabelsQuestion.map { "Remove all labels from \($0.count) notes?" } ?? "",
                            isPresented: Binding(get: { asksRemoveLabels && model.removeLabelsQuestion != nil },
                                                 set: { if !$0 { model.removeLabelsQuestion = nil } })) {
            Button("Remove", role: .destructive) { model.confirmRemoveAllLabels() }
            Button("Cancel", role: .cancel) { model.removeLabelsQuestion = nil }
        } message: {
            Text("This cannot be undone. The labels themselves stay, for other notes.")
        }
        .onChange(of: model.removeLabelsQuestion, initial: true) { _, ids in
            asksRemoveLabels = ids != nil && MainWindowRegistry.shows(host.window, among: NSApp.orderedWindows)
        }
        .onChange(of: model.selection) { old, _ in
            guard let old else { return }
            model.flush(old)
            if let note = model.note(id: old) { model.requestModelTitle(for: note) }
        }
        .sheet(item: $scriptPicker) { target in
            ScriptPicker(model: model, target: target)
        }
        .focusedSceneValue(\.scriptPicker, $scriptPicker)
        // Dismissing it is what records the version as seen.
        .sheet(item: $whatsNew, onDismiss: { model.whatsNew?.dismissed() }) { item in
            WhatsNewSheet(model: model, releases: item.releases)
        }
        .background(HostWindowReader(host: host))
        .onAppear {
            deleteKey.install(window: { [host] in host.window }) {
                let targets = model.selectedNotes
                guard !targets.isEmpty else { return false }
                model.requestDelete(targets)
                return true
            }
        }
        .onDisappear { deleteKey.remove() }
        .task {
            // Once the window is up, and after anything launch itself put
            // over it; if something is in the way the notes wait for the
            // next launch.
            try? await Task.sleep(for: .milliseconds(800))
            // This window, not any main window: the sheet hangs on it.
            let free = scriptPicker == nil && WhatsNew.canPresent(over: host.window)
            let releases = model.whatsNew?.take(canPresent: free) ?? []
            if !releases.isEmpty { whatsNew = WhatsNewItem(releases: releases) }
        }
        .safeAreaInset(edge: .bottom) {
            if let banner = model.banner {
                HStack {
                    Text(banner)
                    Spacer()
                    Button("Dismiss") { model.banner = nil }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(.bar)
                .task(id: banner) {
                    try? await Task.sleep(for: .seconds(6))
                    if model.banner == banner { model.banner = nil }
                }
            }
        }
    }
}

#if DEBUG
/// Screenshots (#69): opens the script workbench on the demo note, with the
/// demo script run so its diff shows, in a window of the main window's size
/// and place.
private struct DemoWorkbenchOpener: ViewModifier {
    let model: AppModel
    let enabled: Bool

    func body(content: Content) -> some View {
        content.task {
            guard enabled else { return }
            try? await Task.sleep(for: .seconds(3))
            guard let main = NSApp.windows.first(where: { $0.frame.width == 1440 && $0.frame.height == 900 }),
                  let editor = main.contentView.flatMap(Self.editor(in:))
            else { return }
            model.workbenchDraft = DemoNotes.workbenchScript
            model.openWorkbench(in: editor)
            guard let session = editor.workbench else { return }
            session.name = DemoNotes.workbenchScriptName
            await session.run()
            session.window?.setFrame(main.frame, display: true)
        }
    }

    private static func editor(in view: NSView) -> BoopTextView? {
        if let editor = view as? BoopTextView { return editor }
        for child in view.subviews {
            if let editor = editor(in: child) { return editor }
        }
        return nil
    }
}

/// Screenshots (#69): opens Settings over the demo window, once it has its
/// size.
private struct DemoSettingsOpener: ViewModifier {
    let enabled: Bool
    @Environment(\.openSettings) private var openSettings

    func body(content: Content) -> some View {
        content.task {
            guard enabled else { return }
            try? await Task.sleep(for: .seconds(3))
            openSettings()
            // Tall enough to show every section, centred on the main window.
            try? await Task.sleep(for: .seconds(1))
            guard let settings = NSApp.windows.first(where: { ["General", "Editor", "Keyboard", "Labels"].contains($0.title) }),
                  let main = NSApp.windows.first(where: { $0.frame.width == 1440 && $0.frame.height == 900 })
            else { return }
            let size = NSSize(width: 560, height: 820)
            settings.setFrame(NSRect(x: main.frame.midX - size.width / 2, y: main.frame.midY - size.height / 2, width: size.width, height: size.height), display: true)
        }
    }
}
#endif
