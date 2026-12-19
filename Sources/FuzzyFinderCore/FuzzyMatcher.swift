import Foundation

public struct FuzzyMatchResult: Sendable, Equatable {
    public let score: Int
    public let matchedIndices: [Int]

    public init(score: Int, matchedIndices: [Int]) {
        self.score = score
        self.matchedIndices = matchedIndices
    }
}

public enum FuzzyMatcher {
    private static let consecutiveBonus = 18
    private static let boundaryBonus = 14
    private static let camelCaseBonus = 12
    private static let startOfStringBonus = 16
    private static let exactMatchBonus = 80
    private static let baseMatchScore = 6
    private static let gapPenalty = 1

    public static func isCaseSensitive(pattern: String, caseMode: CaseMode) -> Bool {
        switch caseMode {
        case .sensitive:
            return true
        case .insensitive:
            return false
        case .smart:
            return pattern.contains { $0.isUppercase }
        }
    }

    public static func tokenize(_ query: String) -> [String] {
        query
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// Normalize macOS NFD filenames to NFC, optionally folding case and diacritics.
    public static func normalize(_ text: String, caseSensitive: Bool) -> String {
        let nfc = text.precomposedStringWithCanonicalMapping
        guard !caseSensitive else { return nfc }
        return nfc.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// Ultra-fast UTF-8 folding for indexing 1M+ paths: pure ASCII byte loop (6x faster than ICU),
    /// falling back to Unicode NFC + diacritic folding only when non-ASCII bytes are present.
    @inline(__always)
    public static func fastFoldUTF8(_ text: String) -> [UInt8] {
        var allASCII = true
        for byte in text.utf8 where byte >= 128 {
            allASCII = false
            break
        }
        if allASCII {
            var out: [UInt8] = []
            out.reserveCapacity(text.utf8.count)
            for byte in text.utf8 {
                out.append((byte >= 65 && byte <= 90) ? (byte &+ 32) : byte)
            }
            return out
        }
        return Array(normalize(text, caseSensitive: false).utf8)
    }

    /// Zero-allocation slice scorer reading directly from a flat arena buffer with on-the-fly ASCII
    /// lowercasing (falls back to Unicode folding only when non-ASCII bytes >= 0x80 are present).
    @inline(__always)
    public static func fastScoreArenaSlice(
        needle: [UInt8],
        arena: UnsafePointer<UInt8>,
        offset: Int,
        length: Int
    ) -> Int? {
        let nCount = needle.count
        guard nCount > 0 else { return 0 }
        guard nCount <= length else { return nil }

        let slicePtr = arena + offset
        for i in 0..<length where slicePtr[i] >= 128 {
            let text = String(decoding: UnsafeBufferPointer(start: slicePtr, count: length), as: UTF8.self)
            let folded = fastFoldUTF8(text)
            return fastScoreUTF8(needle: needle, haystack: folded)
        }

        return needle.withUnsafeBufferPointer { nBuf in
            guard let nBase = nBuf.baseAddress else { return nil }
            var ni = 0
            var score = 0
            var prevMatch = -2
            var targetByte = nBase[0]

            for hi in 0..<length {
                let raw = slicePtr[hi]
                let folded = (raw >= 65 && raw <= 90) ? (raw &+ 32) : raw
                if folded == targetByte {
                    score += baseMatchScore + arenaByteBonus(at: hi, prevMatch: prevMatch, base: slicePtr)
                    prevMatch = hi
                    ni += 1
                    if ni == nCount {
                        let exactBonus = (length == nCount) ? exactMatchBonus : 0
                        return score + exactBonus - (length - nCount)
                    }
                    targetByte = nBase[ni]
                }
            }
            return nil
        }
    }

    @inline(__always)
    private static func arenaByteBonus(
        at index: Int,
        prevMatch: Int,
        base: UnsafePointer<UInt8>
    ) -> Int {
        var bonus = (index == prevMatch + 1) ? consecutiveBonus : 0
        if index == 0 {
            bonus += startOfStringBonus
        } else if isSeparatorByte(base[index - 1]) {
            bonus += boundaryBonus
        }
        return bonus
    }

    /// Fast-path ASCII/UTF-8 subsequence scorer for scanning 100k+ pre-lowercased entries.
    @inline(__always)
    public static func fastScoreUTF8(needle: [UInt8], haystack: [UInt8]) -> Int? {
        let nCount = needle.count
        let hCount = haystack.count
        guard nCount > 0 else { return 0 }
        guard nCount <= hCount else { return nil }

        return needle.withUnsafeBufferPointer { nBuf in
            haystack.withUnsafeBufferPointer { hBuf in
                guard let nBase = nBuf.baseAddress, let hBase = hBuf.baseAddress else { return nil }
                var ni = 0
                var score = 0
                var prevMatch = -2
                var targetByte = nBase[0]

                for hi in 0..<hCount where hBase[hi] == targetByte {
                    score += baseMatchScore + bytePositionBonus(at: hi, prevMatch: prevMatch, base: hBase)
                    prevMatch = hi
                    ni += 1
                    if ni == nCount {
                        let exactBonus = (hCount == nCount) ? exactMatchBonus : 0
                        return score + exactBonus - (hCount - nCount)
                    }
                    targetByte = nBase[ni]
                }
                return nil
            }
        }
    }

    /// Full scorer supporting multi-token queries, Unicode NFD/NFC normalization,
    /// camelCase bonuses, and exact character highlight indices.
    public static func match(query: String, target: String, caseMode: CaseMode = .smart) -> FuzzyMatchResult? {
        let tokens = tokenize(query)
        guard !tokens.isEmpty else {
            return FuzzyMatchResult(score: 0, matchedIndices: [])
        }

        let caseSensitive = isCaseSensitive(pattern: query, caseMode: caseMode)
        var totalScore = 0
        var combinedIndices = Set<Int>()

        for token in tokens {
            guard let single = matchSingleToken(token: token, target: target, caseSensitive: caseSensitive) else {
                return nil
            }
            totalScore += single.score
            combinedIndices.formUnion(single.matchedIndices)
        }

        return FuzzyMatchResult(score: totalScore, matchedIndices: combinedIndices.sorted())
    }

    private static func matchSingleToken(
        token: String,
        target: String,
        caseSensitive: Bool
    ) -> FuzzyMatchResult? {
        let normToken = Array(normalize(token, caseSensitive: caseSensitive))
        let originalChars = Array(target.precomposedStringWithCanonicalMapping)
        let normTarget = Array(normalize(target, caseSensitive: caseSensitive))

        guard !normToken.isEmpty else { return FuzzyMatchResult(score: 0, matchedIndices: []) }
        guard normToken.count <= normTarget.count else { return nil }

        // Forward subsequence pass + backward tightening pass so matches prefer tighter clusters (e.g. filename).
        guard let endIndex = findFirstSubsequenceEnd(needle: normToken, haystack: normTarget) else {
            return nil
        }

        let indices = tightenMatchesBackward(
            needle: normToken,
            haystack: normTarget,
            endIndex: endIndex
        )
        let score = computeScore(
            indices: indices,
            originalChars: originalChars,
            needleCount: normToken.count
        )
        return FuzzyMatchResult(score: score, matchedIndices: indices)
    }

    private static func findFirstSubsequenceEnd(needle: [Character], haystack: [Character]) -> Int? {
        var ni = 0
        for hi in 0..<haystack.count {
            if haystack[hi] == needle[ni] {
                ni += 1
                if ni == needle.count {
                    return hi
                }
            }
        }
        return nil
    }

    private static func tightenMatchesBackward(
        needle: [Character],
        haystack: [Character],
        endIndex: Int
    ) -> [Int] {
        var indices = [Int](repeating: 0, count: needle.count)
        var ni = needle.count - 1
        var hi = endIndex
        while ni >= 0 && hi >= 0 {
            if haystack[hi] == needle[ni] {
                indices[ni] = hi
                ni -= 1
            }
            hi -= 1
        }
        return indices
    }

    private static func computeScore(
        indices: [Int],
        originalChars: [Character],
        needleCount: Int
    ) -> Int {
        var score = 0
        var prev = -2
        for idx in indices {
            score += baseMatchScore
            if idx == prev + 1 {
                score += consecutiveBonus
            } else if prev >= 0 {
                score -= min(12, (idx - prev - 1) * gapPenalty)
            }
            score += positionBonus(at: idx, in: originalChars)
            prev = idx
        }
        if needleCount == originalChars.count {
            score += exactMatchBonus
        }
        return score - (originalChars.count - needleCount)
    }

    private static func positionBonus(at index: Int, in chars: [Character]) -> Int {
        if index == 0 { return startOfStringBonus }
        guard index < chars.count else { return 0 }
        let prev = chars[index - 1]
        if isSeparatorChar(prev) { return boundaryBonus }
        if chars[index].isUppercase && prev.isLowercase { return camelCaseBonus }
        return 0
    }

    @inline(__always)
    private static func bytePositionBonus(
        at index: Int,
        prevMatch: Int,
        base: UnsafePointer<UInt8>
    ) -> Int {
        var bonus = (index == prevMatch + 1) ? consecutiveBonus : 0
        if index == 0 {
            bonus += startOfStringBonus
        } else if isSeparatorByte(base[index - 1]) {
            bonus += boundaryBonus
        }
        return bonus
    }

    @inline(__always)
    private static func isSeparatorByte(_ byte: UInt8) -> Bool {
        byte == 47 || byte == 95 || byte == 45 || byte == 46 || byte == 32
    }

    private static func isSeparatorChar(_ ch: Character) -> Bool {
        ch == "/" || ch == "_" || ch == "-" || ch == "." || ch == " "
    }
}
