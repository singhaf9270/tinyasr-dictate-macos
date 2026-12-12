import Cocoa
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let state = AppState.shared
    private var mainWindow: NSWindow?
    private var statusItem: NSStatusItem!
    private var hudController: FloatingHUDController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        hudController = FloatingHUDController(state: state)
        setupMenuBar()

        state.onStatusChanged = { [weak self] in
            self?.refreshMenuBar()
        }
        state.onHUDUpdate = { [weak self] in
            self?.hudController.syncVisibility()
        }

        openMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openMainWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotkeyManager.shared.teardown()
        state.unloadModelFromRAM()
    }

    @objc func openMainWindow() {
        if mainWindow == nil {
            let contentView = MainWindowView(state: state)
            let hosting = NSHostingController(rootView: contentView)

            let win = NSWindow(contentViewController: hosting)
            win.title = "TinyASR Dictate"
            win.setContentSize(NSSize(width: 940, height: 660))
            win.minSize = NSSize(width: 860, height: 600)
            win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.center()
            self.mainWindow = win
        }

        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        state.refreshSystemStatus()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Open TinyASR Dictate", action: #selector(openMainWindow), keyEquivalent: ",")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit TinyASR Dictate", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        refreshMenuBar()
    }

    private func refreshMenuBar() {
        if let button = statusItem.button {
            let symbolName: String
            switch state.phase {
            case .recording: symbolName = "waveform.circle.fill"
            case .downloadingModel: symbolName = "arrow.down.circle.fill"
            case .loadingModel, .finalizing: symbolName = "ellipsis.circle"
            default: symbolName = "mic.fill"
            }
            button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "TinyASR Dictate")
            button.image?.isTemplate = true
        }

        let menu = NSMenu()

        let toggleTitle: String
        switch state.phase {
        case .recording:
            toggleTitle = state.t("توقف و تایپ متن", "Stop & Type") + " (\(state.hotkeyPreset.label))"
        case .downloadingModel:
            toggleTitle = state.t("در حال دانلود en-fa.tzf... (کلیک برای لغو)", "Downloading en-fa.tzf... (Click to cancel)")
        case .loadingModel, .finalizing:
            toggleTitle = state.t("در حال پردازش...", "Processing...")
        default:
            toggleTitle = state.t("شروع تایپ صوتی", "Start Voice Typing") + " (\(state.hotkeyPreset.label))"
        }
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleDictation), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        if state.phase == .recording {
            let cancelItem = NSMenuItem(title: state.t("لغو ضبط", "Cancel Recording"), action: #selector(menuCancelRecording), keyEquivalent: "")
            cancelItem.target = self
            menu.addItem(cancelItem)
        }

        menu.addItem(NSMenuItem.separator())

        // Language mode submenu (strictly within en-fa.tzf: FA+EN Auto / FA / EN)
        let langRoot = NSMenuItem(
            title: state.t("حالت زبان: ", "Language: ") + state.speechLanguageMode.title(state.uiLanguage),
            action: nil,
            keyEquivalent: ""
        )
        let langSub = NSMenu()
        for mode in SpeechLanguageMode.allCases {
            let item = NSMenuItem(title: mode.title(state.uiLanguage), action: #selector(menuSelectLangMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (mode == state.speechLanguageMode) ? .on : .off
            langSub.addItem(item)
        }
        langRoot.submenu = langSub
        menu.addItem(langRoot)

        let modelStatusStr = state.isModelBundleReadyOnDisk
            ? state.t("مدل: en-fa.tzf (دانلود شده • \(state.isModelLoadedInRAM ? "در رم" : "آماده"))", "Model: en-fa.tzf (Cached • \(state.isModelLoadedInRAM ? "In RAM" : "Idle"))")
            : state.t("مدل: en-fa.tzf (دانلود خودکار با اولین ضبط)", "Model: en-fa.tzf (Auto-download on record)")
        let modelItem = NSMenuItem(title: modelStatusStr, action: #selector(openEngineTab), keyEquivalent: "")
        modelItem.target = self
        menu.addItem(modelItem)

        let fileItem = NSMenuItem(title: state.t("تبدیل فایل صوتی...", "Transcribe Audio File..."), action: #selector(openAudioFileTab), keyEquivalent: "")
        fileItem.target = self
        menu.addItem(fileItem)

        menu.addItem(NSMenuItem.separator())

        let openItem = NSMenuItem(title: state.t("باز کردن داشبورد", "Open Dashboard"), action: #selector(openMainWindow), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: state.t("خروج کامل", "Quit"), action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func menuToggleDictation() { state.toggleDictation() }
    @objc private func menuCancelRecording() { state.cancelRecording() }
    @objc private func menuSelectLangMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = SpeechLanguageMode(rawValue: raw) {
            state.speechLanguageMode = mode
        }
    }
    @objc private func openEngineTab() {
        state.selectedTab = .engineModel
        openMainWindow()
    }
    @objc private func openAudioFileTab() {
        state.selectedTab = .transcribeFile
        openMainWindow()
    }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
