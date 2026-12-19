import AppKit
import FuzzyFinderCore
import SwiftUI

/// Presents FuzzyFinder's first-launch welcome and setup guide in a clean native window.
@MainActor
public final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let onTryQuickSearch: () -> Void
    private let onComplete: () -> Void

    public init(
        onTryQuickSearch: @escaping () -> Void,
        onComplete: @escaping () -> Void
    ) {
        self.onTryQuickSearch = onTryQuickSearch
        self.onComplete = onComplete
        super.init()
    }

    public func show(initialStep: OnboardingStep = .welcome) {
        let targetWindow = makeOrReuseWindow(initialStep: initialStep)
        targetWindow.center()
        NSApp.activate(ignoringOtherApps: true)
        targetWindow.makeKeyAndOrderFront(nil)
    }

    public func close(markCompleted: Bool) {
        if markCompleted {
            AppSettings.shared.hasCompletedOnboarding = true
        }
        window?.orderOut(nil)
        window = nil
    }

    public func windowWillClose(_ notification: Notification) {
        AppSettings.shared.hasCompletedOnboarding = true
        window = nil
    }

    private func makeOrReuseWindow(initialStep: OnboardingStep) -> NSWindow {
        if let window { return window }

        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 540),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newWindow.titleVisibility = .hidden
        newWindow.titlebarAppearsTransparent = true
        newWindow.isMovableByWindowBackground = true
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self

        let rootView = OnboardingView(
            initialStep: initialStep,
            onTryQuickSearch: onTryQuickSearch,
            onFinish: { [weak self] in
                self?.close(markCompleted: true)
                self?.onComplete()
            },
            onSkip: { [weak self] in
                self?.close(markCompleted: true)
            }
        )
        newWindow.contentView = NSHostingView(rootView: rootView)
        self.window = newWindow
        return newWindow
    }
}

private struct OnboardingView: View {
    @State private var step: OnboardingStep
    @Bindable var settings = AppSettings.shared
    @State private var isDefaultViewer = NSFileViewerManager.isFuzzyFinderDefault()
    @State private var triedQuickSearch = false

    let onTryQuickSearch: () -> Void
    let onFinish: () -> Void
    let onSkip: () -> Void

    init(
        initialStep: OnboardingStep,
        onTryQuickSearch: @escaping () -> Void,
        onFinish: @escaping () -> Void,
        onSkip: @escaping () -> Void
    ) {
        self._step = State(initialValue: initialStep)
        self.onTryQuickSearch = onTryQuickSearch
        self.onFinish = onFinish
        self.onSkip = onSkip
    }

