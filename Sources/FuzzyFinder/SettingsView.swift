import AppKit
import FuzzyFinderCore
import SwiftUI

/// Presents FuzzyFinder's Settings window reliably even when running as an `.accessory`
/// background app with both Dock and Menu Bar icons hidden.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let updater: AppUpdater

    init(updater: AppUpdater) {
        self.updater = updater
        super.init()
    }

    func show() {
        let target = makeOrReuseWindow()
        target.center()
        NSApp.activate(ignoringOtherApps: true)
        target.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }

    private func makeOrReuseWindow() -> NSWindow {
        if let window { return window }
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 510, height: 430),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "FuzzyFinder Settings"
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.contentView = NSHostingView(rootView: SettingsView(updater: updater))
        self.window = newWindow
        return newWindow
    }
}

struct SettingsView: View {
    @Bindable var settings = AppSettings.shared
    @Bindable var updater: AppUpdater
    @State private var isDefaultFileViewer = NSFileViewerManager.isFuzzyFinderDefault()
    @State private var fileViewerMessage: String?
    @State private var loginStatusText = LoginItemManager.statusDescription
    @State private var fdVersion = "Checking…"

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gear") }

            finderReplacementTab
                .tabItem { Label("Finder Substitute", systemImage: "folder.badge.gearshape") }

            aboutTab
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 510, height: 430)
        .task {
            fdVersion = await FDRunner().version() ?? "fd not found"
            loginStatusText = LoginItemManager.statusDescription
        }
    }

    private var generalTab: some View {
        Form {
            Section("Background Presence & Startup") {
                Toggle("Show in Dock", isOn: $settings.showInDock)
                Toggle("Show in Menu Bar", isOn: $settings.showInMenuBar)
                Text("When both are off, FuzzyFinder runs silently in the background like Raycast. Open Settings anytime from the \(settings.hotKeyPreset.displayLabel) Quick Panel (⌘,).")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Open FuzzyFinder automatically at login", isOn: $settings.launchAtLogin)
                    .onChange(of: settings.launchAtLogin) { _, _ in
                        loginStatusText = LoginItemManager.statusDescription
                    }

                Text(loginStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("Quick Search Hotkey", selection: $settings.hotKeyPreset) {
                    ForEach(HotKeyPreset.allCases) { preset in
                        Text(preset.displayLabel).tag(preset)
                    }
                }
            }

            HStack {
                TextField("Default Search Root", text: $settings.defaultRootPath)
                Button("Choose…") {
                    chooseDefaultRoot()
                }
            }

            Section("Default fd Options") {
                Toggle("Include hidden files (--hidden / -H)", isOn: $settings.defaultIncludeHidden)
                Toggle("Ignore .gitignore & .fdignore (--no-ignore / -I)", isOn: $settings.defaultNoIgnore)
                Toggle("Match full path (--full-path / -p)", isOn: $settings.defaultFullPath)
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var finderReplacementTab: some View {
        Form {
            Section("System Default File Viewer (NSFileViewer)") {
                Toggle("Use FuzzyFinder for \"Reveal in Finder\" requests", isOn: $isDefaultFileViewer)
                    .onChange(of: isDefaultFileViewer) { _, enabled in
                        let ok = NSFileViewerManager.setAsDefaultFileViewer(enabled)
                        fileViewerMessage = ok
                            ? (enabled
                                ? "Registered com.akshat2474.FuzzyFinder as NSFileViewer. Apps relaunched after this change will open folders in FuzzyFinder."
                                : "Restored default macOS Finder.")
                            : "Could not update NSFileViewer global preference."
                    }

                if let msg = fileViewerMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("macOS Privacy & Permissions (TCC)") {
                Text("Grant Full Disk Access if you want FuzzyFinder to search protected folders (Desktop, Documents, Downloads, Library) without repeated prompts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Open Privacy & Security Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var aboutTab: some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        return VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage ?? MenuBarIconRenderer.makeMenuBarIcon())
                .resizable()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text("FuzzyFinder v\(version)")
                .font(.title2.bold())
            Text("Native macOS Finder substitute powered by sharkdp/fd")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Engine: \(fdVersion)")
                .font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.12), in: Capsule())

            Divider()
                .frame(maxWidth: 320)
                .padding(.vertical, 4)

            Toggle("Automatically check for updates (Sparkle)", isOn: $updater.automaticallyChecksForUpdates)
                .toggleStyle(.checkbox)

            Button("Check for Updates…") {
                updater.checkForUpdates()
            }
            .buttonStyle(.borderedProminent)
            .disabled(!updater.canCheckForUpdates)

            Text("Bundles sharkdp/fd (MIT / Apache-2.0) and Sparkle (MIT). See THIRD_PARTY_NOTICES.md.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func chooseDefaultRoot() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            settings.defaultRootPath = url.path
        }
    }
}
