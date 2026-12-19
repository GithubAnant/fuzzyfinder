import AppKit
import Foundation

public enum FileOperationError: Error, LocalizedError, Sendable {
    case invalidName(String)
    case destinationExists(URL)
    case missingItem(URL)

    public var errorDescription: String? {
        switch self {
        case .invalidName(let reason):
            return "Invalid filename: \(reason)"
        case .destinationExists(let url):
            return "An item named '\(url.lastPathComponent)' already exists."
        case .missingItem(let url):
            return "Item does not exist: \(url.path)"
        }
    }
}

public enum FileOperations {
    @MainActor
    public static func openItem(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    @MainActor
    public static func applicationsForOpening(_ url: URL) -> [URL] {
        NSWorkspace.shared.urlsForApplications(toOpen: url)
            .sorted { $0.deletingPathExtension().lastPathComponent < $1.deletingPathExtension().lastPathComponent }
    }

    @MainActor
    public static func openItem(_ url: URL, withApplication appURL: URL) {
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config)
    }

    @MainActor
    public static func revealInFinder(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @MainActor
    public static func copyPathToPasteboard(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(url.path, forType: .string)
    }

    @MainActor
    public static func copyFilesToPasteboard(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }

    @MainActor
    public static func openInTerminal(_ url: URL) {
        var isDir: ObjCBool = false
        let targetDir: URL
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            targetDir = url
        } else {
            targetDir = url.deletingLastPathComponent()
        }

        let terminalURL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([targetDir], withApplicationAt: terminalURL, configuration: config)
    }

    public static func moveToTrash(_ url: URL) throws -> URL? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw FileOperationError.missingItem(url)
        }
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }

    public static func renameItem(at url: URL, to rawName: String) throws -> URL {
        let newName = try validateItemName(rawName)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw FileOperationError.missingItem(url)
        }
        let destination = url.deletingLastPathComponent().appendingPathComponent(newName)
        if destination.standardizedFileURL == url.standardizedFileURL {
            return url
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            throw FileOperationError.destinationExists(destination)
        }
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }

    public static func duplicateItem(at url: URL) throws -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw FileOperationError.missingItem(url)
        }
        let destination = nextAvailableDuplicateURL(for: url)
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    public static func createFolder(in directory: URL, named rawName: String) throws -> URL {
        let name = try validateItemName(rawName)
        let destination = directory.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            throw FileOperationError.destinationExists(destination)
        }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        return destination
    }

    public static func validateItemName(_ rawName: String) throws -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw FileOperationError.invalidName("Name cannot be empty.")
        }
        guard !trimmed.contains("/") && !trimmed.contains(":") && !trimmed.contains("\0") else {
            throw FileOperationError.invalidName("Name cannot contain '/', ':', or null characters.")
        }
        guard trimmed != "." && trimmed != ".." else {
            throw FileOperationError.invalidName("Reserved directory name.")
        }
        return trimmed
    }

    public static func nextAvailableDuplicateURL(for url: URL) -> URL {
        let parent = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let stem = ext.isEmpty ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        let fm = FileManager.default

        for attempt in 1...9999 {
            let suffix = attempt == 1 ? " copy" : " copy \(attempt)"
            let candidateName = ext.isEmpty ? "\(stem)\(suffix)" : "\(stem)\(suffix).\(ext)"
            let candidate = parent.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return parent.appendingPathComponent("\(stem) copy \(UUID().uuidString)")
    }
}

/// Manages macOS's `NSFileViewer` global preference so apps calling "Reveal in Finder"
/// can optionally launch FuzzyFinder instead of Finder.
public enum NSFileViewerManager {
    public static let fuzzyFinderBundleID = "com.akshat2474.FuzzyFinder"

    public static func setArguments(bundleID: String = fuzzyFinderBundleID) -> [String] {
        ["write", "-g", "NSFileViewer", "-string", bundleID]
    }

    public static func resetArguments() -> [String] {
        ["delete", "-g", "NSFileViewer"]
    }

    public static func currentFileViewer() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["read", "-g", "NSFileViewer"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == true ? nil : value
        } catch {
            return nil
        }
    }

    public static func isFuzzyFinderDefault() -> Bool {
        currentFileViewer() == fuzzyFinderBundleID
    }

    @discardableResult
    public static func setAsDefaultFileViewer(_ enabled: Bool) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = enabled ? setArguments() : resetArguments()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
