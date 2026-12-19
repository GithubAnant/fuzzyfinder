import Foundation
import FuzzyFinderCore
import Testing

@Suite("FileIndex, FSEvents Live Updates & Performance Tests")
struct FileIndexTests {
    @Test("FSEvents watcher detects newly created files and refreshes index")
    func fsEventsLiveCreationDetection() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_fsevents_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try "initial".write(to: root.appendingPathComponent("alpha.txt"), atomically: true, encoding: .utf8)

        let index = FileIndex(enableWatcher: true)
        _ = try await index.ensureIndexed(key: IndexKey(rootPath: root.path))
        let initial = try await index.search(query: FDQuery(pattern: "bravo", rootPath: root.path, mode: .fuzzy))
        #expect(initial.items.isEmpty)

        // Create a new file on disk after watcher is active
        try "live".write(to: root.appendingPathComponent("bravo_live_event.swift"), atomically: true, encoding: .utf8)

        // Wait up to 2.5s for macOS FSEvents + debounce to mark index dirty
        var found = false
        for _ in 0..<10 {
            try await Task.sleep(nanoseconds: 250_000_000)
            let check = try await index.search(query: FDQuery(pattern: "bravo_live", rootPath: root.path, mode: .fuzzy))
            if check.items.contains(where: { $0.name == "bravo_live_event.swift" }) {
                found = true
                break
            }
        }

