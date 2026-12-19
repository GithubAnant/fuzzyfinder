import AppKit
import FuzzyFinderCore
import SwiftUI

@MainActor
final class AppCoordinator: NSObject, NSApplicationDelegate {
    let sharedIndex = FileIndex()
    let mainViewModel: SearchViewModel
    let hotKeyManager = GlobalHotKeyManager()
    lazy var quickPanelController = QuickPanelController(fileIndex: sharedIndex) { [weak self] path in
        self?.openMainWindow(at: path)
    }

    override init() {
        self.mainViewModel = SearchViewModel(fileIndex: sharedIndex)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let settings = AppSettings.shared
        registerHotKey(settings.hotKeyPreset)
        settings.onHotKeyChanged = { [weak self] preset in
            self?.registerHotKey(preset)
        }
        applyLaunchArguments()
    }

    /// Handles folders/files handed to FuzzyFinder via NSFileViewer ("Reveal in Finder") or Dock drops.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let first = urls.first else { return }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir), isDir.boolValue {
            openMainWindow(at: first.path)
        } else {
            openMainWindow(at: first.deletingLastPathComponent().path)
            mainViewModel.select(id: first.path)
        }
    }

    func toggleQuickPanel() {
        quickPanelController.toggle(rootPath: mainViewModel.query.rootPath)
    }

    func openMainWindow(at path: String? = nil) {
        if let path {
            mainViewModel.navigateTo(path: path)
        }
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { !($0 is NSPanel) && $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func registerHotKey(_ preset: HotKeyPreset) {
        hotKeyManager.register(preset: preset) { [weak self] in
            self?.toggleQuickPanel()
        }
    }

    private func applyLaunchArguments() {
        let env = ProcessInfo.processInfo.environment
        if let root = env["FUZZYFINDER_OPEN_PATH"], !root.isEmpty {
            mainViewModel.navigateTo(path: root, pushHistory: false, clearPattern: true)
        }
        if let modeStr = env["FUZZYFINDER_VIEW_MODE"], let mode = FinderViewMode(rawValue: modeStr) {
            AppSettings.shared.viewMode = mode
        }
        if let query = env["FUZZYFINDER_INITIAL_QUERY"], !query.isEmpty {
            mainViewModel.query.pattern = query
            mainViewModel.scheduleSearch(debounceMs: 0)
        }
        if env["FUZZYFINDER_SHOW_INSPECTOR"] == "1" {
            mainViewModel.showInspector = true
        }
        if env["FUZZYFINDER_OPEN_QUICK_PANEL"] == "1" {
            let panelRoot = env["FUZZYFINDER_OPEN_PATH"]
            let panelQuery = env["FUZZYFINDER_INITIAL_QUERY"]
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                self.quickPanelController.show(rootPath: panelRoot, initialQuery: panelQuery)
            }
        }
    }
}

@main
struct FuzzyFinderApp: App {
    @NSApplicationDelegateAdaptor(AppCoordinator.self) private var coordinator

    var body: some Scene {
        WindowGroup("FuzzyFinder", id: "main") {
            BrowserWindowView(viewModel: coordinator.mainViewModel)
        }
        .windowToolbarStyle(.unified)
        .commands {
            appCommands
        }

        Settings {
            SettingsView()
        }

        MenuBarExtra("FuzzyFinder", systemImage: "magnifyingglass") {
            Button("Quick Search (\(AppSettings.shared.hotKeyPreset.displayLabel))") {
                coordinator.toggleQuickPanel()
            }
            Button("Open FuzzyFinder Window") {
                coordinator.openMainWindow()
            }
            Divider()
            Button("Refresh Index") {
                coordinator.mainViewModel.refreshIndex()
            }
            Divider()
            Button("Quit FuzzyFinder") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }

    @CommandsBuilder
    private var appCommands: some Commands {
        CommandGroup(after: .newItem) {
            Button("Quick Search Panel") {
                coordinator.toggleQuickPanel()
            }
            .keyboardShortcut("k", modifiers: .command)

            Button("New Folder…") {
                NotificationCenter.default.post(name: .triggerNewFolder, object: nil)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])

            Divider()

            Button("Open Selected") {
                coordinator.mainViewModel.enterSelectedOrOpen()
            }
            .keyboardShortcut("o", modifiers: .command)

            Button("Quick Look") {
                coordinator.mainViewModel.quickLookSelected()
            }
            .keyboardShortcut("y", modifiers: .command)

            Button("Rename…") {
                NotificationCenter.default.post(name: .triggerRename, object: nil)
            }
            .keyboardShortcut(.return, modifiers: .shift)

            Button("Duplicate") {
                coordinator.mainViewModel.duplicateSelected()
            }
            .keyboardShortcut("d", modifiers: .command)

            Button("Copy Pathname") {
                coordinator.mainViewModel.copySelectedPath()
            }
            .keyboardShortcut("c", modifiers: [.command, .option])

            Button("Move to Trash") {
                coordinator.mainViewModel.trashSelected()
            }
            .keyboardShortcut(.delete, modifiers: .command)
        }

        CommandMenu("View") {
            Button("as Icons") { AppSettings.shared.viewMode = .icons }
                .keyboardShortcut("1", modifiers: .command)

            Button("as List") { AppSettings.shared.viewMode = .list }
                .keyboardShortcut("2", modifiers: .command)

            Button("as Columns") { AppSettings.shared.viewMode = .columns }
                .keyboardShortcut("3", modifiers: .command)

            Divider()

            Button("Show / Hide Hidden Files") {
                coordinator.mainViewModel.query.includeHidden.toggle()
                coordinator.mainViewModel.scheduleSearch(debounceMs: 0)
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])

            Button("Show / Hide Preview Inspector") {
                coordinator.mainViewModel.showInspector.toggle()
            }
            .keyboardShortcut("p", modifiers: [.command, .option])

            Button("Show / Hide fd Filters") {
                coordinator.mainViewModel.showFilters.toggle()
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
        }

        CommandMenu("Go") {
            Button("Focus Search") {
                NotificationCenter.default.post(name: .focusSearchField, object: nil)
            }
            .keyboardShortcut("f", modifiers: .command)

            Divider()

            Button("Back") { coordinator.mainViewModel.goBack() }
                .keyboardShortcut("[", modifiers: .command)

            Button("Forward") { coordinator.mainViewModel.goForward() }
                .keyboardShortcut("]", modifiers: .command)

            Button("Enclosing Folder") { coordinator.mainViewModel.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)

            Divider()

            Button("Home") { coordinator.mainViewModel.navigateTo(path: NSHomeDirectory()) }
                .keyboardShortcut("h", modifiers: [.command, .shift])

            Button("Desktop") { coordinator.mainViewModel.navigateTo(path: "\(NSHomeDirectory())/Desktop") }
                .keyboardShortcut("d", modifiers: [.command, .shift])

            Button("Documents") { coordinator.mainViewModel.navigateTo(path: "\(NSHomeDirectory())/Documents") }
                .keyboardShortcut("o", modifiers: [.command, .shift])

            Button("Downloads") { coordinator.mainViewModel.navigateTo(path: "\(NSHomeDirectory())/Downloads") }
                .keyboardShortcut("l", modifiers: [.command, .option])

            Button("Applications") { coordinator.mainViewModel.navigateTo(path: "/Applications") }
                .keyboardShortcut("a", modifiers: [.command, .shift])

            Divider()

            Button("Refresh Index") { coordinator.mainViewModel.refreshIndex() }
                .keyboardShortcut("r", modifiers: .command)
        }
    }
}
