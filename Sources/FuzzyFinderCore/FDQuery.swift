import Foundation

public enum SearchMode: String, CaseIterable, Sendable, Identifiable, Codable {
    case fuzzy = "Fuzzy"
    case regex = "Regex"
    case glob = "Glob"
    case fixed = "Fixed"
    case exact = "Exact"

    public var id: String { rawValue }

    public var shortBadge: String {
        switch self {
        case .fuzzy: return "FZ"
        case .regex: return ".*"
        case .glob: return "*?"
        case .fixed: return "Aa"
        case .exact: return "=="
        }
    }

    public var fdFlag: String? {
        switch self {
        case .fuzzy, .regex: return nil
        case .glob: return "--glob"
        case .fixed: return "--fixed-strings"
        case .exact: return "--exact"
        }
    }
}

public enum CaseMode: String, CaseIterable, Sendable, Identifiable, Codable {
    case smart = "Smart"
    case sensitive = "Sensitive"
    case insensitive = "Ignore"

    public var id: String { rawValue }

    public var fdFlag: String? {
        switch self {
        case .smart: return nil
        case .sensitive: return "--case-sensitive"
        case .insensitive: return "--ignore-case"
        }
    }
}

public enum FDFileType: String, CaseIterable, Sendable, Identifiable, Codable {
    case file = "f"
    case directory = "d"
    case symlink = "l"
    case executable = "x"
    case empty = "e"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .file: return "Files"
        case .directory: return "Folders"
        case .symlink: return "Symlinks"
        case .executable: return "Executables"
        case .empty: return "Empty"
        }
    }
}

public struct IndexKey: Hashable, Sendable {
    public let rootPath: String
    public let includeHidden: Bool
    public let noIgnore: Bool
    public let noIgnoreVCS: Bool
    public let followLinks: Bool
    public let excludes: [String]

    public init(
        rootPath: String,
        includeHidden: Bool = false,
        noIgnore: Bool = false,
        noIgnoreVCS: Bool = false,
        followLinks: Bool = false,
        excludes: [String] = []
    ) {
        self.rootPath = Self.normalizeRoot(rootPath)
        self.includeHidden = includeHidden
        self.noIgnore = noIgnore
        self.noIgnoreVCS = noIgnoreVCS
        self.followLinks = followLinks
        self.excludes = excludes.filter { !$0.isEmpty }.sorted()
    }

    public static func normalizeRoot(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }
}

public struct FDQuery: Sendable, Equatable, Hashable {
    public var pattern: String
    public var rootPath: String
    public var mode: SearchMode
    public var caseMode: CaseMode
    public var includeHidden: Bool
    public var noIgnore: Bool
    public var noIgnoreVCS: Bool
    public var followLinks: Bool
    public var fullPath: Bool
    public var oneFileSystem: Bool
    public var prune: Bool
    public var fileTypes: Set<FDFileType>
    public var extensions: [String]
    public var excludes: [String]
    public var maxDepth: Int?
    public var minDepth: Int?
    public var sizeFilter: String?
    public var changedWithin: String?
    public var changedBefore: String?
    public var maxResults: Int?

    public init(
        pattern: String = "",
        rootPath: String = NSHomeDirectory(),
        mode: SearchMode = .fuzzy,
        caseMode: CaseMode = .smart,
        includeHidden: Bool = false,
        noIgnore: Bool = false,
        noIgnoreVCS: Bool = false,
        followLinks: Bool = false,
        fullPath: Bool = false,
        oneFileSystem: Bool = false,
        prune: Bool = false,
        fileTypes: Set<FDFileType> = [],
        extensions: [String] = [],
        excludes: [String] = [],
        maxDepth: Int? = nil,
        minDepth: Int? = nil,
        sizeFilter: String? = nil,
        changedWithin: String? = nil,
        changedBefore: String? = nil,
        maxResults: Int? = nil
    ) {
        self.pattern = pattern
        self.rootPath = IndexKey.normalizeRoot(rootPath)
        self.mode = mode
        self.caseMode = caseMode
        self.includeHidden = includeHidden
        self.noIgnore = noIgnore
        self.noIgnoreVCS = noIgnoreVCS
        self.followLinks = followLinks
        self.fullPath = fullPath
        self.oneFileSystem = oneFileSystem
        self.prune = prune
        self.fileTypes = fileTypes
        self.extensions = extensions
        self.excludes = excludes
        self.maxDepth = maxDepth
        self.minDepth = minDepth
        self.sizeFilter = sizeFilter
        self.changedWithin = changedWithin
        self.changedBefore = changedBefore
        self.maxResults = maxResults
    }

