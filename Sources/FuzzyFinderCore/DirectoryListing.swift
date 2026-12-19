import Foundation

public enum FinderSortField: String, CaseIterable, Identifiable, Sendable {
    case name = "Name"
    case dateModified = "Date Modified"
    case size = "Size"
    case kind = "Kind"

    public var id: String { rawValue }
}

public struct FinderRowItem: Identifiable, Hashable, Sendable {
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
    public let isHidden: Bool
    public let fileSize: Int64?
    public let formattedSize: String
    public let modifiedDate: Date?
    public let formattedDate: String
    public let kindDescription: String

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
        score: Int = 0,
        matchedNameIndices: [Int] = [],
        matchedPathIndices: [Int] = [],
        isDirectory: Bool,
        isSymlink: Bool,
        isAppBundle: Bool,
        isHidden: Bool,
        fileSize: Int64?,
        modifiedDate: Date?,
        kindDescription: String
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
        self.isHidden = isHidden
        self.fileSize = fileSize
        self.formattedSize = Self.formatSize(fileSize, isDirectory: isDirectory, isAppBundle: isAppBundle)
        self.modifiedDate = modifiedDate
        self.formattedDate = Self.formatDate(modifiedDate)
        self.kindDescription = kindDescription
    }

    private static func formatSize(_ size: Int64?, isDirectory: Bool, isAppBundle: Bool) -> String {
        if isDirectory && !isAppBundle { return "--" }
        guard let size else { return "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private static func formatDate(_ date: Date?) -> String {
        guard let date else { return "--" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

public enum DirectoryListing {
    private static let prefetchKeys: [URLResourceKey] = [
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .isPackageKey,
        .isHiddenKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .localizedTypeDescriptionKey
    ]

    /// Lists direct children of a folder using a single macOS batch-prefetched `contentsOfDirectory` call.
    public static func listDirectChildren(
        of rootPath: String,
        includeHidden: Bool,
        sortBy: FinderSortField = .name,
        ascending: Bool = true
    ) throws -> [FinderRowItem] {
        try Task.checkCancellation()
        let dirURL = URL(fileURLWithPath: IndexKey.normalizeRoot(rootPath), isDirectory: true)
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        let urls = try FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: prefetchKeys,
            options: options
        )

        let rows = try urls.map { url in
            try Task.checkCancellation()
            return makeRow(from: url, relativePath: url.lastPathComponent)
        }
        return sort(rows, by: sortBy, ascending: ascending)
    }

    /// Hydrates search results into pre-formatted `FinderRowItem`s off the main thread.
    public static func hydrate(searchItems: [SearchResultItem]) -> [FinderRowItem] {
        searchItems.map { item in
            let url = item.url
            let vals = try? url.resourceValues(forKeys: Set(prefetchKeys))
            let isPackage = vals?.isPackage ?? false
            let isApp = item.isAppBundle || (isPackage && url.pathExtension.lowercased() == "app")
            let isDir = vals?.isDirectory ?? item.isDirectory
            let kind = vals?.localizedTypeDescription ?? (isDir ? "Folder" : "Document")

            return FinderRowItem(
                fullPath: item.fullPath,
                relativePath: item.relativePath,
                name: item.name,
                score: item.score,
                matchedNameIndices: item.matchedNameIndices,
                matchedPathIndices: item.matchedPathIndices,
                isDirectory: isDir,
                isSymlink: vals?.isSymbolicLink ?? item.isSymlink,
                isAppBundle: isApp,
                isHidden: vals?.isHidden ?? item.name.hasPrefix("."),
                fileSize: vals?.fileSize.map(Int64.init),
                modifiedDate: vals?.contentModificationDate,
                kindDescription: kind
            )
        }
    }

    public static func sort(
        _ rows: [FinderRowItem],
        by field: FinderSortField,
        ascending: Bool
    ) -> [FinderRowItem] {
        rows.sorted { lhs, rhs in
            let ordered = compare(lhs, rhs, by: field)
            return ascending ? ordered : !ordered
        }
    }

    public static func availableDiskSpaceText(for path: String) -> String? {
        let url = URL(fileURLWithPath: IndexKey.normalizeRoot(path))
        let vals = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let bytes = vals?.volumeAvailableCapacityForImportantUsage ?? vals?.volumeAvailableCapacity.map(Int64.init)
        guard let bytes else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) + " available"
    }

    private static func makeRow(from url: URL, relativePath: String) -> FinderRowItem {
        let vals = try? url.resourceValues(forKeys: Set(prefetchKeys))
        let isDir = vals?.isDirectory ?? false
        let isSymlink = vals?.isSymbolicLink ?? false
        let isPackage = vals?.isPackage ?? false
        let isApp = isPackage && url.pathExtension.lowercased() == "app"
        let isHidden = vals?.isHidden ?? url.lastPathComponent.hasPrefix(".")
        let kind = vals?.localizedTypeDescription ?? (isDir ? "Folder" : "Document")

        return FinderRowItem(
            fullPath: url.path,
            relativePath: relativePath,
            name: url.lastPathComponent,
            isDirectory: isDir,
            isSymlink: isSymlink,
            isAppBundle: isApp,
            isHidden: isHidden,
            fileSize: vals?.fileSize.map(Int64.init),
            modifiedDate: vals?.contentModificationDate,
            kindDescription: kind
        )
    }

    private static func compare(_ lhs: FinderRowItem, _ rhs: FinderRowItem, by field: FinderSortField) -> Bool {
        switch field {
        case .name:
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        case .dateModified:
            let lDate = lhs.modifiedDate ?? .distantPast
            let rDate = rhs.modifiedDate ?? .distantPast
            if lDate != rDate { return lDate < rDate }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        case .size:
            let lSize = lhs.fileSize ?? -1
            let rSize = rhs.fileSize ?? -1
            if lSize != rSize { return lSize < rSize }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        case .kind:
            let cmp = lhs.kindDescription.localizedStandardCompare(rhs.kindDescription)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
