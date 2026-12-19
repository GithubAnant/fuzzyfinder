import AppKit
import Foundation
import FuzzyFinderCore
import Observation

@MainActor
@Observable
public final class AppSettings {
    public static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    public var hotKeyPreset: HotKeyPreset {
        didSet {
            defaults.set(hotKeyPreset.rawValue, forKey: "hotKeyPreset")
            onHotKeyChanged?(hotKeyPreset)
        }
    }

    public var defaultRootPath: String {
        didSet { defaults.set(defaultRootPath, forKey: "defaultRootPath") }
    }

    public var defaultIncludeHidden: Bool {
        didSet { defaults.set(defaultIncludeHidden, forKey: "defaultIncludeHidden") }
    }

    public var defaultNoIgnore: Bool {
        didSet { defaults.set(defaultNoIgnore, forKey: "defaultNoIgnore") }
    }

    public var defaultFullPath: Bool {
        didSet { defaults.set(defaultFullPath, forKey: "defaultFullPath") }
    }

    public var pinnedPaths: [String] {
        didSet { defaults.set(pinnedPaths, forKey: "pinnedPaths") }
    }

    public var onHotKeyChanged: ((HotKeyPreset) -> Void)?

    private init() {
        let savedPreset = defaults.string(forKey: "hotKeyPreset").flatMap(HotKeyPreset.init(rawValue:))
        self.hotKeyPreset = savedPreset ?? .optionSpace
        self.defaultRootPath = defaults.string(forKey: "defaultRootPath") ?? NSHomeDirectory()
        self.defaultIncludeHidden = defaults.bool(forKey: "defaultIncludeHidden")
        self.defaultNoIgnore = defaults.bool(forKey: "defaultNoIgnore")
        self.defaultFullPath = defaults.bool(forKey: "defaultFullPath")
        self.pinnedPaths = defaults.stringArray(forKey: "pinnedPaths") ?? []
    }

    public func pinFolder(_ path: String) {
        let normalized = IndexKey.normalizeRoot(path)
        guard !pinnedPaths.contains(normalized) else { return }
        pinnedPaths.append(normalized)
    }

    public func unpinFolder(_ path: String) {
        pinnedPaths.removeAll { $0 == path }
    }
}

@MainActor
@Observable
public final class SearchViewModel {
    public var query: FDQuery
    public var results: [SearchResultItem] = []
    public var selectedID: String?
    public var selectedMetadata: FileMetadata?
    public var selectedPreview: FilePreviewContent?

    public var isSearching: Bool = false
    public var isIndexing: Bool = false
    public var totalMatchCount: Int = 0
    public var indexedEntryCount: Int = 0
    public var lastElapsedMs: Double = 0
    public var usedInMemoryIndex: Bool = true
    public var effectiveCommand: String = ""
    public var fdVersionText: String = "fd"
    public var errorMessage: String?
    public var toastMessage: String?

    public var showFilters: Bool = false
    public var showInspector: Bool = true
    public var extensionInput: String = ""
    public var excludeInput: String = ""
    public var maxDepthInput: String = ""
    public var sizeFilterInput: String = ""
    public var changedWithinInput: String = ""

    public var backStack: [String] = []
    public var forwardStack: [String] = []

    public let fileIndex: FileIndex
    private let runner: FDRunner
    private var searchTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    public init(rootPath: String? = nil, fileIndex: FileIndex? = nil, runner: FDRunner = FDRunner()) {
        let settings = AppSettings.shared
        let initialRoot = rootPath ?? settings.defaultRootPath
        self.runner = runner
        self.fileIndex = fileIndex ?? FileIndex(runner: runner)
        self.query = FDQuery(
            pattern: "",
            rootPath: initialRoot,
            mode: .fuzzy,
            caseMode: .smart,
            includeHidden: settings.defaultIncludeHidden,
            noIgnore: settings.defaultNoIgnore,
            fullPath: settings.defaultFullPath
        )
        self.effectiveCommand = self.query.shellCommandPreview()

        Task { [weak self] in
            guard let self else { return }
            if let version = await runner.version() {
                self.fdVersionText = version
            }
            await self.fileIndex.setInvalidationHandler { [weak self] invalidatedRoot in
                Task { @MainActor in
                    guard let self, self.query.rootPath == invalidatedRoot else { return }
                    self.scheduleSearch(debounceMs: 120)
                }
            }
            self.scheduleSearch(debounceMs: 0)
        }
    }

