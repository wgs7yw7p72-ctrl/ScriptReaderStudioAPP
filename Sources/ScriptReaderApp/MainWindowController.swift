import AppKit
import SwiftUI
import StudioUI

@MainActor
final class MainWindowController: NSWindowController {
    init(appState: AppState) {
        let hostingController = NSHostingController(rootView: RootStudioView(appState: appState))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Script Reader Studio"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.contentViewController = hostingController
        window.setFrameAutosaveName("ScriptReaderStudioMainWindow")
        window.center()

        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
