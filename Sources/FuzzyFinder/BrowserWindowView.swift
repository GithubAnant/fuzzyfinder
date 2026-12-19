import AppKit
import FuzzyFinderCore
import SwiftUI

struct SidebarLocation: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
    let symbol: String

    static func defaultFavorites() -> [SidebarLocation] {
        let home = NSHomeDirectory()
        let candidates: [(String, String, String)] = [
            ("Home", home, "house"),
            ("Desktop", "\(home)/Desktop", "menubar.dock.rectangle"),
            ("Documents", "\(home)/Documents", "doc.text"),
            ("Downloads", "\(home)/Downloads", "arrow.down.circle"),
            ("Applications", "/Applications", "app.badge"),
            ("Macintosh HD", "/", "internaldrive")
        ]
        return candidates.compactMap { name, path, symbol in
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return SidebarLocation(id: path, name: name, path: path, symbol: symbol)
        }
    }

    static func mountedVolumes() -> [SidebarLocation] {
        let volumesDir = URL(fileURLWithPath: "/Volumes")
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: volumesDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls.map { url in
            SidebarLocation(
                id: url.path,
                name: url.lastPathComponent,
                path: url.path,
                symbol: "externaldrive"
            )
        }
    }
}

struct BrowserWindowView: View {
    @Bindable var viewModel: SearchViewModel
    @Bindable var settings: AppSettings = AppSettings.shared
    @FocusState private var isSearchFieldFocused: Bool

    @State private var showRenameSheet = false
    @State private var renameDraft = ""
    @State private var showNewFolderSheet = false
    @State private var newFolderDraft = "Untitled Folder"
    @State private var favorites = SidebarLocation.defaultFavorites()
    @State private var volumes = SidebarLocation.mountedVolumes()

