import Foundation

/// 16-byte packed metadata record pointing into `CompactIndexArena.pathBytes`.
/// Eliminates the 6 heap allocations per file (~750 B/entry) that caused multi-GB memory bloat.
public struct CompactRecord: Sendable {
    public let pathOffset: UInt32
    public let pathLength: UInt16
    public let nameOffset: UInt16
    public let extOffset: UInt16   // relative to pathOffset, or 0xFFFF if no extension
    public let depth: UInt8
    public let flags: UInt8        // bit 0 = isHiddenPath, bit 1 = isSystemOrCachePath

    public static let noExtension: UInt16 = 0xFFFF
    public static let hiddenFlag: UInt8 = 1 << 0
    public static let systemCacheFlag: UInt8 = 1 << 1

    public var isHiddenPath: Bool { (flags & Self.hiddenFlag) != 0 }
    public var isSystemOrCachePath: Bool { (flags & Self.systemCacheFlag) != 0 }
}

/// Flat contiguous byte arena holding all relative paths for a root directory (~65 bytes/entry total,
/// zero per-file heap allocations). 500,000 files fit in ~32 MB of RAM instead of ~800 MB.
public struct CompactIndexArena: Sendable {
    public let rootPrefix: String
    public let pathBytes: [UInt8]
    public let records: [CompactRecord]

    public var count: Int { records.count }

    public var approximateMemoryBytes: Int {
        pathBytes.count + (records.count * MemoryLayout<CompactRecord>.stride)
    }

    public init(rootPrefix: String, pathBytes: [UInt8], records: [CompactRecord]) {
        self.rootPrefix = rootPrefix
        self.pathBytes = pathBytes
        self.records = records
    }

    /// Parses NUL-delimited `fd -0` stdout directly into a flat arena with zero intermediate `[String]` allocations.
    public static func build(fromNullDelimitedData data: Data, rootPrefix: String) -> CompactIndexArena {
        guard !data.isEmpty else {
            return CompactIndexArena(rootPrefix: rootPrefix, pathBytes: [], records: [])
        }

        let prefixBytes = Array(rootPrefix.utf8)
        let prefixLen = prefixBytes.count

        var arena: [UInt8] = []
        arena.reserveCapacity(min(data.count, 48 * 1024 * 1024))
        var records: [CompactRecord] = []
        records.reserveCapacity(max(64, data.count / 56))

        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            let totalBytes = rawBuf.count
            var start = 0

            for idx in 0..<totalBytes where base[idx] == 0 {
                if idx > start {
                    appendSlice(
                        base: base,
                        start: start,
                        end: idx,
                        prefixBytes: prefixBytes,
                        prefixLen: prefixLen,
                        arena: &arena,
                        records: &records
                    )
                }
                start = idx + 1
            }
            if start < totalBytes {
                appendSlice(
                    base: base,
                    start: start,
                    end: totalBytes,
                    prefixBytes: prefixBytes,
                    prefixLen: prefixLen,
                    arena: &arena,
                    records: &records
                )
            }
        }

