import AppKit
import FuzzyFinderCore
import Observation
import SwiftUI

private final class FloatingSearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
@Observable
private final class QuickPanelFocusState {
    var focusNonce: Int = 0
}

/// Manages the Spotlight-style floating launcher panel toggled by the global hotkey (default ⌃ Space).
/// Deliberately does NOT activate the main application so ONLY the small floating rectangle appears
/// over the user's current Space/app without popping up the main Finder window.
@MainActor
public final class QuickPanelController: NSObject, NSWindowDelegate {
    private var panel: FloatingSearchPanel?
    private let viewModel: SearchViewModel
    private let focusState = QuickPanelFocusState()
    private let onOpenInBrowser: (String) -> Void
    private var lastShownAt: CFAbsoluteTime = 0

    public init(fileIndex: FileIndex, onOpenInBrowser: @escaping (String) -> Void) {
        self.viewModel = SearchViewModel(fileIndex: fileIndex, alwaysRecursive: false)
        self.onOpenInBrowser = onOpenInBrowser
        super.init()
    }

    public func toggle(rootPath: String? = nil) {
        if let panel, panel.isVisible {
            hide()
        } else {
            show(rootPath: rootPath)
        }
    }

    public func show(rootPath: String? = nil, initialQuery: String? = nil) {
        let settings = AppSettings.shared
        viewModel.query.includeHidden = settings.defaultIncludeHidden
        viewModel.query.noIgnore = settings.defaultNoIgnore

        if let rootPath {
            viewModel.navigateTo(path: rootPath, pushHistory: false, clearPattern: initialQuery == nil)
        }
        if let initialQuery {
            viewModel.query.pattern = initialQuery
        }

        let targetPanel = ensurePanel()
        positionOnActiveScreen(targetPanel)
        lastShownAt = CFAbsoluteTimeGetCurrent()

        // Activate only for key input (without `.activateAllWindows`) so ONLY the floating
        // search rectangle appears and immediately accepts keystrokes without raising main windows.
        NSApp.activate()
        targetPanel.orderFrontRegardless()
        targetPanel.makeKeyAndOrderFront(nil)

        focusState.focusNonce &+= 1
        DispatchQueue.main.async { [weak self, weak targetPanel] in
            targetPanel?.makeKey()
            self?.focusState.focusNonce &+= 1
        }
        viewModel.scheduleSearch(debounceMs: 0)
    }

    public func hide() {
        panel?.orderOut(nil)
    }

    public func windowDidResignKey(_ notification: Notification) {
        if CFAbsoluteTimeGetCurrent() - lastShownAt < 0.2 { return }
        hide()
    }

    private func ensurePanel() -> FloatingSearchPanel {
        if let panel { return panel }

        let newPanel = FloatingSearchPanel(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 440),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newPanel.titleVisibility = .hidden
        newPanel.titlebarAppearsTransparent = true
        newPanel.isFloatingPanel = true
        newPanel.hidesOnDeactivate = false
        newPanel.becomesKeyOnlyIfNeeded = false
        newPanel.level = .floating
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        newPanel.isMovableByWindowBackground = true
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.delegate = self

        let contentView = QuickPanelView(
            viewModel: viewModel,
            focusState: focusState,
            onDismiss: { [weak self] in self?.hide() },
            onOpenInBrowser: { [weak self] path in
                self?.hide()
                self?.onOpenInBrowser(path)
            }
        )
        newPanel.contentView = NSHostingView(rootView: contentView)
        self.panel = newPanel
        return newPanel
    }

