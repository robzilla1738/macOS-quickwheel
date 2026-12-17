import AppKit

/// Explains why a step will not do what the user expects, if anything.
enum ActionValidation {
    static func issue(for action: QuickwheelAction) -> String? {
        switch action.kind {
        case .none:
            return nil

        case .openURL:
            let value = action.urlString.trimmedForQuickwheel
            if value.isEmpty { return "Enter a URL." }
            guard let url = URL(string: value), url.scheme?.isEmpty == false else {
                return "Not a valid URL. Include a scheme like https://."
            }
            return nil

        case .openFile, .revealInFinder:
            let path = action.filePath.trimmedForQuickwheel
            if path.isEmpty { return "Choose a file or folder." }
            return FileManager.default.fileExists(atPath: expandedPath(path)) ? nil : "Nothing exists at this path."

        case .launchApp:
            let bundleID = action.bundleIdentifier.trimmedForQuickwheel
            if bundleID.isEmpty { return "Choose an app." }
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) == nil
                ? "No installed app has the ID \(bundleID)."
                : nil

        case .shellCommand:
            return action.shellCommand.trimmedForQuickwheel.isEmpty ? "Enter a command." : nil

        case .appleScript:
            return action.appleScript.trimmedForQuickwheel.isEmpty ? "Enter a script." : nil

        case .pasteText:
            return action.text.isEmpty ? "Enter the text to paste." : nil

        case .keyboardShortcut:
            let shortcut = action.shortcutKey.trimmedForQuickwheel
            guard shortcut.isEmpty || QuickwheelShortcutParser.parse(shortcut) != nil else {
                return "Can't read the shortcut “\(shortcut)”. Record it again."
            }
            return nil
        }
    }

    static func slotHasIssue(_ slot: QuickwheelSlot) -> Bool {
        slot.steps.contains { issue(for: $0) != nil }
    }

    static func expandedPath(_ path: String) -> String {
        (path as NSString).expandingTildeInPath
    }
}
