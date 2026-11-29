import AppKit
import BoopstashCore
import SwiftUI

/// Help ▸ BoopStash Help (#254): one window showing the bundled README.
enum HelpWindow {
    static let windowID = "help"
    static let title = "BoopStash Help"
}

/// Help ▸ BoopStash Help, in place of the system's item, which would look
/// for a help book the app does not have.
struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            // A single-window scene: chosen again, it comes forward.
            Button(HelpWindow.title) { openWindow(id: HelpWindow.windowID) }
                .keyboardShortcut("?", modifiers: .command)
            // The releases page in the browser: the app itself asks the
            // network nothing (ADR 0001). The store updates its own copies.
            if LiveDiagnostics.distribution.findsUpdatesOnGitHub {
                Button("Check for Updates…") { NSWorkspace.shared.open(HelpPage.releasesURL) }
            }
        }
    }
}