    public var indexKey: IndexKey {
        IndexKey(
            rootPath: rootPath,
            includeHidden: includeHidden,
            noIgnore: noIgnore,
            noIgnoreVCS: noIgnoreVCS,
            followLinks: followLinks,
            excludes: excludes
        )
    }

    /// True when the query can be answered directly by our fd-seeded in-memory index.
    public var canUseInMemoryFuzzyIndex: Bool {
        guard mode == .fuzzy else { return false }
        guard !hasAdvancedFDFilters else { return false }
        return true
    }

    public var hasAdvancedFDFilters: Bool {
        if oneFileSystem || prune || !fileTypes.isEmpty { return true }
        if let size = sizeFilter, !size.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        if let within = changedWithin, !within.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        if let before = changedBefore, !before.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        return false
    }

    public var normalizedExtensions: [String] {
        extensions
            .flatMap { $0.split(whereSeparator: { $0 == "," || $0 == " " }) }
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: ". \t")).lowercased() }
            .filter { !$0.isEmpty }
    }

    public var normalizedExcludes: [String] {
        excludes
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public func buildFDArguments(forIndexSeeding: Bool = false) -> [String] {
        var args = ["-0", "--color", "never"]
        appendTraversalFlags(to: &args, forIndexSeeding: forIndexSeeding)
        if !forIndexSeeding {
            appendMatchAndFilterFlags(to: &args)
        } else if let maxR = maxResults, maxR > 0 {
            args.append(contentsOf: ["--max-results", "\(maxR)"])
        }
        appendPatternAndRoot(to: &args, forIndexSeeding: forIndexSeeding)
        return args
    }

    public func shellCommandPreview() -> String {
        let rawArgs = buildFDArguments(forIndexSeeding: false).filter { $0 != "-0" && $0 != "--color" && $0 != "never" }
        let escaped = rawArgs.map(Self.shellEscape)
        let prefix = mode == .fuzzy ? "fd (fuzzy over index) · " : ""
        return prefix + "fd " + escaped.joined(separator: " ")
    }

    private func appendTraversalFlags(to args: inout [String], forIndexSeeding: Bool) {
        let flags: [(Bool, String)] = [
            (includeHidden, "--hidden"),
            (noIgnore, "--no-ignore"),
            (noIgnoreVCS && !noIgnore, "--no-ignore-vcs"),
            (followLinks, "--follow"),
            (!forIndexSeeding && oneFileSystem, "--one-file-system"),
            (!forIndexSeeding && prune, "--prune")
        ]
        for (enabled, flag) in flags where enabled {
            args.append(flag)
        }
        for pattern in normalizedExcludes {
            args.append(contentsOf: ["--exclude", pattern])
        }
    }

    private func appendMatchAndFilterFlags(to args: inout [String]) {
        if let modeFlag = mode.fdFlag { args.append(modeFlag) }
        if let caseFlag = caseMode.fdFlag { args.append(caseFlag) }
        if fullPath { args.append("--full-path") }
        if let maxD = maxDepth, maxD > 0 { args.append(contentsOf: ["--max-depth", "\(maxD)"]) }
        if let minD = minDepth, minD > 0 { args.append(contentsOf: ["--min-depth", "\(minD)"]) }
        for type in FDFileType.allCases where fileTypes.contains(type) {
            args.append(contentsOf: ["--type", type.rawValue])
        }
        for ext in normalizedExtensions {
            args.append(contentsOf: ["--extension", ext])
        }
        appendConstraintFlags(to: &args)
    }

    private func appendConstraintFlags(to args: inout [String]) {
        if let size = trimmedNonEmpty(sizeFilter) {
            args.append(contentsOf: ["--size", size])
        }
        if let within = trimmedNonEmpty(changedWithin) {
            args.append(contentsOf: ["--changed-within", within])
        }
        if let before = trimmedNonEmpty(changedBefore) {
            args.append(contentsOf: ["--changed-before", before])
        }
        if let maxR = maxResults, maxR > 0 {
            args.append(contentsOf: ["--max-results", "\(maxR)"])
        }
    }

    private func appendPatternAndRoot(to args: inout [String], forIndexSeeding: Bool) {
        let effectivePattern: String
        if forIndexSeeding || mode == .fuzzy {
            effectivePattern = ""
        } else {
            effectivePattern = pattern
        }
        args.append("--")
        args.append(effectivePattern)
        args.append(rootPath)
    }

    private func trimmedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func shellEscape(_ arg: String) -> String {
        if arg.isEmpty { return "''" }
        let safeSet = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./:@=+"))
        if arg.unicodeScalars.allSatisfy({ safeSet.contains($0) }) {
            return arg
        }
        let escaped = arg.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }
}