    private func positionOnActiveScreen(_ panel: NSPanel) {
        let mouseLocation = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let frame = activeScreen?.visibleFrame else { return }
        let x = frame.midX - panel.frame.width / 2
        let y = frame.maxY - panel.frame.height - (frame.height * 0.16)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private struct QuickPanelView: View {
    @Bindable var viewModel: SearchViewModel
    var focusState: QuickPanelFocusState
    let onDismiss: () -> Void
    let onOpenInBrowser: (String) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if viewModel.isSearching {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 18, height: 18)
                } else {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                TextField(
                    "FuzzyFinder — search \(viewModel.currentFolderName) (fd + fuzzy)…",
                    text: Binding(
                        get: { viewModel.query.pattern },
                        set: { viewModel.updatePattern($0, debounceMs: 15) }
                    )
                )
                    .textFieldStyle(.plain)
                    .font(.system(size: 18))
                    .focused($isFocused)
                    .onSubmit {
                        openSelectedAndDismiss()
                    }
                    .onKeyPress(.escape) {
                        if !viewModel.query.pattern.isEmpty {
                            viewModel.updatePattern("", debounceMs: 0)
                        } else {
                            onDismiss()
                        }
                        return .handled
                    }
                    .onKeyPress(.downArrow) {
                        viewModel.moveSelection(delta: 1)
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        viewModel.moveSelection(delta: -1)
                        return .handled
                    }
                    .onKeyPress(.tab) {
                        if let item = viewModel.selectedItem, item.isDirectory && !item.isAppBundle {
                            viewModel.navigateTo(path: item.fullPath)
                            return .handled
                        }
                        return .ignored
                    }

                if !viewModel.query.pattern.isEmpty {
                    Button {
                        viewModel.updatePattern("", debounceMs: 0)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Menu(viewModel.query.mode.rawValue) {
                    ForEach(SearchMode.allCases) { mode in
                        Button(mode.rawValue) {
                            viewModel.query.mode = mode
                            viewModel.scheduleSearch(debounceMs: 0)
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider()

            if let err = viewModel.errorMessage {
                ContentUnavailableView("Search Error", systemImage: "exclamationmark.triangle", description: Text(err))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List(viewModel.rows.prefix(80), selection: $viewModel.selectedID) { item in
                        HStack(spacing: 10) {
                            FileIconView(
                                path: item.fullPath,
                                isDirectory: item.isDirectory,
                                isAppBundle: item.isAppBundle,
                                size: 24
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                HighlightedText(
                                    text: item.name,
                                    matchedIndices: item.matchedNameIndices,
                                    font: .system(size: 13.5, weight: item.isDirectory ? .semibold : .regular)
                                )
                                Text(item.parentRelativePath)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            if item.isDirectory && !item.isAppBundle {
                                Text("Tab ⇥")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 3)
                        .tag(item.id)
                        .draggable(item.url)
                        .onTapGesture(count: 2) {
                            viewModel.select(id: item.id)
                            openSelectedAndDismiss()
                        }
                        .onTapGesture(count: 1) {
                            viewModel.select(id: item.id)
                        }
                    }
                    .listStyle(.plain)
                    .onChange(of: viewModel.selectedID) { _, newValue in
                        if let newValue { proxy.scrollTo(newValue) }
                    }
                }
            }

            Divider()

            HStack(spacing: 12) {
                Text(viewModel.currentFolderName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                Text(String(format: "%d matches · %.1f ms", viewModel.totalMatchCount, viewModel.lastElapsedMs))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)

                Spacer()

                Button("Open Window") {
                    if let item = viewModel.selectedItem {
                        let target = item.isDirectory && !item.isAppBundle
                            ? item.fullPath
                            : item.url.deletingLastPathComponent().path
                        onOpenInBrowser(target)
                    } else {
                        onOpenInBrowser(viewModel.query.rootPath)
                    }
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))

                Button("Quick Look") {
                    viewModel.quickLookSelected()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))

                Text("↩ Open · Esc Close")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .frame(width: 680, height: 440)
        .onAppear {
            isFocused = true
        }
        .onChange(of: focusState.focusNonce) { _, _ in
            isFocused = true
        }
    }

    private func openSelectedAndDismiss() {
        guard let item = viewModel.selectedItem else { return }
        if item.isDirectory && !item.isAppBundle {
            onOpenInBrowser(item.fullPath)
        } else {
            FileOperations.openItem(item.url)
            onDismiss()
        }
    }
}
