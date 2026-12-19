import Foundation
import FuzzyFinderCore
import Testing

@Suite("FuzzyMatcher Scoring & Unicode Tests")
struct FuzzyMatcherTests {
    @Test("Consecutive matches outrank scattered matches")
    func consecutiveBeatsScattered() {
        let tight = FuzzyMatcher.match(query: "find", target: "finder.swift")
        let scattered = FuzzyMatcher.match(query: "find", target: "f_x_i_x_n_x_d.swift")

        #expect(tight != nil)
        #expect(scattered != nil)
        #expect((tight?.score ?? 0) > (scattered?.score ?? 0))
    }

    @Test("Word and CamelCase boundaries boost score")
    func camelCaseAndBoundaryBonus() {
        let camel = FuzzyMatcher.match(query: "ff", target: "FuzzyFinder.swift")
        let midword = FuzzyMatcher.match(query: "ff", target: "xaffable_file.swift")

        #expect(camel != nil)
        #expect(midword != nil)
        #expect((camel?.score ?? 0) > (midword?.score ?? 0))
    }

    @Test("Exact filename beats longer prefix match")
    func exactBeatsPrefix() {
        let exact = FuzzyMatcher.match(query: "README.md", target: "README.md")
        let longer = FuzzyMatcher.match(query: "README.md", target: "README.md.bak")

        #expect(exact != nil)
        #expect(longer != nil)
        #expect((exact?.score ?? 0) > (longer?.score ?? 0))
    }

    @Test("Smart-case mirrors sharkdp/fd behavior")
    func smartCaseBehavior() {
        #expect(FuzzyMatcher.isCaseSensitive(pattern: "readme", caseMode: .smart) == false)
        #expect(FuzzyMatcher.isCaseSensitive(pattern: "README", caseMode: .smart) == true)
        #expect(FuzzyMatcher.isCaseSensitive(pattern: "readme", caseMode: .sensitive) == true)
        #expect(FuzzyMatcher.isCaseSensitive(pattern: "README", caseMode: .insensitive) == false)

        #expect(FuzzyMatcher.match(query: "FF", target: "FuzzyFinder.swift", caseMode: .smart) != nil)
        #expect(FuzzyMatcher.match(query: "FF", target: "fuzzyfinder.swift", caseMode: .smart) == nil)
        #expect(FuzzyMatcher.match(query: "ff", target: "FuzzyFinder.swift", caseMode: .smart) != nil)
    }

    @Test("Multi-token space-separated queries require all tokens")
    func multiTokenQueries() {
        let match = FuzzyMatcher.match(query: "core swift", target: "Sources/Core/FileIndex.swift")
        let miss = FuzzyMatcher.match(query: "core rust", target: "Sources/Core/FileIndex.swift")

        #expect(match != nil)
        #expect(miss == nil)
        #expect(!(match?.matchedIndices.isEmpty ?? true))
    }

    @Test("Unicode NFD filenames match NFC and diacritic-folded ASCII queries")
    func unicodeNormalization() {
        let nfdTarget = "cafe\u{0301}_notes.txt"
        let nfcQuery = "caf\u{00E9}"

        #expect(FuzzyMatcher.match(query: nfcQuery, target: nfdTarget, caseMode: .smart) != nil)
        #expect(FuzzyMatcher.match(query: "cafe", target: nfdTarget, caseMode: .smart) != nil)
    }

    @Test("Matched highlight indices map accurately to target characters")
    func matchedIndicesAccuracy() {
        let result = FuzzyMatcher.match(query: "abc", target: "axbxc")
        #expect(result?.matchedIndices == [0, 2, 4])
    }

    @Test("Fast UTF-8 scorer matches and rejects cleanly")
    func fastUTF8Scorer() {
        let hit = FuzzyMatcher.fastScoreUTF8(needle: Array("fzse".utf8), haystack: Array("fuzzysearchengine.swift".utf8))
        let miss = FuzzyMatcher.fastScoreUTF8(needle: Array("zzz".utf8), haystack: Array("fuzzysearchengine.swift".utf8))

        #expect(hit != nil)
        #expect(miss == nil)
    }
}
