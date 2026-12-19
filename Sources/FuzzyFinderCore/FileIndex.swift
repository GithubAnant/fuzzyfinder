import CoreServices
import Foundation

public struct SearchResponse: Sendable {
    public let items: [SearchResultItem]
    public let totalMatchCount: Int
    public let indexedEntryCount: Int
    public let elapsedMs: Double
    public let usedInMemoryIndex: Bool
    public let effectiveCommand: String

    public init(
        items: [SearchResultItem],
        totalMatchCount: Int,
        indexedEntryCount: Int,
        elapsedMs: Double,
        usedInMemoryIndex: Bool,
        effectiveCommand: String
    ) {
        self.items = items
        self.totalMatchCount = totalMatchCount
        self.indexedEntryCount = indexedEntryCount
        self.elapsedMs = elapsedMs
        self.usedInMemoryIndex = usedInMemoryIndex
        self.effectiveCommand = effectiveCommand
    }
}

public struct IndexStats: Sendable, Equatable {
    public let rootPath: String
    public let entryCount: Int
    public let seedElapsedMs: Double
    public let lastUpdated: Date

    public init(rootPath: String, entryCount: Int, seedElapsedMs: Double, lastUpdated: Date) {
        self.rootPath = rootPath
        self.entryCount = entryCount
        self.seedElapsedMs = seedElapsedMs
        self.lastUpdated = lastUpdated
    }
}

/// Watches a root directory via macOS FSEvents, filtering noisy macOS cache/log churn so
/// watching `~` never triggers constant re-indexing storms.
public final class FSEventsWatcher: @unchecked Sendable {
    private static let ignoredSubstrings = [
        "/Library/Caches/",
        "/Library/Logs/",
        "/Library/Saved Application State/",
        "/Library/HTTPStorages/",
        "/Library/WebKit/",
        "/Library/Application Support/Google/",
        "/Library/Application Support/CrashReporter/",
        "/.zsh_sessions/",
        "/.Trash/",
        "/.git/objects/",
        "/.DS_Store"
    ]

    private let queue = DispatchQueue(label: "com.akshat2474.fuzzyfinder.fsevents", qos: .utility)
    private var stream: FSEventStreamRef?
    private var debounceWorkItem: DispatchWorkItem?
    private let debounceSeconds: TimeInterval
    private let onChange: @Sendable () -> Void

    public init(
        rootPath: String,
        debounceSeconds: TimeInterval = 0.25,
        onChange: @escaping @Sendable () -> Void
    ) {
        self.debounceSeconds = debounceSeconds
        self.onChange = onChange
        startStream(rootPath: rootPath)
    }

    deinit {
        stop()
    }

    public func stop() {
        queue.sync {
            debounceWorkItem?.cancel()
            debounceWorkItem = nil
            if let stream {
                FSEventStreamStop(stream)
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
                self.stream = nil
            }
        }
    }

    public static func isNoisyPath(_ path: String) -> Bool {
        for needle in ignoredSubstrings where path.contains(needle) {
            return true
        }
        return false
    }

    private func startStream(rootPath: String) {
        let pathsToWatch = [rootPath] as CFArray
        let unmanagedSelf = Unmanaged.passUnretained(self).toOpaque()
        var context = FSEventStreamContext(
            version: 0,
            info: unmanagedSelf,
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes |
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer
        )

        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            FSEventsWatcher.eventCallback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.15,
            flags
        ) else {
            return
        }

        self.stream = created
        FSEventStreamSetDispatchQueue(created, queue)
        FSEventStreamStart(created)
    }

    fileprivate func scheduleNotification() {
        debounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.onChange()
        }
        debounceWorkItem = work
        queue.asyncAfter(deadline: .now() + debounceSeconds, execute: work)
    }

    private static let eventCallback: FSEventStreamCallback = { _, info, numEvents, eventPaths, _, _ in
        guard numEvents > 0, let info else { return }
        let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
        let hasRelevantEvent = paths.isEmpty || paths.contains { !FSEventsWatcher.isNoisyPath($0) }
        guard hasRelevantEvent else { return }
        let watcher = Unmanaged<FSEventsWatcher>.fromOpaque(info).takeUnretainedValue()
        watcher.scheduleNotification()
    }
}

