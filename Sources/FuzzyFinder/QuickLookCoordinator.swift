import AppKit
import Foundation
import QuickLookThumbnailing
@preconcurrency import QuickLookUI
import SwiftUI

/// Coordinates the native macOS Quick Look panel (`QLPreviewPanel`) so pressing Spacebar
/// previews the currently selected file identically to Finder.
@MainActor
public final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    public static let shared = QuickLookCoordinator()

    private var previewURLs: [URL] = []

    public func updateSelection(_ urls: [URL]) {
        previewURLs = urls
        if let panel = QLPreviewPanel.shared(), panel.isVisible {
            panel.reloadData()
        }
    }

    public func togglePreview(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        previewURLs = urls
        guard let panel = QLPreviewPanel.shared() else { return }

        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.dataSource = self
            panel.delegate = self
            panel.reloadData()
            panel.makeKeyAndOrderFront(nil)
        }
    }

    public nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { previewURLs.count }
    }

    public nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let url: URL = MainActor.assumeIsolated {
            guard index >= 0 && index < previewURLs.count else {
                return URL(fileURLWithPath: "/")
            }
            return previewURLs[index]
        }
        return url as NSURL
    }
}

/// Generates a crisp Quick Look thumbnail or safe UTF-8 text preview without triggering iCloud downloads.
public struct FilePreviewContent: Sendable {
    public let textSnippet: String?
    public let thumbnail: NSImage?
    public let isCloudPlaceholder: Bool
    public let isBinary: Bool

    public static func load(for url: URL, isDirectory: Bool, isCloudPlaceholder: Bool) async -> FilePreviewContent {
        if isCloudPlaceholder {
            return FilePreviewContent(textSnippet: nil, thumbnail: nil, isCloudPlaceholder: true, isBinary: false)
        }

        if !isDirectory, let snippet = readSafeTextSnippet(url: url) {
            return FilePreviewContent(textSnippet: snippet, thumbnail: nil, isCloudPlaceholder: false, isBinary: false)
        }

        let thumb = await generateThumbnail(for: url, size: CGSize(width: 280, height: 220))
        return FilePreviewContent(textSnippet: nil, thumbnail: thumb, isCloudPlaceholder: false, isBinary: !isDirectory)
    }

    private static func readSafeTextSnippet(url: URL, maxBytes: Int = 24_576) -> String? {
        let nonTextExtensions: Set<String> = [
            "png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp", "ico", "icns",
            "pdf", "mp4", "mov", "mkv", "avi", "mp3", "wav", "m4a", "flac",
            "zip", "tar", "gz", "bz2", "xz", "7z", "dmg", "pkg", "iso", "app",
            "o", "a", "dylib", "so", "wasm", "class", "pyc", "sqlite", "db"
        ]
        if nonTextExtensions.contains(url.pathExtension.lowercased()) {
            return nil
        }

        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes), !data.isEmpty else { return nil }

        // Reject binary data containing NUL bytes
        if data.contains(0) { return nil }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    private static func generateThumbnail(for url: URL, size: CGSize) async -> NSImage? {
        let scale = await MainActor.run { NSScreen.main?.backingScaleFactor ?? 2.0 }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: size,
            scale: scale,
            representationTypes: .all
        )

        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                continuation.resume(returning: rep?.nsImage)
            }
        }
    }
}