        await index.clearCache()
        #expect(found, "Expected FSEvents to invalidate index and surface newly created file")
    }

    @Test("Concurrent rapid-typing query cancellation stays clean and accurate")
    func rapidConcurrentCancellation() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_cancel_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        for i in 0..<500 {
            try "".write(to: root.appendingPathComponent("file_\(i).swift"), atomically: true, encoding: .utf8)
        }
        try "".write(to: root.appendingPathComponent("TargetNeedleFile.swift"), atomically: true, encoding: .utf8)

        let index = FileIndex(enableWatcher: false)
        _ = try await index.ensureIndexed(key: IndexKey(rootPath: root.path))

        var tasks: [Task<SearchResponse, Error>] = []
        let prefixes = ["T", "Ta", "Tar", "Targ", "Targe", "Target", "TargetN", "TargetNe", "TargetNee", "TargetNeedle"]
        for prefix in prefixes {
            for t in tasks { t.cancel() }
            let task = Task {
                try await index.search(query: FDQuery(pattern: prefix, rootPath: root.path, mode: .fuzzy))
            }
            tasks.append(task)
        }

        let finalResult = try await tasks.last!.value
        #expect(finalResult.items.first?.name == "TargetNeedleFile.swift")
    }

    @Test("20,000-file tree indexes rapidly and fuzzy searches under 20ms p95")
    func twentyThousandFilePerformanceBudget() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_perf_\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        for d in 0..<100 {
            let dir = root.appendingPathComponent(String(format: "mod_%03d", d), isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for f in 0..<200 {
                let file = dir.appendingPathComponent(String(format: "item_%03d_%03d.swift", d, f))
                fm.createFile(atPath: file.path, contents: nil)
            }
        }
        let needle = root.appendingPathComponent("mod_050/SpecialFuzzyBenchmark.swift")
        fm.createFile(atPath: needle.path, contents: nil)

        let index = FileIndex(enableWatcher: false)
        let stats = try await index.ensureIndexed(key: IndexKey(rootPath: root.path))
        #expect(stats.entryCount >= 20_000)

        var latencies: [Double] = []
        for _ in 0..<10 {
            let resp = try await index.search(query: FDQuery(pattern: "spfb", rootPath: root.path, mode: .fuzzy))
            #expect(resp.items.contains(where: { $0.name == "SpecialFuzzyBenchmark.swift" }))
            latencies.append(resp.elapsedMs)
        }
        latencies.sort()
        let p95 = latencies[Int(Double(latencies.count - 1) * 0.95)]
        #if DEBUG
        let budgetMs = 250.0
        #else
        let budgetMs = 15.0
        #endif
        #expect(p95 < budgetMs, "Expected p95 fuzzy latency < \(budgetMs)ms on 20k files, got \(p95)ms")
    }

    @Test("High-churn FSEvents never stall or return stale results while typing 'resume'")
    func highChurnFSEventsStaleWhileRevalidate() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_churn_\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("Downloads"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent(".conda"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("Library/Caches"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try "cv".write(to: root.appendingPathComponent("Downloads/Resume.pdf"), atomically: true, encoding: .utf8)
        try "tok".write(to: root.appendingPathComponent(".conda/aau_token"), atomically: true, encoding: .utf8)
        try "cache".write(to: root.appendingPathComponent("Library/Caches/resume_tmp.dat"), atomically: true, encoding: .utf8)
        for i in 0..<200 {
            fm.createFile(atPath: root.appendingPathComponent("other_\(i).txt").path, contents: nil)
        }

        let index = FileIndex(enableWatcher: true)
        _ = try await index.ensureIndexed(key: IndexKey(rootPath: root.path, includeHidden: true))

        // Simulate continuous background filesystem churn while typing
        let churnTask = Task.detached {
            for tick in 0..<12 {
                if Task.isCancelled { break }
                let p = root.appendingPathComponent("churn_\(tick).tmp")
                try? "x".write(to: p, atomically: true, encoding: .utf8)
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
        }
        defer { churnTask.cancel() }

        let result = try await index.search(
            query: FDQuery(pattern: "resume", rootPath: root.path, mode: .fuzzy, includeHidden: true)
        )
        await index.clearCache()

        #expect(result.totalMatchCount < 10, "Should only match 'resume' entries, not dump all files")
        #expect(result.items.first?.name == "Resume.pdf", "User Resume.pdf must outrank Library/Caches & hidden files")
    }

    @Test("Cold-start fuzzy search returns accurate ranked matches immediately without waiting for full seed")
    func coldStartLiveFallbackRanking() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_cold_\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("Downloads"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent(".conda"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("Library/Caches"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try "cv".write(to: root.appendingPathComponent("Downloads/Resume.pdf"), atomically: true, encoding: .utf8)
        try "c".write(to: root.appendingPathComponent(".conda/resume_env.txt"), atomically: true, encoding: .utf8)
        try "l".write(to: root.appendingPathComponent("Library/Caches/resume_cache.txt"), atomically: true, encoding: .utf8)

        let index = FileIndex(enableWatcher: false)
        let resp = try await index.search(
            query: FDQuery(pattern: "resume", rootPath: root.path, mode: .fuzzy, includeHidden: true)
        )
        await index.clearCache()

        #expect(resp.items.first?.name == "Resume.pdf")
        #expect(FSEventsWatcher.isNoisyPath("/Users/akshat/Library/Caches/foo"))
        #expect(FSEventsWatcher.isNoisyPath("/Users/akshat/.zsh_sessions/abc.session"))
        #expect(!FSEventsWatcher.isNoisyPath("/Users/akshat/Downloads/Resume.pdf"))
    }

    @Test("CompactIndexArena stays under 80 bytes/entry and FileIndex enforces LRU snapshot cap")
    func compactArenaMemoryAndLRUEviction() async throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_lru_\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        var roots: [URL] = []
        for idx in 0..<4 {
            let dir = base.appendingPathComponent("root_\(idx)", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for f in 0..<250 {
                fm.createFile(atPath: dir.appendingPathComponent("doc_\(idx)_\(f).txt").path, contents: nil)
            }
            roots.append(dir)
        }

        let index = FileIndex(enableWatcher: false)
        for dir in roots {
            let stats = try await index.ensureIndexed(key: IndexKey(rootPath: dir.path))
            #expect(stats.entryCount == 250)
            let bytesPerEntry = Double(stats.approximateMemoryBytes) / Double(max(1, stats.entryCount))
            #expect(bytesPerEntry < 80.0, "Expected < 80 bytes/entry, got \(bytesPerEntry)")
        }

        let cachedCount = await index.cachedSnapshotCount()
        #expect(cachedCount <= FileIndex.maxCachedSnapshots, "Expected LRU eviction to cap snapshots at \(FileIndex.maxCachedSnapshots), got \(cachedCount)")
        #expect(!FileIndex.shouldAllowInMemoryIndex(for: "/"))
        #expect(!FileIndex.shouldAllowInMemoryIndex(for: "/Volumes/ExternalDrive"))
        await index.clearCache()
    }
}
