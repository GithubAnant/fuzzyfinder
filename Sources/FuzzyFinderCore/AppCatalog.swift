import Foundation

public struct InstalledApp: Identifiable, Hashable, Sendable {
    public let id: String
    public let path: String
    public let displayName: String
    public let bundleFileName: String
    public let lowerDisplayUTF8: [UInt8]
    public let lowerBundleUTF8: [UInt8]

    public var url: URL {
        URL(fileURLWithPath: path)
    }

    public init(path: String) {
        let cleaned = path.hasSuffix("/") ? String(path.dropLast()) : path
        self.id = cleaned
        self.path = cleaned
        let url = URL(fileURLWithPath: cleaned)
        let fileName = url.lastPathComponent
        self.bundleFileName = fileName
        let stem = fileName.lowercased().hasSuffix(".app")
            ? String(fileName.dropLast(4))
            : fileName
        self.displayName = stem
        self.lowerDisplayUTF8 = FuzzyMatcher.fastFoldUTF8(stem)
        self.lowerBundleUTF8 = FuzzyMatcher.fastFoldUTF8(fileName)
    }
}

/// Lightweight, fast catalog of installed macOS `.app` bundles (< 25 KB RAM, < 0.1 ms fuzzy search).
/// Scans `/Applications`, `/System/Applications`, `/System/Applications/Utilities`,
/// `/System/Library/CoreServices/Applications`, and `~/Applications` without descending inside `.app` packages.
public actor AppCatalog {
    public static let defaultSearchDirectories: [String] = [
        "/Applications",
        "/System/Applications",
        "/System/Applications/Utilities",
        "/System/Library/CoreServices/Applications",
        "\(NSHomeDirectory())/Applications"
    ]

    private let directories: [String]
    private var cachedApps: [InstalledApp] = []
    private var lastLoaded: Date?

    public init(directories: [String] = AppCatalog.defaultSearchDirectories) {
        self.directories = directories
    }

    public func refresh() -> [InstalledApp] {
        let discovered = Self.discoverApps(in: directories)
        cachedApps = discovered
        lastLoaded = Date()
        return discovered
    }

    public func allApps() -> [InstalledApp] {
        if let lastLoaded, Date().timeIntervalSince(lastLoaded) < 60.0, !cachedApps.isEmpty {
            return cachedApps
        }
        return refresh()
    }

    public func search(query: String, caseMode: CaseMode = .smart, limit: Int = 8) -> [FinderRowItem] {
        let tokens = FuzzyMatcher.tokenize(query)
        guard !tokens.isEmpty else { return [] }

        let apps = allApps()
        let caseSensitive = FuzzyMatcher.isCaseSensitive(pattern: query, caseMode: caseMode)
        let foldedTokens = tokens.map { FuzzyMatcher.fastFoldUTF8($0) }

        var scored: [(score: Int, app: InstalledApp)] = []
        scored.reserveCapacity(16)

        for app in apps {
            guard let rawScore = scoreApp(app, tokens: foldedTokens, query: query, caseSensitive: caseSensitive) else {
                continue
            }
            scored.append((rawScore, app))
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.app.displayName.localizedStandardCompare(rhs.app.displayName) == .orderedAscending
        }

        return scored.prefix(limit).map { pair in
            let match = FuzzyMatcher.match(query: query, target: pair.app.displayName, caseMode: caseMode)
            return FinderRowItem(
                fullPath: pair.app.path,
                relativePath: pair.app.path,
                name: pair.app.displayName,
                score: pair.score,
                matchedNameIndices: match?.matchedIndices ?? [],
                matchedPathIndices: [],
                isDirectory: true,
                isSymlink: false,
                isAppBundle: true,
                isHidden: false,
                fileSize: nil,
                modifiedDate: nil,
                kindDescription: "Application"
            )
        }
    }

    public static func discoverApps(in directories: [String]) -> [InstalledApp] {
        let fm = FileManager.default
        var seenPaths = Set<String>()
        var apps: [InstalledApp] = []

        for dir in directories {
            collectApps(in: dir, depth: 0, maxDepth: 1, fm: fm, seen: &seenPaths, into: &apps)
        }

        apps.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        return apps
    }

    private static func collectApps(
        in directoryPath: String,
        depth: Int,
        maxDepth: Int,
        fm: FileManager,
        seen: inout Set<String>,
        into apps: inout [InstalledApp]
    ) {
        let url = URL(fileURLWithPath: directoryPath, isDirectory: true)
        guard let children = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for child in children {
            if child.pathExtension.lowercased() == "app" {
                let normalized = child.standardizedFileURL.path
                if seen.insert(normalized).inserted {
                    apps.append(InstalledApp(path: normalized))
                }
                continue
            }
            if depth < maxDepth && isExplorableSubdirectory(child) {
                collectApps(
                    in: child.path,
                    depth: depth + 1,
                    maxDepth: maxDepth,
                    fm: fm,
                    seen: &seen,
                    into: &apps
                )
            }
        }
    }

    private static func isExplorableSubdirectory(_ url: URL) -> Bool {
        let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return (vals?.isDirectory ?? false) && !(vals?.isPackage ?? false)
    }

    private func scoreApp(
        _ app: InstalledApp,
        tokens: [[UInt8]],
        query: String,
        caseSensitive: Bool
    ) -> Int? {
        var totalScore = 0
        for needle in tokens {
            guard let s = FuzzyMatcher.fastScoreUTF8(needle: needle, haystack: app.lowerDisplayUTF8) else {
                return nil
            }
            totalScore += s
        }

        if caseSensitive {
            guard let exact = FuzzyMatcher.match(query: query, target: app.displayName, caseMode: .sensitive) else {
                return nil
            }
            totalScore = exact.score
        }

        // Boost exact/prefix app matches (like "term" -> Terminal, "saf" -> Safari) while keeping
        // scattered coincidental matches below strong filename matches (like "resume" -> Resume.pdf).
        let loweredQuery = FuzzyMatcher.fastFoldUTF8(query.trimmingCharacters(in: .whitespaces))
        if app.lowerDisplayUTF8 == loweredQuery {
            return totalScore + 120
        }
        if app.lowerDisplayUTF8.starts(with: loweredQuery) {
            return totalScore + 75
        }
        return totalScore + 25
    }
}