    public var selectedItem: SearchResultItem? {
        guard let selectedID else { return nil }
        return results.first { $0.id == selectedID }
    }

    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }
    public var canGoUp: Bool { query.rootPath != "/" }

    public var breadcrumbComponents: [(name: String, path: String)] {
        let url = URL(fileURLWithPath: query.rootPath).standardizedFileURL
        let parts = url.pathComponents
        var crumbs: [(String, String)] = []
        var running = ""
        for part in parts {
            if part == "/" {
                running = "/"
                crumbs.append(("Macintosh HD", "/"))
            } else {
                running = running == "/" ? "/\(part)" : "\(running)/\(part)"
                crumbs.append((part, running))
            }
        }
        return crumbs
    }

    public func syncFilterInputsAndSearch() {
        query.extensions = splitFilterInput(extensionInput)
        query.excludes = splitFilterInput(excludeInput)
        query.maxDepth = Int(maxDepthInput.trimmingCharacters(in: .whitespaces))
        query.sizeFilter = sizeFilterInput.trimmingCharacters(in: .whitespaces)
        query.changedWithin = changedWithinInput.trimmingCharacters(in: .whitespaces)
        scheduleSearch(debounceMs: 40)
    }

    public func resetFilters() {
        query.includeHidden = false
        query.noIgnore = false
        query.noIgnoreVCS = false
        query.followLinks = false
        query.fullPath = false
        query.oneFileSystem = false
        query.prune = false
        query.caseMode = .smart
        query.fileTypes = []
        query.extensions = []
        query.excludes = []
        query.maxDepth = nil
        query.minDepth = nil
        query.sizeFilter = nil
        query.changedWithin = nil
        query.changedBefore = nil
        extensionInput = ""
        excludeInput = ""
        maxDepthInput = ""
        sizeFilterInput = ""
        changedWithinInput = ""
        scheduleSearch(debounceMs: 0)
    }

    public func toggleFileType(_ type: FDFileType) {
        if query.fileTypes.contains(type) {
            query.fileTypes.remove(type)
        } else {
            query.fileTypes.insert(type)
        }
        scheduleSearch(debounceMs: 0)
    }

    public func cycleCaseMode() {
        switch query.caseMode {
        case .smart: query.caseMode = .sensitive
        case .sensitive: query.caseMode = .insensitive
        case .insensitive: query.caseMode = .smart
        }
        scheduleSearch(debounceMs: 0)
    }

    public func scheduleSearch(debounceMs: UInt64 = 20) {
        searchTask?.cancel()
        let snapshotQuery = query
        effectiveCommand = snapshotQuery.shellCommandPreview()

        searchTask = Task {
            if debounceMs > 0 {
                try? await Task.sleep(nanoseconds: debounceMs * 1_000_000)
            }
            guard !Task.isCancelled else { return }
            await executeSearch(for: snapshotQuery)
        }
    }

    public func refreshIndex() {
        let key = query.indexKey
        isIndexing = true
        searchTask?.cancel()
        searchTask = Task {
            do {
                let stats = try await fileIndex.ensureIndexed(key: key, forceRefresh: true)
                guard !Task.isCancelled else { return }
                indexedEntryCount = stats.entryCount
                isIndexing = false
                showToast("Re-indexed \(stats.entryCount.formatted()) items in \(Int(stats.seedElapsedMs)) ms")
                await executeSearch(for: query)
            } catch is CancellationError {
                isIndexing = false
            } catch {
                isIndexing = false
                errorMessage = error.localizedDescription
            }
        }
    }

    public func navigateTo(path: String, pushHistory: Bool = true, clearPattern: Bool = true) {
        let normalized = IndexKey.normalizeRoot(path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: normalized, isDirectory: &isDir), isDir.boolValue else {
            errorMessage = "Folder does not exist: \(normalized)"
            return
        }
        if pushHistory && query.rootPath != normalized {
            backStack.append(query.rootPath)
            forwardStack.removeAll()
        }
        query.rootPath = normalized
        if clearPattern {
            query.pattern = ""
        }
        selectedID = nil
        scheduleSearch(debounceMs: 0)
    }

    public func goBack() {
        guard let prev = backStack.popLast() else { return }
        forwardStack.append(query.rootPath)
        navigateTo(path: prev, pushHistory: false)
    }

    public func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(query.rootPath)
        navigateTo(path: next, pushHistory: false)
    }

    public func goUp() {
        guard canGoUp else { return }
        let parent = URL(fileURLWithPath: query.rootPath).deletingLastPathComponent().path
        navigateTo(path: parent, pushHistory: true)
    }

    public func select(id: String?) {
        selectedID = id
        loadSelectionDetails()
    }

    public func moveSelection(delta: Int) {
        guard !results.isEmpty else { return }
        guard let currentID = selectedID, let idx = results.firstIndex(where: { $0.id == currentID }) else {
            select(id: results.first?.id)
            return
        }
        let nextIdx = max(0, min(results.count - 1, idx + delta))
        select(id: results[nextIdx].id)
    }

    public func openSelected() {
        guard let item = selectedItem else { return }
        FileOperations.openItem(item.url)
    }

    public func enterSelectedOrOpen() {
        guard let item = selectedItem else { return }
        if item.isDirectory && !item.isAppBundle {
            navigateTo(path: item.fullPath)
        } else {
            FileOperations.openItem(item.url)
        }
    }

    public func quickLookSelected() {
        guard let item = selectedItem else { return }
        QuickLookCoordinator.shared.togglePreview(for: [item.url])
    }

    public func revealSelectedInFinder() {
        guard let item = selectedItem else { return }
        FileOperations.revealInFinder([item.url])
    }

    public func copySelectedPath() {
        guard let item = selectedItem else { return }
        FileOperations.copyPathToPasteboard(item.url)
        showToast("Copied path")
    }

    public func copySelectedFile() {
        guard let item = selectedItem else { return }
        FileOperations.copyFilesToPasteboard([item.url])
        showToast("Copied file to clipboard")
    }

    public func copyCommandPreview() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(effectiveCommand, forType: .string)
        showToast("Copied fd command")
    }

    public func openSelectedInTerminal() {
        let target = selectedItem?.url ?? URL(fileURLWithPath: query.rootPath)
        FileOperations.openInTerminal(target)
    }

    public func duplicateSelected() {
        guard let item = selectedItem else { return }
        do {
            let copyURL = try FileOperations.duplicateItem(at: item.url)
            showToast("Duplicated to \(copyURL.lastPathComponent)")
            invalidateAndRefresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func trashSelected() {
        guard let item = selectedItem else { return }
        do {
            _ = try FileOperations.moveToTrash(item.url)
            showToast("Moved '\(item.name)' to Trash")
            selectedID = nil
            invalidateAndRefresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func renameSelected(to newName: String) {
        guard let item = selectedItem else { return }
        do {
            let renamed = try FileOperations.renameItem(at: item.url, to: newName)
            showToast("Renamed to '\(renamed.lastPathComponent)'")
            selectedID = renamed.path
            invalidateAndRefresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createNewFolder(named name: String) {
        let targetDir: URL
        if let item = selectedItem, item.isDirectory && !item.isAppBundle {
            targetDir = item.url
        } else {
            targetDir = URL(fileURLWithPath: query.rootPath)
        }
        do {
            let created = try FileOperations.createFolder(in: targetDir, named: name)
            showToast("Created folder '\(created.lastPathComponent)'")
            invalidateAndRefresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            toastMessage = nil
        }
    }

    private func invalidateAndRefresh() {
        let root = query.rootPath
        Task {
            await fileIndex.invalidate(rootPath: root)
            scheduleSearch(debounceMs: 0)
        }
    }

    private func executeSearch(for targetQuery: FDQuery) async {
        isSearching = true
        errorMessage = nil
        do {
            let response = try await fileIndex.search(query: targetQuery, limit: 500)
            guard !Task.isCancelled else { return }

            results = response.items
            totalMatchCount = response.totalMatchCount
            indexedEntryCount = response.indexedEntryCount
            lastElapsedMs = response.elapsedMs
            usedInMemoryIndex = response.usedInMemoryIndex
            effectiveCommand = response.effectiveCommand
            isSearching = false

            if let selectedID, results.contains(where: { $0.id == selectedID }) {
                loadSelectionDetails()
            } else {
                select(id: results.first?.id)
            }
        } catch is CancellationError {
            isSearching = false
        } catch {
            isSearching = false
            errorMessage = error.localizedDescription
        }
    }

    private func loadSelectionDetails() {
        previewTask?.cancel()
        guard let item = selectedItem else {
            selectedMetadata = nil
            selectedPreview = nil
            QuickLookCoordinator.shared.updateSelection([])
            return
        }

        QuickLookCoordinator.shared.updateSelection([item.url])
        let url = item.url
        previewTask = Task {
            let meta = FileMetadata.inspect(url: url)
            guard !Task.isCancelled else { return }
            selectedMetadata = meta

            let preview = await FilePreviewContent.load(
                for: url,
                isDirectory: meta.isDirectory,
                isCloudPlaceholder: meta.isCloudPlaceholder
            )
            guard !Task.isCancelled else { return }
            selectedPreview = preview
        }
    }

    private func splitFilterInput(_ input: String) -> [String] {
        input
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .map(String.init)
            .filter { !$0.isEmpty }
    }
}
