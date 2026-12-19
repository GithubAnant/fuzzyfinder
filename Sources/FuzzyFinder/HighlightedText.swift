import AppKit
import SwiftUI

/// Renders text with fuzzy-matched character indices highlighted in accent color.
/// Fast-paths plain `Text` when `matchedIndices` is empty so window resizing allocates zero `AttributedString`s.
struct HighlightedText: View, Equatable {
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

    nonisolated static func == (lhs: HighlightedText, rhs: HighlightedText) -> Bool {
        lhs.text == rhs.text &&
        lhs.matchedIndices == rhs.matchedIndices &&
        lhs.baseColor == rhs.baseColor
    }

    var body: some View {
        if matchedIndices.isEmpty {
            Text(text)
                .font(font)
                .foregroundStyle(baseColor)
                .lineLimit(1)
                .truncationMode(.middle)
        } else {
            Text(buildAttributedString())
                .font(font)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func buildAttributedString() -> AttributedString {
        let normalized = text.precomposedStringWithCanonicalMapping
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
