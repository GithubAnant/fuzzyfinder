import AppKit
import SwiftUI

/// Renders text with fuzzy-matched character indices subtly emphasized in the system accent color.
struct HighlightedText: View {
    let text: String
    let matchedIndices: [Int]
    let baseColor: Color
    let font: Font

    init(
        text: String,
        matchedIndices: [Int],
        baseColor: Color = .primary,
        font: Font = .system(size: 13)
    ) {
        self.text = text
        self.matchedIndices = matchedIndices
        self.baseColor = baseColor
        self.font = font
    }

    var body: some View {
        Text(attributedString)
            .font(font)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private var attributedString: AttributedString {
        let normalized = text.precomposedStringWithCanonicalMapping
        guard !matchedIndices.isEmpty else {
            var plain = AttributedString(normalized)
            plain.foregroundColor = baseColor
            return plain
        }

        let indexSet = Set(matchedIndices)
        var result = AttributedString()
        for (idx, char) in normalized.enumerated() {
            var segment = AttributedString(String(char))
            if indexSet.contains(idx) {
                segment.foregroundColor = .accentColor
                segment.font = font.bold()
            } else {
                segment.foregroundColor = baseColor
            }
            result.append(segment)
        }
        return result
    }
}

/// Cached macOS file icon view using `NSWorkspace.shared.icon(forFile:)`.
struct FileIconView: View {
    let path: String
    let size: CGFloat

    var body: some View {
        Image(nsImage: iconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }

    private var iconImage: NSImage {
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: size, height: size)
        return icon
    }
}

/// Native macOS Share Sheet button (`NSSharingServicePicker`) for AirDrop, Mail, Messages, etc.
struct ShareButton: NSViewRepresentable {
    let urls: [URL]

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Share") ?? NSImage(),
            target: context.coordinator,
            action: #selector(Coordinator.showPicker(_:))
        )
        button.bezelStyle = .accessoryBarAction
        button.toolTip = "Share"
        button.sendAction(on: .leftMouseDown)
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.urls = urls
        nsView.isEnabled = !urls.isEmpty
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(urls: urls)
    }

    final class Coordinator: NSObject {
        var urls: [URL]

        init(urls: [URL]) {
            self.urls = urls
        }

        @MainActor @objc func showPicker(_ sender: NSButton) {
            guard !urls.isEmpty else { return }
            let picker = NSSharingServicePicker(items: urls)
            picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}