        return CompactIndexArena(rootPrefix: rootPrefix, pathBytes: arena, records: records)
    }

    public func relativePath(at index: Int) -> String {
        let rec = records[index]
        let start = Int(rec.pathOffset)
        let len = Int(rec.pathLength)
        return pathBytes.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return "" }
            return String(decoding: UnsafeBufferPointer(start: base + start, count: len), as: UTF8.self)
        }
    }

    public func name(at index: Int) -> String {
        let rec = records[index]
        let start = Int(rec.pathOffset) + Int(rec.nameOffset)
        let len = Int(rec.pathLength) - Int(rec.nameOffset)
        return pathBytes.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return "" }
            return String(decoding: UnsafeBufferPointer(start: base + start, count: len), as: UTF8.self)
        }
    }

    public func fullPath(at index: Int) -> String {
        let rel = relativePath(at: index)
        if rel.hasPrefix("/") { return rel }
        return rootPrefix + rel
    }

    public func extensionMatches(at index: Int, allowedLower: Set<String>) -> Bool {
        let rec = records[index]
        guard rec.extOffset != CompactRecord.noExtension else { return false }
        let start = Int(rec.pathOffset) + Int(rec.extOffset)
        let len = Int(rec.pathLength) - Int(rec.extOffset)
        guard len > 0 else { return false }
        let ext: String = pathBytes.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return "" }
            return String(decoding: UnsafeBufferPointer(start: base + start, count: len), as: UTF8.self).lowercased()
        }
        return allowedLower.contains(ext)
    }

    private static func appendSlice(
        base: UnsafePointer<UInt8>,
        start: Int,
        end: Int,
        prefixBytes: [UInt8],
        prefixLen: Int,
        arena: inout [UInt8],
        records: inout [CompactRecord]
    ) {
        var s = start
        var e = end
        // Trim trailing '/' on directory paths returned by fd
        if e - s > 1 && base[e - 1] == 47 {
            e -= 1
        }
        // Strip rootPrefix so we only store compact relative paths in the arena
        if e - s > prefixLen && matchesPrefix(base + s, prefixBytes, prefixLen) {
            s += prefixLen
            while s < e && base[s] == 47 { s += 1 }
        }
        let len = e - s
        guard len > 0, len <= Int(UInt16.max), arena.count <= Int(UInt32.max) - len else { return }

        let offset = UInt32(arena.count)
        let stats = analyzeRelativeSlice(base: base + s, length: len)
        arena.append(contentsOf: UnsafeBufferPointer(start: base + s, count: len))
        records.append(CompactRecord(
            pathOffset: offset,
            pathLength: UInt16(len),
            nameOffset: stats.nameOffset,
            extOffset: stats.extOffset,
            depth: stats.depth,
            flags: stats.flags
        ))
    }

    @inline(__always)
    private static func matchesPrefix(_ ptr: UnsafePointer<UInt8>, _ prefix: [UInt8], _ count: Int) -> Bool {
        for i in 0..<count where ptr[i] != prefix[i] {
            return false
        }
        return true
    }

    private static func analyzeRelativeSlice(
        base: UnsafePointer<UInt8>,
        length: Int
    ) -> (nameOffset: UInt16, extOffset: UInt16, depth: UInt8, flags: UInt8) {
        var lastSlash = -1
        var slashCount = 0
        var isHidden = (base[0] == 46)

        for i in 0..<length where base[i] == 47 {
            slashCount += 1
            lastSlash = i
            if i + 1 < length && base[i + 1] == 46 {
                isHidden = true
            }
        }

        let nameStart = lastSlash + 1
        var extStart = CompactRecord.noExtension
        if length - nameStart > 2 {
            var k = length - 1
            while k > nameStart {
                if base[k] == 46 {
                    extStart = UInt16(k + 1)
                    break
                }
                k -= 1
            }
        }

        var flags: UInt8 = isHidden ? CompactRecord.hiddenFlag : 0
        if hasNoisyPrefix(base: base, length: length) {
            flags |= CompactRecord.systemCacheFlag
        }

        return (
            nameOffset: UInt16(nameStart),
            extOffset: extStart,
            depth: UInt8(min(255, slashCount + 1)),
            flags: flags
        )
    }

    private static let noisyPrefixesBytes: [[UInt8]] = [
        Array("Library/".utf8),
        Array("node_modules/".utf8),
        Array(".Trash/".utf8),
        Array(".cache/".utf8),
        Array(".npm/".utf8),
        Array(".conda/".utf8),
        Array(".zsh_sessions/".utf8)
    ]

    private static func hasNoisyPrefix(base: UnsafePointer<UInt8>, length: Int) -> Bool {
        for prefix in noisyPrefixesBytes {
            if length >= prefix.count && matchesPrefix(base, prefix, prefix.count) {
                return true
            }
        }
        return false
    }
}
