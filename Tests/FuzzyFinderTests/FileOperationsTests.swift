import Foundation
@testable import FuzzyFinderCore
import Testing

@Suite("Finder FileOperations & Metadata Tests")
struct FileOperationsTests {
    @Test("Create folder, rename, duplicate, and safe move-to-trash work in sandbox")
    func fileLifecycleOperations() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_ops_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // Create folder
        let folder = try FileOperations.createFolder(in: root, named: "Projects")
        #expect(FileManager.default.fileExists(atPath: folder.path))

        // Duplicate folder name throws collision error
        #expect(throws: FileOperationError.self) {
            _ = try FileOperations.createFolder(in: root, named: "Projects")
        }

        // Create file + duplicate Finder-style
        let file = folder.appendingPathComponent("notes.txt")
        try "hello".write(to: file, atomically: true, encoding: .utf8)

        let copy1 = try FileOperations.duplicateItem(at: file)
        #expect(copy1.lastPathComponent == "notes copy.txt")

        let copy2 = try FileOperations.duplicateItem(at: file)
        #expect(copy2.lastPathComponent == "notes copy 2.txt")

        // Rename
        let renamed = try FileOperations.renameItem(at: copy1, to: "notes_final.txt")
        #expect(renamed.lastPathComponent == "notes_final.txt")
        #expect(!FileManager.default.fileExists(atPath: copy1.path))
        #expect(FileManager.default.fileExists(atPath: renamed.path))

        // Rename collision rejected
        #expect(throws: FileOperationError.self) {
            _ = try FileOperations.renameItem(at: copy2, to: "notes_final.txt")
        }

        // Safe move to Trash (clean up the trashed temp item afterward)
        let trashedURL = try FileOperations.moveToTrash(renamed)
        #expect(!FileManager.default.fileExists(atPath: renamed.path))
        if let trashedURL {
            #expect(FileManager.default.fileExists(atPath: trashedURL.path))
            try? FileManager.default.removeItem(at: trashedURL)
        }
    }

    @Test("Invalid filenames are rejected before touching the filesystem")
    func filenameValidation() {
        for bad in ["", "   ", "a/b", "a:b", ".", ".."] {
            #expect(throws: FileOperationError.self) {
                _ = try FileOperations.validateItemName(bad)
            }
        }
        #expect((try? FileOperations.validateItemName("  valid_name.txt  ")) == "valid_name.txt")
    }

    @Test("FileMetadata inspects permissions, symlinks, and .app bundles")
    func metadataInspection() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_meta_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let target = root.appendingPathComponent("sample.txt")
        try "1234567890".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o750], ofItemAtPath: target.path)

        let link = root.appendingPathComponent("sample_link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let fileMeta = FileMetadata.inspect(url: target)
        #expect(fileMeta.fileSize == 10)
        #expect(fileMeta.posixPermissions == "rwxr-x---")
        #expect(fileMeta.isDirectory == false)
        #expect(fileMeta.isCloudPlaceholder == false)

        let linkMeta = FileMetadata.inspect(url: link)
        #expect(linkMeta.isSymlink == true)
        #expect(linkMeta.symlinkDestination == target.path)
    }

    @Test("FDQuery shell preview formats cleanly")
    func queryFormatting() {
        let query = FDQuery(
            pattern: "my file",
            rootPath: "/tmp",
            mode: .glob,
            caseMode: .sensitive,
            includeHidden: true,
            noIgnore: true,
            extensions: ["swift"]
        )
        let preview = query.shellCommandPreview()
        #expect(preview.contains("--hidden"))
        #expect(preview.contains("--no-ignore"))
        #expect(preview.contains("--glob"))
        #expect(preview.contains("--case-sensitive"))
        #expect(preview.contains("--extension swift"))
        #expect(preview.contains("'my file'"))
    }

    @Test("DirectoryListing returns direct folder children sorted accurately")
    func directoryListingDirectChildren() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ff_dirlist_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("BetaFolder"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try "a".write(to: root.appendingPathComponent("alpha.txt"), atomically: true, encoding: .utf8)
        try "nested".write(to: root.appendingPathComponent("BetaFolder/deep_hidden.txt"), atomically: true, encoding: .utf8)
        try "secret".write(to: root.appendingPathComponent(".dotfile"), atomically: true, encoding: .utf8)

        let visible = try DirectoryListing.listDirectChildren(of: root.path, includeHidden: false, sortBy: .name, ascending: true)
        #expect(visible.map(\.name) == ["alpha.txt", "BetaFolder"])

        let withHidden = try DirectoryListing.listDirectChildren(of: root.path, includeHidden: true, sortBy: .name, ascending: true)
        #expect(withHidden.contains(where: { $0.name == ".dotfile" }))
        #expect(!withHidden.contains(where: { $0.name == "deep_hidden.txt" }))
        #expect(DirectoryListing.availableDiskSpaceText(for: root.path) != nil)
    }

    @Test("LoginItemManager generates a valid RunAtLoad LaunchAgent plist")
    func loginItemLaunchAgentPlist() {
        let execPath = "/Applications/FuzzyFinder.app/Contents/MacOS/FuzzyFinder"
        let plist = LoginItemManager.buildLaunchAgentPlist(executablePath: execPath)

        #expect(plist["Label"] as? String == LoginItemManager.agentLabel)
        #expect(plist["RunAtLoad"] as? Bool == true)
        #expect(plist["ProgramArguments"] as? [String] == [execPath, "--login-launch"])
    }

    @Test("AppCatalog discovers installed macOS Applications and fuzzy-matches Terminal & Calculator")
    func appCatalogDiscoveryAndSearch() async {
        let catalog = AppCatalog()
        let all = await catalog.refresh()
        #expect(all.count >= 5, "Expected system macOS Applications to be discovered")

        let termHits = await catalog.search(query: "term")
        #expect(termHits.first?.name == "Terminal")
        #expect(termHits.first?.isAppBundle == true)
        #expect(termHits.first?.kindDescription == "Application")

        let calcHits = await catalog.search(query: "calc")
        #expect(calcHits.contains(where: { $0.name == "Calculator" }))
    }

    @Test("NSFileViewerManager reads, writes, and clears global CFPreferences without touching NSFileViewer")
    func nsFileViewerCFPreferencesRoundTrip() throws {
        let probeKey = "FuzzyFinderTestProbe_\(UUID().uuidString)"
        defer {
            _ = NSFileViewerManager.setAsDefaultFileViewer(false, preferenceKey: probeKey)
        }

        #expect(NSFileViewerManager.currentFileViewer(preferenceKey: probeKey) == nil)
        #expect(NSFileViewerManager.setAsDefaultFileViewer(true, preferenceKey: probeKey))
        #expect(NSFileViewerManager.currentFileViewer(preferenceKey: probeKey) == NSFileViewerManager.fuzzyFinderBundleID)

        // Verify interoperability with macOS global defaults domain (`defaults read -g`)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = ["read", "-g", probeKey]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        try proc.run()
        proc.waitUntilExit()
        let defaultsOutput = String(
            data: pipe.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        )?.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(proc.terminationStatus == 0)
        #expect(defaultsOutput == NSFileViewerManager.fuzzyFinderBundleID)

        #expect(NSFileViewerManager.setAsDefaultFileViewer(false, preferenceKey: probeKey))
        #expect(NSFileViewerManager.currentFileViewer(preferenceKey: probeKey) == nil)
    }

    @Test("OnboardingStep progression and OnboardingPolicy launch rules behave deterministically")
    func onboardingStepAndLaunchPolicy() {
        #expect(OnboardingStep.welcome.isFirst)
        #expect(!OnboardingStep.welcome.isLast)
        #expect(OnboardingStep.welcome.previous == .welcome)
        #expect(OnboardingStep.welcome.next == .setup)
        #expect(OnboardingStep.setup.next == .ready)
        #expect(OnboardingStep.ready.isLast)
        #expect(OnboardingStep.ready.next == .ready)
        #expect(OnboardingStep.ready.previous == .setup)

        // First interactive launch presents onboarding
        #expect(OnboardingPolicy.shouldAutoPresent(hasCompleted: false, isLoginLaunch: false, openQuickPanelEnv: false, forceShowEnv: false))
        // Completed, background login, or quick-panel launch suppresses auto-presentation
        #expect(!OnboardingPolicy.shouldAutoPresent(hasCompleted: true, isLoginLaunch: false, openQuickPanelEnv: false, forceShowEnv: false))
        #expect(!OnboardingPolicy.shouldAutoPresent(hasCompleted: false, isLoginLaunch: true, openQuickPanelEnv: false, forceShowEnv: false))
        #expect(!OnboardingPolicy.shouldAutoPresent(hasCompleted: false, isLoginLaunch: false, openQuickPanelEnv: true, forceShowEnv: false))
        // Explicit env override always presents
        #expect(OnboardingPolicy.shouldAutoPresent(hasCompleted: true, isLoginLaunch: true, openQuickPanelEnv: true, forceShowEnv: true))

        #expect(OnboardingPolicy.parseInitialStep(from: nil) == .welcome)
        #expect(OnboardingPolicy.parseInitialStep(from: "1") == .setup)
        #expect(OnboardingPolicy.parseInitialStep(from: "2") == .ready)
        #expect(OnboardingPolicy.parseInitialStep(from: "99") == .welcome)
    }

    @Test("BackgroundPresencePolicy defaults to Raycast-style background mode and routes launches cleanly")
    func backgroundPresencePolicyDefaultsAndRouting() {
        #expect(BackgroundPresencePolicy.defaultShowInDock == false)
        #expect(BackgroundPresencePolicy.defaultShowInMenuBar == false)
        #expect(BackgroundPresencePolicy.presenceMode(showInDock: false) == .backgroundOnly)
        #expect(BackgroundPresencePolicy.presenceMode(showInDock: true) == .regularDockApp)

        // Login launch stays silent
        #expect(BackgroundPresencePolicy.launchAction(
            isLoginLaunch: true,
            hasCompletedOnboarding: true,
            showInDock: false,
            openPathEnv: false,
            openQuickPanelEnv: false
        ) == .staySilent)

        // First interactive launch waits for onboarding without flashing main window
        #expect(BackgroundPresencePolicy.launchAction(
            isLoginLaunch: false,
            hasCompletedOnboarding: false,
            showInDock: false,
            openPathEnv: false,
            openQuickPanelEnv: false
        ) == .staySilent)

        // Normal background relaunch opens Quick Panel like Raycast
        #expect(BackgroundPresencePolicy.launchAction(
            isLoginLaunch: false,
            hasCompletedOnboarding: true,
            showInDock: false,
            openPathEnv: false,
            openQuickPanelEnv: false
        ) == .showQuickPanel)

        // Dock-enabled app opens Main Window
        #expect(BackgroundPresencePolicy.launchAction(
            isLoginLaunch: false,
            hasCompletedOnboarding: true,
            showInDock: true,
            openPathEnv: false,
            openQuickPanelEnv: false
        ) == .showMainWindow)

        // Reopen routing
        #expect(BackgroundPresencePolicy.reopenAction(hasVisibleMainWindow: false, showInDock: false) == .showQuickPanel)
        #expect(BackgroundPresencePolicy.reopenAction(hasVisibleMainWindow: true, showInDock: false) == .showMainWindow)
        #expect(BackgroundPresencePolicy.reopenAction(hasVisibleMainWindow: false, showInDock: true) == .showMainWindow)
    }

    @Test("AppcastFormatter renders valid Sparkle 2 XML with EdDSA enclosure metadata")
    func appcastXMLFormatting() {
        let xml = AppcastFormatter.render(
            shortVersion: "0.2.7",
            buildVersion: "9",
            dmgDownloadURL: "https://github.com/akshat2474/fuzzyfinder/releases/download/v0.2.7/FuzzyFinder.dmg",
            edSignature: "abc123==",
            fileLengthBytes: 4_200_000,
            pubDateRFC2822: "Sat, 19 Dec 2026 09:00:00 +0000",
            releaseNotesURL: "https://github.com/akshat2474/fuzzyfinder/releases/tag/v0.2.7"
        )
        #expect(xml.contains("xmlns:sparkle=\"http://www.andymatuschak.org/xml-namespaces/sparkle\""))
        #expect(xml.contains("<sparkle:version>9</sparkle:version>"))
        #expect(xml.contains("<sparkle:shortVersionString>0.2.7</sparkle:shortVersionString>"))
        #expect(xml.contains("sparkle:edSignature=\"abc123==\""))
        #expect(xml.contains("length=\"4200000\""))
    }
}
