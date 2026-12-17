import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum FileDrop {
    /// Loads the first file URL from dropped items and delivers it on the main queue.
    static func loadFirstURL(from providers: [NSItemProvider], _ completion: @escaping (URL) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }

        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL? = switch item {
            case let data as Data: URL(dataRepresentation: data, relativeTo: nil)
            case let url as URL: url
            default: nil
            }
            guard let url else { return }
            DispatchQueue.main.async { completion(url) }
        }
        return true
    }

    static func choose(title: String, types: [UTType], allowsDirectories: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = allowsDirectories
        panel.allowsMultipleSelection = false
        if !types.isEmpty { panel.allowedContentTypes = types }
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// Wraps a view with the system drop-target highlight.
struct DropHighlight: ViewModifier {
    let isTargeted: Bool

    func body(content: Content) -> some View {
        content.overlay(
            RoundedRectangle(cornerRadius: Metrics.Radius.control, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(isTargeted ? 1 : 0)
                .allowsHitTesting(false)
        )
    }
}
