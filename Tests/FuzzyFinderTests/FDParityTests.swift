import Foundation
import FuzzyFinderCore
import Testing

@Suite("sharkdp/fd Differential Parity Tests")
struct FDParityTests {
    private static func makeSandbox() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_parity_\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        // Git repo marker + .gitignore + .fdignore
        try fm.createDirectory(at: root.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try "build_out/\n*.log\n".write(to: root.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try "secret_cache/\n".write(to: root.appendingPathComponent(".fdignore"), atomically: true, encoding: .utf8)

        // Ignored directories & files
        try fm.createDirectory(at: root.appendingPathComponent("build_out"), withIntermediateDirectories: true)
        try "artifact".write(to: root.appendingPathComponent("build_out/app.bin"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: root.appendingPathComponent("secret_cache"), withIntermediateDirectories: true)
        try "cached".write(to: root.appendingPathComponent("secret_cache/token.txt"), atomically: true, encoding: .utf8)
        try "log".write(to: root.appendingPathComponent("debug.log"), atomically: true, encoding: .utf8)

        // Regular tree
        try fm.createDirectory(at: root.appendingPathComponent("src/Core"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("src/UI"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("docs"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("scripts"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("empty_dir"), withIntermediateDirectories: true)

        try "struct Engine {}".write(to: root.appendingPathComponent("src/Core/FuzzyEngine.swift"), atomically: true, encoding: .utf8)
        try "lower".write(to: root.appendingPathComponent("src/Core/fuzzyengine.txt"), atomically: true, encoding: .utf8)
        try "struct View {}".write(to: root.appendingPathComponent("src/UI/BrowserView.swift"), atomically: true, encoding: .utf8)
        try "# Docs".write(to: root.appendingPathComponent("docs/README.md"), atomically: true, encoding: .utf8)
        try "report".write(to: root.appendingPathComponent("docs/My Report 2026.pdf"), atomically: true, encoding: .utf8)
        try "quote".write(to: root.appendingPathComponent("docs/don't_panic.txt"), atomically: true, encoding: .utf8)
        // NFD decomposed Unicode filename (macOS style)
        try "menu".write(to: root.appendingPathComponent("docs/cafe\u{0301}_menu.txt"), atomically: true, encoding: .utf8)
        try Data().write(to: root.appendingPathComponent("empty_file.txt"))
        try Data(repeating: 65, count: 12_000).write(to: root.appendingPathComponent("large_blob.dat"))

        // Hidden files
        try "SECRET=1".write(to: root.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: root.appendingPathComponent(".hidden_dir"), withIntermediateDirectories: true)
        try "hid".write(to: root.appendingPathComponent(".hidden_dir/inside.txt"), atomically: true, encoding: .utf8)

        // Executable script
        let scriptURL = root.appendingPathComponent("scripts/run.sh")
        try "#!/bin/sh\necho ok\n".write(to: scriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        // Symlink
        try fm.createSymbolicLink(
            at: root.appendingPathComponent("link_to_readme"),
            withDestinationURL: root.appendingPathComponent("docs/README.md")
        )

        return root
    }

    private static func runUpstreamFD(args: [String]) throws -> Set<String> {
        guard let binary = FDLocator.resolveExecutableURL() else {
            throw FDRunnerError.binaryNotFound
        }
        let process = Process()
        process.executableURL = binary
        process.arguments = ["-0", "--color", "never"] + args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let paths = FDRunner.parseNullDelimitedPaths(data)
        return Set(paths.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
    }

    private static func runFuzzyFinderPaths(_ query: FDQuery) async throws -> Set<String> {
        let index = FileIndex(enableWatcher: false)
        let response = try await index.search(query: query, limit: 10_000)
        return Set(response.items.map { URL(fileURLWithPath: $0.fullPath).standardizedFileURL.path })
    }

    @Test("Default traversal matches fd (.gitignore, .fdignore, hidden excluded)")
    func defaultTraversalParity() async throws {
        let root = try Self.makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }

        let upstream = try Self.runUpstreamFD(args: ["--", "", root.path])
        let actual = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "", rootPath: root.path, mode: .regex))

        #expect(actual == upstream)
        #expect(!actual.contains(where: { $0.hasSuffix(".env") }))
        #expect(!actual.contains(where: { $0.contains("build_out") }))
        #expect(!actual.contains(where: { $0.contains("secret_cache") }))
        #expect(!actual.contains(where: { $0.hasSuffix("debug.log") }))
    }

    @Test("Regex, Glob, Fixed, and Exact modes match upstream fd exactly")
    func patternModesParity() async throws {
        let root = try Self.makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }

        // Smart-case lowercase regex
        let rxSmartLowerUp = try Self.runUpstreamFD(args: ["--", "fuzzyengine", root.path])
        let rxSmartLowerAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "fuzzyengine", rootPath: root.path, mode: .regex))
        #expect(rxSmartLowerAct == rxSmartLowerUp)
        #expect(rxSmartLowerAct.count == 2)

        // Smart-case uppercase regex
        let rxSmartUpperUp = try Self.runUpstreamFD(args: ["--", "FuzzyEngine", root.path])
        let rxSmartUpperAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "FuzzyEngine", rootPath: root.path, mode: .regex))
        #expect(rxSmartUpperAct == rxSmartUpperUp)
        #expect(rxSmartUpperAct.count == 1)

        // Glob mode
        let globUp = try Self.runUpstreamFD(args: ["--glob", "--", "*.swift", root.path])
        let globAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "*.swift", rootPath: root.path, mode: .glob))
        #expect(globAct == globUp)
        #expect(globAct.count == 2)

        // Fixed strings with apostrophe
        let fixedUp = try Self.runUpstreamFD(args: ["--fixed-strings", "--", "don't", root.path])
        let fixedAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "don't", rootPath: root.path, mode: .fixed))
        #expect(fixedAct == fixedUp)
        #expect(fixedAct.count == 1)

        // Exact filename
        let exactUp = try Self.runUpstreamFD(args: ["--exact", "--", "README.md", root.path])
        let exactAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "README.md", rootPath: root.path, mode: .exact))
        #expect(exactAct == exactUp)
        #expect(exactAct.count == 1)
    }

    @Test("Hidden (-H), No-Ignore (-I), Type (-t), Extension (-e), Depth (-d), Full-Path (-p), Exclude (-E), Size (-S) match fd")
    func flagParityMatrix() async throws {
        let root = try Self.makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }

        // Hidden
        let hiddenUp = try Self.runUpstreamFD(args: ["--hidden", "--", "env", root.path])
        let hiddenAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "env", rootPath: root.path, mode: .regex, includeHidden: true))
        #expect(hiddenAct == hiddenUp)
        #expect(hiddenAct.count == 1)

        // No-ignore
        let noIgnUp = try Self.runUpstreamFD(args: ["--no-ignore", "--", "token", root.path])
        let noIgnAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "token", rootPath: root.path, mode: .regex, noIgnore: true))
        #expect(noIgnAct == noIgnUp)
        #expect(noIgnAct.count == 1)

        // File types: executable, empty, symlink, directory
        for (flag, ft) in [("x", FDFileType.executable), ("e", .empty), ("l", .symlink), ("d", .directory)] {
            let up = try Self.runUpstreamFD(args: ["--type", flag, "--", "", root.path])
            let act = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "", rootPath: root.path, mode: .regex, fileTypes: [ft]))
            #expect(act == up, "Mismatch for type \(flag)")
        }

        // Extensions
        let extUp = try Self.runUpstreamFD(args: ["--extension", "swift", "--extension", "md", "--", "", root.path])
        let extAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "", rootPath: root.path, mode: .regex, extensions: [".swift", "md"]))
        #expect(extAct == extUp)
        #expect(extAct.count == 3)

        // Max depth
        let depthUp = try Self.runUpstreamFD(args: ["--max-depth", "1", "--", "", root.path])
        let depthAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "", rootPath: root.path, mode: .regex, maxDepth: 1))
        #expect(depthAct == depthUp)

        // Full path
        let fpUp = try Self.runUpstreamFD(args: ["--full-path", "--", "src/Core", root.path])
        let fpAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "src/Core", rootPath: root.path, mode: .regex, fullPath: true))
        #expect(fpAct == fpUp)

        // Exclude
        let excUp = try Self.runUpstreamFD(args: ["--exclude", "*.pdf", "--", "", root.path])
        let excAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "", rootPath: root.path, mode: .regex, excludes: ["*.pdf"]))
        #expect(excAct == excUp)
        #expect(!excAct.contains(where: { $0.hasSuffix(".pdf") }))

        // Size filter (+5k)
        let sizeUp = try Self.runUpstreamFD(args: ["--size", "+5k", "--", "", root.path])
        let sizeAct = try await Self.runFuzzyFinderPaths(FDQuery(pattern: "", rootPath: root.path, mode: .regex, sizeFilter: "+5k"))
        #expect(sizeAct == sizeUp)
        #expect(sizeAct.count == 1)
    }

    @Test("Fuzzy mode respects .gitignore and .fdignore identically to fd and finds NFD Unicode")
    func fuzzyModeParityAndUnicode() async throws {
        let root = try Self.makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }

        let index = FileIndex(enableWatcher: false)

        // Ignored file must NOT appear in fuzzy mode by default
        let ignoredRes = try await index.search(query: FDQuery(pattern: "token", rootPath: root.path, mode: .fuzzy))
        #expect(ignoredRes.items.isEmpty)

        // With noIgnore = true, it DOES appear
        let unignoredRes = try await index.search(query: FDQuery(pattern: "token", rootPath: root.path, mode: .fuzzy, noIgnore: true))
        #expect(unignoredRes.items.count == 1)

        // NFD filename "cafe\u{0301}_menu.txt" matches both composed "café" and ASCII "cafe"
        let nfcRes = try await index.search(query: FDQuery(pattern: "café", rootPath: root.path, mode: .fuzzy))
        #expect(nfcRes.items.count == 1)
        let asciiRes = try await index.search(query: FDQuery(pattern: "cafe", rootPath: root.path, mode: .fuzzy))
        #expect(asciiRes.items.count == 1)
    }

    @Test("Permission-denied subdirectories do not abort search")
    func permissionDeniedResilience() async throws {
        let root = try Self.makeSandbox()
        let lockedDir = root.appendingPathComponent("locked_dir")
        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        try "secret".write(to: lockedDir.appendingPathComponent("blocked.txt"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: lockedDir.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path)
            try? FileManager.default.removeItem(at: root)
        }

        let index = FileIndex(enableWatcher: false)
        let res = try await index.search(query: FDQuery(pattern: "FuzzyEngine", rootPath: root.path, mode: .fuzzy))
        #expect(res.items.contains(where: { $0.name == "FuzzyEngine.swift" }))
    }
}
