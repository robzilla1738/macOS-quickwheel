import AppKit
import Foundation

/// Picks the picture for an action. In order: a custom image, the app's own
/// icon for app actions, then (when no symbol was chosen) the icon of the
/// file or of the app that handles a custom URL scheme. `nil` means "draw the
/// SF Symbol from `symbolName`".
enum QuickwheelActionIconResolver {
    static func image(for action: QuickwheelAction) -> NSImage? {
        if !action.iconImagePath.trimmedForQuickwheel.isEmpty,
           let customImage = QuickwheelIconStore.image(forIconPath: action.iconImagePath) {
            return customImage
        }

        if action.kind == .launchApp {
            return appURL(for: action).map { workspaceIcon(forFile: $0.path) }
        }

        guard action.iconName.trimmedForQuickwheel.isEmpty else {
            return nil
        }

        switch action.kind {
        case .openFile, .revealInFinder:
            let path = expandedPath(action.filePath.trimmedForQuickwheel)
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
                return nil
            }
            return workspaceIcon(forFile: path)

        case .openURL:
            return handlerAppURL(for: action.urlString).map { workspaceIcon(forFile: $0.path) }

        default:
            return nil
        }
    }

    static func symbolName(for action: QuickwheelAction, fallback direction: WheelDirection) -> String {
        QuickwheelSymbol.validatedName(
            action.resolvedSymbol(fallback: direction),
            fallback: direction.symbolName
        )
    }

    static func appURL(for action: QuickwheelAction) -> URL? {
        let bundleIdentifier = action.bundleIdentifier.trimmedForQuickwheel
        guard !bundleIdentifier.isEmpty else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    /// Custom schemes (raycast://, spokenly://) show the app that opens them.
    /// Web links keep their symbol rather than borrowing the browser's icon.
    private static func handlerAppURL(for urlString: String) -> URL? {
        guard
            let url = URL(string: urlString.trimmedForQuickwheel),
            let scheme = url.scheme?.lowercased(),
            !["http", "https", "file", "mailto"].contains(scheme)
        else {
            return nil
        }
        return NSWorkspace.shared.urlForApplication(toOpen: url)
    }

    private static func workspaceIcon(forFile path: String) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: path)
        let preparedImage = (image.copy() as? NSImage) ?? image
        preparedImage.size = NSSize(width: 32, height: 32)
        return preparedImage
    }

    private static func expandedPath(_ path: String) -> String {
        guard path.hasPrefix("~/") else {
            return path
        }

        let homeDirectory = FileManager.default.homeDirectoryForCurrentUser.path
        return homeDirectory + String(path.dropFirst())
    }
}
