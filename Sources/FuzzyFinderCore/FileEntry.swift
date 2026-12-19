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

    public init(fullPath: String, rootPrefix: String) {
        self.fullPath = fullPath
        let rel = Self.computeRelativePath(fullPath: fullPath, rootPrefix: rootPrefix)
        self.relativePath = rel

        let nsRel = rel as NSString
        let baseName = nsRel.lastPathComponent
        self.name = baseName
        self.extensionLower = nsRel.pathExtension.lowercased()
        self.depth = Self.computeDepth(relativePath: rel)

        let foldedName = FuzzyMatcher.normalize(baseName, caseSensitive: false)
        let foldedRel = FuzzyMatcher.normalize(rel, caseSensitive: false)
        self.lowerNameUTF8 = Array(foldedName.utf8)
        self.lowerRelPathUTF8 = Array(foldedRel.utf8)
    }

    private static func computeRelativePath(fullPath: String, rootPrefix: String) -> String {
        if fullPath.hasPrefix(rootPrefix) {
            let trimmed = String(fullPath.dropFirst(rootPrefix.count))
            return trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
        }
        return fullPath
    }

    private static func computeDepth(relativePath: String) -> Int {
        guard !relativePath.isEmpty else { return 0 }
        var slashes = 0
        for byte in relativePath.utf8 where byte == 47 {
            slashes += 1
        }
        return slashes + 1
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