    var body: some View {
        NavigationSplitView {
            sidebarView
                .navigationSplitViewColumnWidth(min: 175, ideal: 205, max: 260)
        } detail: {
            HSplitView {
                mainSearchPane
                    .frame(minWidth: 480)
                if viewModel.showInspector {
                    InspectorPaneView(
                        viewModel: viewModel,
                        onRenameRequested: beginRename
                    )
                    .frame(minWidth: 240, idealWidth: 280, maxWidth: 360)
                }
            }
        }
        .frame(minWidth: 880, minHeight: 560)
        .sheet(isPresented: $showRenameSheet) {
            NamePromptSheet(
                title: "Rename Item",
                prompt: "New name",
                confirmLabel: "Rename",
                text: $renameDraft,
                onConfirm: { name in
                    viewModel.renameSelected(to: name)
                }
            )
        }
        .sheet(isPresented: $showNewFolderSheet) {
            NamePromptSheet(
                title: "New Folder",
                prompt: "Folder name",
                confirmLabel: "Create",
                text: $newFolderDraft,
                onConfirm: { name in
                    viewModel.createNewFolder(named: name)
                }
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusSearchField)) { _ in
            isSearchFieldFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .triggerRename)) { _ in
            beginRename()
        }
        .onReceive(NotificationCenter.default.publisher(for: .triggerNewFolder)) { _ in
            newFolderDraft = "Untitled Folder"
            showNewFolderSheet = true
        }
        .onAppear {
            isSearchFieldFocused = true
        }
    }

    private var sidebarView: some View {
        List {
            Section("Favorites") {
                ForEach(favorites) { loc in
                    sidebarRow(loc, removable: false)
                }
            }

            if !settings.pinnedPaths.isEmpty {
                Section("Pinned") {
                    ForEach(settings.pinnedPaths, id: \.self) { path in
                        let loc = SidebarLocation(
                            id: path,
                            name: URL(fileURLWithPath: path).lastPathComponent,
                            path: path,
                            symbol: "pin"
                        )
                        sidebarRow(loc, removable: true)
                    }
                }
            }

            if !volumes.isEmpty {
                Section("Locations") {
                    ForEach(volumes) { vol in
                        sidebarRow(vol, removable: false)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    chooseFolderToPin()
                } label: {
                    Label("Pin Folder", systemImage: "folder.badge.plus")
                }
                .help("Pin a folder to the sidebar")
            }
        }
    }

    private func sidebarRow(_ loc: SidebarLocation, removable: Bool) -> some View {
        Button {
            viewModel.navigateTo(path: loc.path)
        } label: {
            Label(loc.name, systemImage: loc.symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fontWeight(viewModel.query.rootPath == loc.path ? .semibold : .regular)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .listRowBackground(
            viewModel.query.rootPath == loc.path
                ? Color.accentColor.opacity(0.16)
                : Color.clear
        )
        .contextMenu {
            Button("Open in FuzzyFinder") {
                viewModel.navigateTo(path: loc.path)
            }
            Button("Reveal in Finder") {
                FileOperations.revealInFinder([URL(fileURLWithPath: loc.path)])
            }
            if removable {
                Divider()
                Button("Unpin", role: .destructive) {
                    settings.unpinFolder(loc.path)
                }
            }
        }
    }

    private var mainSearchPane: some View {
        VStack(spacing: 0) {
            navigationAndBreadcrumbBar
            Divider()
            searchInputBar
            if viewModel.showFilters {
                Divider()
                FilterStripView(viewModel: viewModel)
            }
            Divider()
            resultsArea
            Divider()
            statusBar
        }
        .overlay(alignment: .bottom) {
            if let toast = viewModel.toastMessage {
                Text(toast)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 4)
                    .padding(.bottom, 36)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
    }

    private var navigationAndBreadcrumbBar: some View {
        HStack(spacing: 6) {
            ControlGroup {
                Button { viewModel.goBack() } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!viewModel.canGoBack)
                .help("Back (⌘[)")

                Button { viewModel.goForward() } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!viewModel.canGoForward)
                .help("Forward (⌘])")

                Button { viewModel.goUp() } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(!viewModel.canGoUp)
                .help("Enclosing Folder (⌘↑)")
            }
            .frame(width: 84)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(viewModel.breadcrumbComponents.enumerated()), id: \.offset) { idx, crumb in
                        if idx > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        Button {
                            viewModel.navigateTo(path: crumb.path)
                        } label: {
                            Text(crumb.name)
                                .font(.system(size: 12, weight: idx == viewModel.breadcrumbComponents.count - 1 ? .semibold : .regular))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer(minLength: 4)

            Button {
                settings.pinFolder(viewModel.query.rootPath)
                viewModel.showToast("Pinned folder")
            } label: {
                Image(systemName: "pin")
            }
            .buttonStyle(.borderless)
            .help("Pin current folder")

            Button {
                newFolderDraft = "Untitled Folder"
                showNewFolderSheet = true
            } label: {
                Image(systemName: "folder.badge.plus")
            }
            .buttonStyle(.borderless)
            .help("New Folder (⇧⌘N)")

            Button {
                viewModel.refreshIndex()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh fd Index (⌘R)")

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showFilters.toggle()
                }
            } label: {
                Image(systemName: viewModel.showFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
            .buttonStyle(.borderless)
            .help("Toggle fd Filters")

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showInspector.toggle()
                }
            } label: {
                Image(systemName: "sidebar.right")
            }
            .buttonStyle(.borderless)
            .help("Toggle Inspector")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var searchInputBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField(searchPlaceholder, text: $viewModel.query.pattern)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($isSearchFieldFocused)
                .onChange(of: viewModel.query.pattern) { _, _ in
                    viewModel.scheduleSearch()
                }
                .onSubmit {
                    viewModel.enterSelectedOrOpen()
                }
                .onKeyPress(.downArrow) {
                    viewModel.moveSelection(delta: 1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    viewModel.moveSelection(delta: -1)
                    return .handled
                }

            if !viewModel.query.pattern.isEmpty {
                Button {
                    viewModel.query.pattern = ""
                    viewModel.scheduleSearch(debounceMs: 0)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Divider().frame(height: 18)

            Picker("Mode", selection: $viewModel.query.mode) {
                ForEach(SearchMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 245)
            .onChange(of: viewModel.query.mode) { _, _ in
                viewModel.scheduleSearch(debounceMs: 0)
            }

            quickTogglePill("H", isOn: $viewModel.query.includeHidden, help: "Include hidden files (--hidden)")
            quickTogglePill("I", isOn: $viewModel.query.noIgnore, help: "Ignore .gitignore/.fdignore (--no-ignore)")
            quickTogglePill("p", isOn: $viewModel.query.fullPath, help: "Match full path (--full-path)")

            Button {
                viewModel.cycleCaseMode()
            } label: {
                Text(caseBadge)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        viewModel.query.caseMode == .smart
                            ? Color.secondary.opacity(0.14)
                            : Color.accentColor.opacity(0.22),
                        in: RoundedRectangle(cornerRadius: 5)
                    )
            }
            .buttonStyle(.plain)
            .help("Case matching: \(viewModel.query.caseMode.rawValue) (click to cycle Smart / Sensitive / Ignore)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func quickTogglePill(_ label: String, isOn: Binding<Bool>, help: String) -> some View {
        Button {
            isOn.wrappedValue.toggle()
            viewModel.scheduleSearch(debounceMs: 0)
        } label: {
            Text("-\(label)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    isOn.wrappedValue ? Color.accentColor.opacity(0.24) : Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 5)
                )
                .foregroundStyle(isOn.wrappedValue ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var resultsArea: some View {
        Group {
            if let error = viewModel.errorMessage {
                ContentUnavailableView(
                    "Search Error",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else if viewModel.results.isEmpty && !viewModel.isSearching {
                ContentUnavailableView(
                    "No Matching Files",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("Try adjusting your query or toggling -H (hidden) / -I (no-ignore).")
                )
            } else {
                ScrollViewReader { proxy in
                    List(viewModel.results, selection: $viewModel.selectedID) { item in
                        ResultRowView(item: item, fullPathMode: viewModel.query.fullPath)
                            .tag(item.id)
                            .draggable(item.url)
                            .onTapGesture(count: 2) {
                                viewModel.select(id: item.id)
                                viewModel.enterSelectedOrOpen()
                            }
                            .onTapGesture(count: 1) {
                                viewModel.select(id: item.id)
                            }
                            .contextMenu {
                                ResultContextMenu(
                                    item: item,
                                    viewModel: viewModel,
                                    onRename: {
                                        viewModel.select(id: item.id)
                                        beginRename()
                                    }
                                )
                            }
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
                    .onChange(of: viewModel.selectedID) { _, newValue in
                        viewModel.select(id: newValue)
                        if let newValue {
                            proxy.scrollTo(newValue)
                        }
                    }
                    .onKeyPress(.space) {
                        viewModel.quickLookSelected()
                        return .handled
                    }
                    .onKeyPress(.return) {
                        viewModel.enterSelectedOrOpen()
                        return .handled
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            if viewModel.isSearching || viewModel.isIndexing {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
            }

            Text(statusSummary)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Spacer()

            Text(viewModel.effectiveCommand)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)

            Button {
                viewModel.copyCommandPreview()
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10.5))
            }
            .buttonStyle(.borderless)
            .help("Copy equivalent fd command")

            Text(viewModel.fdVersionText)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.12), in: Capsule())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }

    private var searchPlaceholder: String {
        switch viewModel.query.mode {
        case .fuzzy: return "Fuzzy search files in \(URL(fileURLWithPath: viewModel.query.rootPath).lastPathComponent)…"
        case .regex: return "Regex pattern (fd default)…"
        case .glob: return "Glob pattern (e.g. *.swift)…"
        case .fixed: return "Literal substring (--fixed-strings)…"
        case .exact: return "Exact filename (--exact)…"
        }
    }

    private var caseBadge: String {
        switch viewModel.query.caseMode {
        case .smart: return "Sm"
        case .sensitive: return "Aa"
        case .insensitive: return "aa"
        }
    }

    private var statusSummary: String {
        let shown = viewModel.results.count
        let total = viewModel.totalMatchCount
        let countText = shown < total
            ? "\(shown) of \(total.formatted()) matches"
            : "\(total.formatted()) items"
        let timing = String(format: "%.1f ms", viewModel.lastElapsedMs)
        let engine = viewModel.usedInMemoryIndex ? "index (\(viewModel.indexedEntryCount.formatted()))" : "live fd"
        return "\(countText) · \(timing) · \(engine)"
    }

    private func beginRename() {
        guard let item = viewModel.selectedItem else { return }
        renameDraft = item.name
        showRenameSheet = true
    }

    private func chooseFolderToPin() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            settings.pinFolder(url.path)
            viewModel.navigateTo(path: url.path)
        }
    }
}

private struct ResultRowView: View {
    let item: SearchResultItem
    let fullPathMode: Bool

    var body: some View {
        HStack(spacing: 10) {
            FileIconView(path: item.fullPath, size: 22)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    HighlightedText(
                        text: item.name,
                        matchedIndices: item.matchedNameIndices,
                        baseColor: .primary,
                        font: .system(size: 13, weight: item.isDirectory ? .medium : .regular)
                    )
                    if item.isSymlink {
                        Image(systemName: "arrow.uturn.right")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }

                HighlightedText(
                    text: item.parentRelativePath,
                    matchedIndices: fullPathMode ? item.matchedPathIndices : [],
                    baseColor: .secondary,
                    font: .system(size: 11)
                )
            }

            Spacer()
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

private struct ResultContextMenu: View {
    let item: SearchResultItem
    let viewModel: SearchViewModel
    let onRename: () -> Void

    var body: some View {
        Button("Open") {
            FileOperations.openItem(item.url)
        }
        if item.isDirectory && !item.isAppBundle {
            Button("Browse Inside") {
                viewModel.navigateTo(path: item.fullPath)
            }
        }
        Menu("Open With") {
            let apps = FileOperations.applicationsForOpening(item.url)
            if apps.isEmpty {
                Text("No Applications Available")
            } else {
                ForEach(apps, id: \.self) { appURL in
                    Button(appURL.deletingPathExtension().lastPathComponent) {
                        FileOperations.openItem(item.url, withApplication: appURL)
                    }
                }
            }
        }
        Button("Quick Look") {
            QuickLookCoordinator.shared.togglePreview(for: [item.url])
        }
        Divider()
        Button("Reveal in Finder") {
            FileOperations.revealInFinder([item.url])
        }
        Button("Open in Terminal") {
            FileOperations.openInTerminal(item.url)
        }
        Divider()
        Button("Copy Path") {
            FileOperations.copyPathToPasteboard(item.url)
            viewModel.showToast("Copied path")
        }
        Button("Copy File") {
            FileOperations.copyFilesToPasteboard([item.url])
            viewModel.showToast("Copied file")
        }
        Divider()
        Button("Rename…", action: onRename)
        Button("Duplicate") {
            viewModel.select(id: item.id)
            viewModel.duplicateSelected()
        }
        Button("Move to Trash", role: .destructive) {
            viewModel.select(id: item.id)
            viewModel.trashSelected()
        }
    }
}

private struct FilterStripView: View {
    @Bindable var viewModel: SearchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Type:")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                ForEach(FDFileType.allCases) { type in
                    let active = viewModel.query.fileTypes.contains(type)
                    Button {
                        viewModel.toggleFileType(type)
                    } label: {
                        Text(type.displayName)
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                active ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.12),
                                in: Capsule()
                            )
                            .foregroundStyle(active ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.plain)
                }

                Toggle("Follow links (-L)", isOn: $viewModel.query.followLinks)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .onChange(of: viewModel.query.followLinks) { _, _ in
                        viewModel.scheduleSearch(debounceMs: 0)
                    }

                Spacer()

                Button("Reset") {
                    viewModel.resetFilters()
                }
                .font(.system(size: 11))
                .buttonStyle(.borderless)
            }

            HStack(spacing: 10) {
                filterField("Ext (-e)", placeholder: "swift, rs", text: $viewModel.extensionInput)
                filterField("Max Depth (-d)", placeholder: "e.g. 3", text: $viewModel.maxDepthInput)
                filterField("Size (-S)", placeholder: "+10m / -500k", text: $viewModel.sizeFilterInput)
                filterField("Modified", placeholder: "1d / 2weeks", text: $viewModel.changedWithinInput)
                filterField("Exclude (-E)", placeholder: "node_modules, *.log", text: $viewModel.excludeInput)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
    }

    private func filterField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
                .onChange(of: text.wrappedValue) { _, _ in
                    viewModel.syncFilterInputsAndSearch()
                }
        }
    }
}

private struct InspectorPaneView: View {
    let viewModel: SearchViewModel
    let onRenameRequested: () -> Void

    var body: some View {
        if let item = viewModel.selectedItem {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    previewSection(for: item)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name)
                            .font(.system(size: 15, weight: .semibold))
                            .textSelection(.enabled)
                        Text(viewModel.selectedMetadata?.contentTypeDescription ?? (item.isDirectory ? "Folder" : "File"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    actionButtons(for: item)

                    Divider()

                    if let meta = viewModel.selectedMetadata {
                        metadataGrid(meta)
                    }
                }
                .padding(14)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        } else {
            ContentUnavailableView(
                "No Selection",
                systemImage: "sidebar.right",
                description: Text("Select a file or folder to inspect metadata and preview.")
            )
        }
    }

    @ViewBuilder
    private func previewSection(for item: SearchResultItem) -> some View {
        Group {
            if let preview = viewModel.selectedPreview {
                if preview.isCloudPlaceholder {
                    VStack(spacing: 6) {
                        Image(systemName: "icloud.and.arrow.down")
                            .font(.system(size: 32))
                            .foregroundStyle(.secondary)
                        Text("Stored in iCloud")
                            .font(.system(size: 12, weight: .medium))
                        Text("Not downloaded locally")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 150)
                } else if let text = preview.textSnippet {
                    ScrollView {
                        Text(text)
                            .font(.system(size: 10.5, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160, maxHeight: 240)
                } else if let thumb = preview.thumbnail {
                    Image(decorative: thumb, scale: 2.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 210)
                        .padding(8)
                } else {
                    FileIconView(path: item.fullPath, size: 72)
                        .frame(maxWidth: .infinity, minHeight: 130)
                }
            } else {
                FileIconView(path: item.fullPath, size: 72)
                    .frame(maxWidth: .infinity, minHeight: 130)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func actionButtons(for item: SearchResultItem) -> some View {
        HStack(spacing: 6) {
            Button("Open") { viewModel.enterSelectedOrOpen() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

            Button { viewModel.quickLookSelected() } label: {
                Image(systemName: "eye")
            }
            .help("Quick Look (Space)")
            .controlSize(.small)

            Button { viewModel.revealSelectedInFinder() } label: {
                Image(systemName: "folder")
            }
            .help("Reveal in Finder")
            .controlSize(.small)

            Button { viewModel.openSelectedInTerminal() } label: {
                Image(systemName: "terminal")
            }
            .help("Open in Terminal")
            .controlSize(.small)

            ShareButton(urls: [item.url])
                .frame(width: 24, height: 22)

            Spacer()

            Menu {
                Button("Rename…", action: onRenameRequested)
                Button("Duplicate") { viewModel.duplicateSelected() }
                Button("Copy Path") { viewModel.copySelectedPath() }
                Button("Copy File") { viewModel.copySelectedFile() }
                Divider()
                Button("Move to Trash", role: .destructive) { viewModel.trashSelected() }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 24)
        }
    }

    private func metadataGrid(_ meta: FileMetadata) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            metaRow("Size", meta.formattedSize)
            if let modified = meta.modifiedDate {
                metaRow("Modified", modified.formatted(date: .abbreviated, time: .shortened))
            }
            if let created = meta.createdDate {
                metaRow("Created", created.formatted(date: .abbreviated, time: .shortened))
            }
            metaRow("Permissions", meta.posixPermissions)
            if let target = meta.symlinkDestination {
                metaRow("Symlink →", target)
            }
            metaRow("Path", meta.url.path)
        }
    }

    private func metaRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11.5))
                .textSelection(.enabled)
                .lineLimit(3)
        }
    }
}

private struct NamePromptSheet: View {
    let title: String
    let prompt: String
    let confirmLabel: String
    @Binding var text: String
    let onConfirm: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            TextField(prompt, text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submit()
                }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(confirmLabel) { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 340)
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onConfirm(trimmed)
        dismiss()
    }
}

extension Notification.Name {
    static let focusSearchField = Notification.Name("FuzzyFinder.focusSearchField")
    static let triggerRename = Notification.Name("FuzzyFinder.triggerRename")
    static let triggerNewFolder = Notification.Name("FuzzyFinder.triggerNewFolder")
    static let openPathInMainWindow = Notification.Name("FuzzyFinder.openPathInMainWindow")
}