/// Thread-safe, stale-while-revalidate search index seeded by `sharkdp/fd` and kept fresh by `FSEvents`.
/// Heavy `fd` indexing runs detached off the actor so interactive keystrokes NEVER block or cancel index seeding.
public actor FileIndex {
    private struct CachedSnapshot {
        var entries: [IndexedEntry]
        var stats: IndexStats
        var isDirty: Bool
    }

    private let runner: FDRunner
    private let enableWatcher: Bool
    private var snapshots: [IndexKey: CachedSnapshot] = [:]
    private var inFlightSeeds: [IndexKey: Task<CachedSnapshot, Error>] = [:]
    private var watchers: [String: FSEventsWatcher] = [:]
    private var onIndexInvalidated: (@Sendable (String) -> Void)?

    public init(runner: FDRunner = FDRunner(), enableWatcher: Bool = true) {
        self.runner = runner
        self.enableWatcher = enableWatcher
    }

    public func setInvalidationHandler(_ handler: (@Sendable (String) -> Void)?) {
        self.onIndexInvalidated = handler
    }

    public func stats(for key: IndexKey) -> IndexStats? {
        snapshots[key]?.stats
    }

    public func invalidate(rootPath: String) {
        let normalized = IndexKey.normalizeRoot(rootPath)
        for key in snapshots.keys where key.rootPath == normalized {
            snapshots[key]?.isDirty = true
            let entryCount = snapshots[key]?.stats.entryCount ?? 0
            let age = Date().timeIntervalSince(snapshots[key]?.stats.lastUpdated ?? .distantPast)
            // Small roots refresh eagerly in background; huge roots (>50k files) coalesce refreshes to >= 15s.
            if entryCount < 50_000 || age >= 15.0 {
                startBackgroundSeed(key: key)
            }
        }
        onIndexInvalidated?(normalized)
    }

    public func invalidateAll() {
        for key in snapshots.keys {
            snapshots[key]?.isDirty = true
        }
    }

    public func clearCache() {
        for task in inFlightSeeds.values {
            task.cancel()
        }
        inFlightSeeds.removeAll()
        snapshots.removeAll()
        for watcher in watchers.values {
            watcher.stop()
        }
        watchers.removeAll()
    }

    /// Ensures a snapshot exists for `key` (awaits seeding if none exists or `forceRefresh == true`).
    @discardableResult
    public func ensureIndexed(key: IndexKey, forceRefresh: Bool = false) async throws -> IndexStats {
        if !forceRefresh, let existing = snapshots[key], !existing.isDirty {
            return existing.stats
        }
        let task = startOrJoinSeed(key: key, forceNew: forceRefresh)
        let snapshot = try await task.value
        return snapshot.stats
    }

    public func search(query: FDQuery, limit: Int = 500) async throws -> SearchResponse {
        try Task.checkCancellation()
        let effectiveCommand = query.shellCommandPreview()

        if query.canUseInMemoryFuzzyIndex {
            return try await searchInMemoryFuzzy(query: query, limit: limit, command: effectiveCommand)
        }
        return try await searchViaDirectFD(query: query, limit: limit, command: effectiveCommand)
    }

    private func startBackgroundSeed(key: IndexKey) {
        _ = startOrJoinSeed(key: key, forceNew: false)
    }

    private static let defaultHomeFuzzyExcludes = [
        "Library/Caches",
        "Library/Android",
        "Library/Developer",
        "Library/Containers",
        "Library/Group Containers",
        "Library/Logs",
        "Library/WebKit",
        ".git",
        ".conda",
        ".zsh_sessions",
        ".npm",
        ".Trash"
    ]

    private func effectiveFuzzyExcludes(for key: IndexKey) -> [String] {
        guard !key.noIgnore && key.rootPath == IndexKey.normalizeRoot(NSHomeDirectory()) else {
            return key.excludes
        }
        return key.excludes + Self.defaultHomeFuzzyExcludes
    }

    private func startOrJoinSeed(key: IndexKey, forceNew: Bool) -> Task<CachedSnapshot, Error> {
        if !forceNew, let running = inFlightSeeds[key] {
            return running
        }
        if forceNew, let running = inFlightSeeds[key] {
            running.cancel()
            inFlightSeeds.removeValue(forKey: key)
        }

        let localRunner = runner
        let prefix = rootPrefix(for: key.rootPath)
        let seedExcludes = effectiveFuzzyExcludes(for: key)
        let seedTask = Task.detached(priority: .utility) { () throws -> CachedSnapshot in
            let seedQuery = FDQuery(
                pattern: "",
                rootPath: key.rootPath,
                mode: .regex,
                includeHidden: key.includeHidden,
                noIgnore: key.noIgnore,
                noIgnoreVCS: key.noIgnoreVCS,
                followLinks: key.followLinks,
                excludes: seedExcludes
            )
            let started = CFAbsoluteTimeGetCurrent()
            let result = try await localRunner.execute(query: seedQuery, forIndexSeeding: true)
            try Task.checkCancellation()

            var entries: [IndexedEntry] = []
            entries.reserveCapacity(result.paths.count)
            for path in result.paths {
                entries.append(IndexedEntry(fullPath: path, rootPrefix: prefix))
            }
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000.0
            let stats = IndexStats(
                rootPath: key.rootPath,
                entryCount: entries.count,
                seedElapsedMs: elapsedMs,
                lastUpdated: Date()
            )
            return CachedSnapshot(entries: entries, stats: stats, isDirty: false)
        }

        inFlightSeeds[key] = seedTask
        Task { [weak self] in
            do {
                let snapshot = try await seedTask.value
                await self?.storeSeedResult(key: key, snapshot: snapshot)
            } catch {
                await self?.clearInFlightSeed(key: key)
            }
        }
        return seedTask
    }

    private func storeSeedResult(key: IndexKey, snapshot: CachedSnapshot) {
        snapshots[key] = snapshot
        inFlightSeeds.removeValue(forKey: key)
        ensureWatcher(for: key.rootPath)
    }

    private func clearInFlightSeed(key: IndexKey) {
        inFlightSeeds.removeValue(forKey: key)
    }

    private func searchInMemoryFuzzy(
        query: FDQuery,
        limit: Int,
        command: String
    ) async throws -> SearchResponse {
        let key = query.indexKey
        let tokens = FuzzyMatcher.tokenize(query.pattern)

        // Stale-while-revalidate: if ANY cached snapshot exists, search it immediately in milliseconds!
        if let existing = snapshots[key] {
            if existing.isDirty {
                let age = Date().timeIntervalSince(existing.stats.lastUpdated)
                if existing.stats.entryCount < 50_000 || age >= 15.0 {
                    startBackgroundSeed(key: key)
                }
            }
            return try runFuzzyOverSnapshot(existing, query: query, tokens: tokens, limit: limit, command: command)
        }

        // Cold start (no snapshot yet) with a non-empty query: run fast uncontested live fd FIRST
        // so the user sees results immediately, then warm the full background index afterward.
        if !tokens.isEmpty {
            let response = try await coldStartLiveFuzzyFallback(query: query, tokens: tokens, limit: limit, command: command)
            startBackgroundSeed(key: key)
            return response
        }

        let seedTask = startOrJoinSeed(key: key, forceNew: false)
        let fresh = try await seedTask.value
        return try runFuzzyOverSnapshot(fresh, query: query, tokens: tokens, limit: limit, command: command)
    }

    private func runFuzzyOverSnapshot(
        _ snapshot: CachedSnapshot,
        query: FDQuery,
        tokens: [String],
        limit: Int,
        command: String
    ) throws -> SearchResponse {
        let started = CFAbsoluteTimeGetCurrent()
        let extSet = Set(query.normalizedExtensions)

        if tokens.isEmpty {
            let filtered = filterEmptyPattern(entries: snapshot.entries, query: query, extSet: extSet, limit: limit)
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000.0
            return SearchResponse(
                items: filtered.items,
                totalMatchCount: filtered.total,
                indexedEntryCount: snapshot.stats.entryCount,
                elapsedMs: elapsedMs,
                usedInMemoryIndex: true,
                effectiveCommand: command
            )
        }

        let ranked = try rankEntries(entries: snapshot.entries, query: query, tokens: tokens, extSet: extSet, limit: limit)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000.0
        return SearchResponse(
            items: ranked.items,
            totalMatchCount: ranked.total,
            indexedEntryCount: snapshot.stats.entryCount,
            elapsedMs: elapsedMs,
            usedInMemoryIndex: true,
            effectiveCommand: command
        )
    }

    private func coldStartLiveFuzzyFallback(
        query: FDQuery,
        tokens: [String],
        limit: Int,
        command: String
    ) async throws -> SearchResponse {
        let started = CFAbsoluteTimeGetCurrent()
        var liveQuery = query
        liveQuery.mode = .regex
        liveQuery.pattern = Self.buildSubsequenceRegex(from: tokens[0])
        liveQuery.excludes = effectiveFuzzyExcludes(for: query.indexKey)
        liveQuery.maxResults = 2_000

        let result = try await runner.execute(query: liveQuery, forIndexSeeding: false)
        try Task.checkCancellation()

        let prefix = rootPrefix(for: query.rootPath)
        let entries = result.paths.map { IndexedEntry(fullPath: $0, rootPrefix: prefix) }
        let ranked = try rankEntries(entries: entries, query: query, tokens: tokens, extSet: Set(query.normalizedExtensions), limit: limit)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000.0
        return SearchResponse(
            items: ranked.items,
            totalMatchCount: ranked.total,
            indexedEntryCount: entries.count,
            elapsedMs: elapsedMs,
            usedInMemoryIndex: false,
            effectiveCommand: command
        )
    }

    private static func buildSubsequenceRegex(from token: String) -> String {
        let chars = Array(token.prefix(24))
        return chars
            .map { NSRegularExpression.escapedPattern(for: String($0)) }
            .joined(separator: ".*")
    }

    private func searchViaDirectFD(
        query: FDQuery,
        limit: Int,
        command: String
    ) async throws -> SearchResponse {
        let started = CFAbsoluteTimeGetCurrent()
        let result = try await runner.execute(query: query, forIndexSeeding: false)
        try Task.checkCancellation()

        let prefix = rootPrefix(for: query.rootPath)
        if query.mode == .fuzzy && !query.pattern.trimmingCharacters(in: .whitespaces).isEmpty {
            let entries = result.paths.map { IndexedEntry(fullPath: $0, rootPrefix: prefix) }
            let tokens = FuzzyMatcher.tokenize(query.pattern)
            let ranked = try rankEntries(entries: entries, query: query, tokens: tokens, extSet: [], limit: limit)
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000.0
            return SearchResponse(
                items: ranked.items,
                totalMatchCount: ranked.total,
                indexedEntryCount: entries.count,
                elapsedMs: elapsedMs,
                usedInMemoryIndex: false,
                effectiveCommand: command
            )
        }

        let capped = result.paths.prefix(limit)
        let items = capped.map { path -> SearchResultItem in
            let entry = IndexedEntry(fullPath: path, rootPrefix: prefix)
            let kind = FileMetadata.quickClassify(path: path)
            return SearchResultItem(
                fullPath: entry.fullPath,
                relativePath: entry.relativePath,
                name: entry.name,
                score: 0,
                isDirectory: kind.isDirectory,
                isSymlink: kind.isSymlink,
                isAppBundle: kind.isAppBundle
            )
        }

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000.0
        return SearchResponse(
            items: items,
            totalMatchCount: result.paths.count,
            indexedEntryCount: result.paths.count,
            elapsedMs: elapsedMs,
            usedInMemoryIndex: false,
            effectiveCommand: command
        )
    }

    private func filterEmptyPattern(
        entries: [IndexedEntry],
        query: FDQuery,
        extSet: Set<String>,
        limit: Int
    ) -> (items: [SearchResultItem], total: Int) {
        var total = 0
        var chosen: [IndexedEntry] = []
        chosen.reserveCapacity(min(limit, entries.count))

        for entry in entries where passesFastFilters(entry: entry, query: query, extSet: extSet) {
            total += 1
            if chosen.count < limit {
                chosen.append(entry)
            }
        }

        let items = chosen.map { entry -> SearchResultItem in
            let kind = FileMetadata.quickClassify(path: entry.fullPath)
            return SearchResultItem(
                fullPath: entry.fullPath,
                relativePath: entry.relativePath,
                name: entry.name,
                score: 0,
                isDirectory: kind.isDirectory,
                isSymlink: kind.isSymlink,
                isAppBundle: kind.isAppBundle
            )
        }
        return (items, total)
    }

    private func rankEntries(
        entries: [IndexedEntry],
        query: FDQuery,
        tokens: [String],
        extSet: Set<String>,
        limit: Int
    ) throws -> (items: [SearchResultItem], total: Int) {
        let caseSensitive = FuzzyMatcher.isCaseSensitive(pattern: query.pattern, caseMode: query.caseMode)
        let prefersDotFiles = query.pattern.hasPrefix(".")
        let foldedTokenBytes: [[UInt8]] = tokens.map { FuzzyMatcher.fastFoldUTF8($0) }

        var scored: [(score: Int, index: Int)] = []
        scored.reserveCapacity(min(2048, entries.count))

        for i in 0..<entries.count {
            if (i & 4095) == 0 {
                try Task.checkCancellation()
            }
            if let score = evaluateEntryScore(
                entry: entries[i],
                query: query,
                extSet: extSet,
                foldedTokenBytes: foldedTokenBytes,
                caseSensitive: caseSensitive,
                prefersDotFiles: prefersDotFiles
            ) {
                scored.append((score, i))
            }
        }

        let totalMatches = scored.count
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return entries[lhs.index].relativePath < entries[rhs.index].relativePath
        }

        let topSlice = scored.prefix(limit)
        let items = topSlice.map { pair -> SearchResultItem in
            buildDetailedResultItem(entry: entries[pair.index], roughScore: pair.score, query: query)
        }
        return (items, totalMatches)
    }

    private func evaluateEntryScore(
        entry: borrowing IndexedEntry,
        query: FDQuery,
        extSet: Set<String>,
        foldedTokenBytes: [[UInt8]],
        caseSensitive: Bool,
        prefersDotFiles: Bool
    ) -> Int? {
        guard passesFastFilters(entry: entry, query: query, extSet: extSet) else { return nil }
        guard var roughScore = fastScoreEntry(
            entry: entry,
            tokenBytes: foldedTokenBytes,
            fullPath: query.fullPath
        ) else {
            return nil
        }
        if !prefersDotFiles && entry.isHiddenPath {
            roughScore -= 65
        }
        if entry.isSystemOrCachePath {
            roughScore -= 85
        }
        guard caseSensitive else { return roughScore }
        let target = query.fullPath ? entry.relativePath : entry.name
        guard let exact = FuzzyMatcher.match(query: query.pattern, target: target, caseMode: .sensitive) else {
            return nil
        }
        return exact.score - (entry.isSystemOrCachePath ? 85 : 0)
    }

    private func fastScoreEntry(
        entry: borrowing IndexedEntry,
        tokenBytes: [[UInt8]],
        fullPath: Bool
    ) -> Int? {
        var totalScore = 0
        for needle in tokenBytes {
            if !fullPath {
                if let nameScore = FuzzyMatcher.fastScoreUTF8(needle: needle, haystack: entry.lowerNameUTF8) {
                    totalScore += nameScore + 50
                } else {
                    return nil
                }
            } else {
                if let nameScore = FuzzyMatcher.fastScoreUTF8(needle: needle, haystack: entry.lowerNameUTF8) {
                    totalScore += nameScore + 50
                } else if let pathScore = FuzzyMatcher.fastScoreUTF8(needle: needle, haystack: entry.lowerRelPathUTF8) {
                    totalScore += pathScore
                } else {
                    return nil
                }
            }
        }
        return totalScore - (entry.depth * 3)
    }

    private func buildDetailedResultItem(
        entry: IndexedEntry,
        roughScore: Int,
        query: FDQuery
    ) -> SearchResultItem {
        let nameMatch = FuzzyMatcher.match(query: query.pattern, target: entry.name, caseMode: query.caseMode)
        let pathMatch = query.fullPath
            ? FuzzyMatcher.match(query: query.pattern, target: entry.relativePath, caseMode: query.caseMode)
            : nil
        let kind = FileMetadata.quickClassify(path: entry.fullPath)

        return SearchResultItem(
            fullPath: entry.fullPath,
            relativePath: entry.relativePath,
            name: entry.name,
            score: roughScore,
            matchedNameIndices: nameMatch?.matchedIndices ?? [],
            matchedPathIndices: pathMatch?.matchedIndices ?? [],
            isDirectory: kind.isDirectory,
            isSymlink: kind.isSymlink,
            isAppBundle: kind.isAppBundle
        )
    }

    private func passesFastFilters(
        entry: borrowing IndexedEntry,
        query: FDQuery,
        extSet: Set<String>
    ) -> Bool {
        if let maxD = query.maxDepth, maxD > 0, entry.depth > maxD { return false }
        if let minD = query.minDepth, minD > 0, entry.depth < minD { return false }
        if !extSet.isEmpty && !extSet.contains(entry.extensionLower) { return false }
        return true
    }

    private func ensureWatcher(for rootPath: String) {
        guard enableWatcher else { return }
        guard watchers[rootPath] == nil else { return }
        watchers[rootPath] = FSEventsWatcher(rootPath: rootPath) { [weak self] in
            guard let self else { return }
            Task {
                await self.invalidate(rootPath: rootPath)
            }
        }
    }

    private func rootPrefix(for rootPath: String) -> String {
        rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
    }
}
