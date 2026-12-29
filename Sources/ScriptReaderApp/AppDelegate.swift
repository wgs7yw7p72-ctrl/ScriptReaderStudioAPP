import AppKit
import StudioUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: MainWindowController?
    private let appState = AppState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenus()
        let controller = MainWindowController(appState: appState)
        self.windowController = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        appState.selectedTab = .scriptReader
        for file in filenames { appState.scriptReaderVM.openDocument(URL(fileURLWithPath: file)) }
        sender.reply(toOpenOrPrint: .success)
    }

    func applicationWillTerminate(_ notification: Notification) { appState.scriptReaderVM.saveDrafts() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @objc private func saveProject() { appState.scriptReaderVM.saveProject() }
    @objc private func saveProjectAs() { appState.scriptReaderVM.saveProject(asNew: true) }

    @objc private func openSettings() {
        appState.isSettingsPresented = true
    }

    @objc private func showShortcuts() {
        appState.isShortcutsPresented = true
    }

    @objc private func toggleInspector() {
        appState.isInspectorVisible.toggle()
    }

    @objc private func openScriptFile() {
        appState.selectedTab = .scriptReader
        appState.scriptReaderVM.openScriptFile()
    }

    @objc private func switchToScriptReader() {
        appState.selectedTab = .scriptReader
    }

    @objc private func switchToVoiceChanger() {
        appState.selectedTab = .voiceChanger
    }

    private func setupMenus() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu

        appMenu.addItem(withTitle: "About Script Reader Studio", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit Script Reader Studio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // File Menu
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu

        let openItem = NSMenuItem(title: "Open Script…", action: #selector(openScriptFile), keyEquivalent: "o")
        openItem.target = self
        fileMenu.addItem(openItem)

        let save = fileMenu.addItem(withTitle: "Save Project", action: #selector(saveProject), keyEquivalent: "s")
        save.target = self
        let saveAs = fileMenu.addItem(withTitle: "Save Project As…", action: #selector(saveProjectAs), keyEquivalent: "S")
        saveAs.target = self

        // Edit Menu (enables Cmd+C/V/X/A/Z in SwiftUI TextEditor)
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        // View Menu
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        viewMenuItem.submenu = viewMenu

        let tab1 = NSMenuItem(title: "Script Reader", action: #selector(switchToScriptReader), keyEquivalent: "1")
        tab1.target = self
        viewMenu.addItem(tab1)

        let tab2 = NSMenuItem(title: "Voice Changer", action: #selector(switchToVoiceChanger), keyEquivalent: "2")
        tab2.target = self
        viewMenu.addItem(tab2)

        viewMenu.addItem(NSMenuItem.separator())
        let inspectorItem = NSMenuItem(title: "Toggle Inspector", action: #selector(toggleInspector), keyEquivalent: "i")
        inspectorItem.keyEquivalentModifierMask = [.command, .option]
        inspectorItem.target = self
        viewMenu.addItem(inspectorItem)

        // Help Menu
        let helpMenuItem = NSMenuItem()
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: "Help")
        helpMenuItem.submenu = helpMenu

        let shortcutsItem = NSMenuItem(title: "Keyboard Shortcuts", action: #selector(showShortcuts), keyEquivalent: "?")
        shortcutsItem.target = self
        helpMenu.addItem(shortcutsItem)

        NSApp.mainMenu = mainMenu
    }
}