    var body: some View {
        VStack(spacing: 0) {
            stepHeader
                .padding(.top, 28)
                .padding(.horizontal, 28)
                .padding(.bottom, 16)

            Divider()

            stepBody
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, 28)
                .padding(.vertical, 20)

            Divider()

            footerControls
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
        }
        .frame(width: 580, height: 540)
        .background(.regularMaterial)
    }

    private var stepHeader: some View {
        HStack(spacing: 14) {
            Image(nsImage: appDisplayIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(step.title)
                    .font(.system(size: 20, weight: .semibold))
                Text("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count) · \(step.badgeLabel)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            stepIndicators
        }
    }

    private var stepIndicators: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingStep.allCases) { item in
                Capsule()
                    .fill(item == step ? Color.accentColor : Color.secondary.opacity(0.28))
                    .frame(width: item == step ? 22 : 7, height: 7)
                    .animation(.easeInOut(duration: 0.18), value: step)
            }
        }
    }

    @ViewBuilder
    private var stepBody: some View {
        switch step {
        case .welcome:
            welcomeStep
        case .setup:
            setupStep
        case .ready:
            readyStep
        }
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("A native macOS Finder substitute powered by bundled sharkdp/fd and a sub-2ms fuzzy search engine.")
                .font(.system(size: 13.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                featureRow(
                    symbol: "magnifyingglass",
                    title: "Instant Quick Search (\(settings.hotKeyPreset.displayLabel))",
                    detail: "Search apps and files from anywhere in a lightweight floating panel — no Accessibility permission required."
                )
                featureRow(
                    symbol: "macwindow",
                    title: "Icons, List & Miller Columns",
                    detail: "Switch views with ⌘1, ⌘2, and ⌘3, preview anything with Space, and drill into folders right from the keyboard."
                )
                featureRow(
                    symbol: "bolt.fill",
                    title: "100% sharkdp/fd Parity",
                    detail: "Respects .gitignore and .fdignore, stays live via FSEvents, and runs with zero Homebrew dependencies."
                )
            }

            HStack(spacing: 12) {
                Button {
                    triedQuickSearch = true
                    onTryQuickSearch()
                } label: {
                    Label("Try Quick Search Now", systemImage: "magnifyingglass")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                if triedQuickSearch {
                    Label("Panel opened — press Esc to dismiss", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.green)
                }
            }
            .padding(.top, 2)
        }
    }

    private var setupStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("By default, FuzzyFinder runs invisibly in the background like Raycast. Change any option anytime from the Quick Panel gear icon (⌘,).")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                settingToggleRow(
                    title: "Show in Dock",
                    subtitle: "Keep off to run silently in the background with no Dock icon.",
                    isOn: $settings.showInDock
                )
                Divider().padding(.leading, 14)
                settingToggleRow(
                    title: "Show in Menu Bar",
                    subtitle: "Optional menu bar status icon for quick actions.",
                    isOn: $settings.showInMenuBar
                )
                Divider().padding(.leading, 14)
                settingToggleRow(
                    title: "Open Automatically at Login",
                    subtitle: "Keep your Quick Search shortcut ready after restart.",
                    isOn: $settings.launchAtLogin
                )
                Divider().padding(.leading, 14)
                hotkeyPickerRow
                Divider().padding(.leading, 14)
                settingToggleRow(
                    title: "Use as Default File Viewer (NSFileViewer)",
                    subtitle: "Open \"Reveal in Finder\" requests in FuzzyFinder instead of Finder.",
                    isOn: Binding(
                        get: { isDefaultViewer },
                        set: { enabled in
                            isDefaultViewer = enabled
                            _ = NSFileViewerManager.setAsDefaultFileViewer(enabled)
                        }
                    )
                )
            }
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            )
        }
    }

    private var hotkeyPickerRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Quick Search Shortcut")
                    .font(.system(size: 13, weight: .medium))
                Text("Global hotkey to toggle the floating search rectangle.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("", selection: $settings.hotKeyPreset) {
                ForEach(HotKeyPreset.allCases) { preset in
                    Text(preset.displayLabel).tag(preset)
                }
            }
            .labelsHidden()
            .frame(width: 120)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Essential Shortcuts")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    shortcutTile(keys: settings.hotKeyPreset.displayLabel, action: "Toggle Quick Search")
                    shortcutTile(keys: "↩", action: "Open app or enter folder")
                    shortcutTile(keys: "⌫ / ⌘↑", action: "Go to parent folder")
                    shortcutTile(keys: "Space", action: "Native Quick Look")
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(Color.accentColor)
                    Text("macOS Folder Access (Optional)")
                        .font(.system(size: 13, weight: .semibold))
                }
                Text("macOS may ask once when you first browse Desktop, Documents, or Downloads. Grant Full Disk Access in Privacy & Security if you want seamless search across protected folders.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Open Privacy & Security Settings…") {
                    openFullDiskAccessSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            )
        }
    }

    private var footerControls: some View {
        HStack {
            if step.isFirst {
                Button("Skip") { onSkip() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            } else {
                Button("Back") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        step = step.previous
                    }
                }
                .buttonStyle(.bordered)
            }

            Spacer()

            if step.isLast {
                Button("Start Using FuzzyFinder") {
                    onFinish()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            } else {
                Button("Continue") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        step = step.next
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func featureRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 28)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
    }

    private func settingToggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func shortcutTile(keys: String, action: String) -> some View {
        HStack(spacing: 8) {
            Text(keys)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            Text(action)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private var appDisplayIcon: NSImage {
        NSApp.applicationIconImage ?? MenuBarIconRenderer.makeMenuBarIcon()
    }

    private func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
