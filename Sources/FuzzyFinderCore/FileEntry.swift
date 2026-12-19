import Foundation
import UniformTypeIdentifiers

public struct IndexedEntry: Sendable {
    public let fullPath: String
    public let relativePath: String
    public let name: String
    public let lowerNameUTF8: [UInt8]
    public let lowerRelPathUTF8: [UInt8]
    public let extensionLower: String
    public let depth: Int
    public let isHiddenPath: Bool
    public let isSystemOrCachePath: Bool

    public init(fullPath: String, rootPrefix: String) {
        let cleanedFull = Self.trimTrailingSlash(fullPath)
        self.fullPath = cleanedFull

        let rel = Self.computeRelativePath(fullPath: cleanedFull, rootPrefix: rootPrefix)
        self.relativePath = rel

        let baseName = Self.extractBaseName(from: rel)
        self.name = baseName
        self.extensionLower = Self.extractExtensionLower(from: baseName)
        self.depth = Self.computeDepth(relativePath: rel)
        self.isHiddenPath = rel.hasPrefix(".") || rel.contains("/.")
        self.isSystemOrCachePath = Self.detectSystemOrCache(relativePath: rel)

        self.lowerNameUTF8 = FuzzyMatcher.fastFoldUTF8(baseName)
        self.lowerRelPathUTF8 = FuzzyMatcher.fastFoldUTF8(rel)
    }

    private static func trimTrailingSlash(_ path: String) -> String {
        if path.count > 1 && path.hasSuffix("/") {
            return String(path.dropLast())
        }
        return path
    }

    private static func computeRelativePath(fullPath: String, rootPrefix: String) -> String {
        if fullPath.hasPrefix(rootPrefix) {
            let trimmed = String(fullPath.dropFirst(rootPrefix.count))
            return trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
        }
        return fullPath
    }

    private static func extractBaseName(from rel: String) -> String {
        if let slashIdx = rel.lastIndex(of: "/") {
            return String(rel[rel.index(after: slashIdx)...])
        }
        return rel
    }

    private static func extractExtensionLower(from baseName: String) -> String {
        guard let dotIdx = baseName.lastIndex(of: "."), dotIdx != baseName.startIndex else {
            return ""
        }
        return baseName[baseName.index(after: dotIdx)...].lowercased()
    }

    private static func computeDepth(relativePath: String) -> Int {
        guard !relativePath.isEmpty else { return 0 }
        var slashes = 0
        for byte in relativePath.utf8 where byte == 47 {
            slashes += 1
        }
        return slashes + 1
    }

    private static func detectSystemOrCache(relativePath: String) -> Bool {
        let noisyPrefixes = [
            "Library/",
            "node_modules/",
            ".Trash/",
            ".cache/",
            ".npm/",
            ".conda/",
            ".zsh_sessions/"
        ]
        for prefix in noisyPrefixes where relativePath.hasPrefix(prefix) {
            return true
        }
        return relativePath.contains("/Caches/") || relativePath.contains("/node_modules/")
    }
}

public struct SearchResultItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let fullPath: String
    public let relativePath: String
    public let name: String
    public let score: Int
    public let matchedNameIndices: [Int]
    public let matchedPathIndices: [Int]
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let isAppBundle: Bool

    public var url: URL {
        URL(fileURLWithPath: fullPath)
    }

    public var parentRelativePath: String {
        let dir = (relativePath as NSString).deletingLastPathComponent
        return dir.isEmpty ? "." : dir
    }

    public init(
        fullPath: String,
        relativePath: String,
        name: String,
        score: Int,
        matchedNameIndices: [Int] = [],
        matchedPathIndices: [Int] = [],
        isDirectory: Bool = false,
        isSymlink: Bool = false,
        isAppBundle: Bool = false
    ) {
        self.id = fullPath
        self.fullPath = fullPath
        self.relativePath = relativePath
        self.name = name
        self.score = score
        self.matchedNameIndices = matchedNameIndices
        self.matchedPathIndices = matchedPathIndices
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.isAppBundle = isAppBundle
    }
}

public struct FileMetadata: Sendable, Equatable {
    public let url: URL
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let isAppBundle: Bool
    public let isHidden: Bool
    public let fileSize: Int64?
    public let modifiedDate: Date?
    public let createdDate: Date?
    public let contentTypeDescription: String
    public let posixPermissions: String
    public let symlinkDestination: String?
    public let isUbiquitousItem: Bool
    public let isCloudPlaceholder: Bool

    public static func inspect(url: URL) -> FileMetadata {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isPackageKey,
            .isHiddenKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .creationDateKey,
            .localizedTypeDescriptionKey,
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey
        ]

        let values = try? url.resourceValues(forKeys: keys)
        let isDirectory = values?.isDirectory ?? false
        let isSymlink = values?.isSymbolicLink ?? false
        let isPackage = values?.isPackage ?? false
        let isAppBundle = isPackage && url.pathExtension.lowercased() == "app"
        let isHidden = values?.isHidden ?? url.lastPathComponent.hasPrefix(".")

        let cloudStatus = values?.ubiquitousItemDownloadingStatus
        let isUbiquitous = values?.isUbiquitousItem ?? false
        let isPlaceholder = isUbiquitous && cloudStatus == .notDownloaded

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let permsInt = (attrs?[.posixPermissions] as? NSNumber)?.intValue ?? 0
        let symlinkDest = isSymlink ? (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) : nil

        let typeDesc = values?.localizedTypeDescription ?? (isDirectory ? "Folder" : "Document")

        return FileMetadata(
            url: url,
            isDirectory: isDirectory,
            isSymlink: isSymlink,
            isAppBundle: isAppBundle,
            isHidden: isHidden,
            fileSize: values?.fileSize.map(Int64.init),
            modifiedDate: values?.contentModificationDate,
            createdDate: values?.creationDate,
            contentTypeDescription: typeDesc,
            posixPermissions: formatPermissions(permsInt),
            symlinkDestination: symlinkDest,
            isUbiquitousItem: isUbiquitous,
            isCloudPlaceholder: isPlaceholder
        )
    }

    public static func quickClassify(path: String) -> (isDirectory: Bool, isSymlink: Bool, isAppBundle: Bool) {
        var st = stat()
        guard lstat(path, &st) == 0 else {
            return (false, false, false)
        }
        let mode = st.st_mode & S_IFMT
        let isSymlink = (mode == S_IFLNK)
        var isDir = (mode == S_IFDIR)
        if isSymlink {
            var targetSt = stat()
            if stat(path, &targetSt) == 0 {
                isDir = (targetSt.st_mode & S_IFMT) == S_IFDIR
            }
        }
        let isApp = isDir && path.lowercased().hasSuffix(".app")
        return (isDir, isSymlink, isApp)
    }

    public static func formatPermissions(_ mode: Int) -> String {
        let chars: [Character] = ["r", "w", "x"]
        var out = ""
        for shift in [6, 3, 0] {
            let bits = (mode >> shift) & 0b111
            for bitIndex in 0..<3 {
                let mask = 1 << (2 - bitIndex)
                out.append((bits & mask) != 0 ? chars[bitIndex] : "-")
            }
        }
        return out
    }

    public var formattedSize: String {
        if isDirectory && !isAppBundle { return "--" }
        guard let size = fileSize else { return "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}
