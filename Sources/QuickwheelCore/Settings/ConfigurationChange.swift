import Foundation

/// One user-visible difference between two configurations, e.g.
/// "Layer 2 · Up: Inline Edit (⌘K)".
struct ConfigurationChange: Equatable {
    enum Target: Equatable {
        case global(String)
        case layerName(Int)
        case slot(layer: Int, direction: WheelDirection)
    }

    var target: Target
    var description: String

    /// Differences from `old` to `new`, globals first, then layers in order.
    static func differences(from old: QuickwheelSettings, to new: QuickwheelSettings) -> [ConfigurationChange] {
        var changes: [ConfigurationChange] = []

        func global<T: Equatable>(_ keyPath: KeyPath<QuickwheelSettings, T>, _ name: String, _ describe: (T) -> String) {
            guard old[keyPath: keyPath] != new[keyPath: keyPath] else { return }
            changes.append(ConfigurationChange(target: .global(name), description: "\(name): \(describe(new[keyPath: keyPath]))"))
        }

        global(\.isEnabled, "Enabled") { $0 ? "on" : "off" }
        global(\.triggerModifier, "Trigger") { $0.shortcutDescription }
        global(\.deadZoneRadius, "Dead zone") { "\(Int($0)) pt" }
        global(\.overlaySize, "Wheel size") { "\(Int($0)) pt" }
        global(\.showOverlayLabels, "Slot labels") { $0 ? "shown" : "hidden" }
        global(\.menuBarSymbolName, "Menu bar icon") { $0 }
        global(\.centerSymbolName, "Center icon") { $0 }

        for index in new.layers.indices {
            let newLayer = new.layers[index]
            let oldLayer = old.layers.indices.contains(index) ? old.layers[index] : WheelLayer()

            if oldLayer.name != newLayer.name {
                changes.append(ConfigurationChange(
                    target: .layerName(index),
                    description: "Layer \(index + 1) renamed to \(newLayer.name)"
                ))
            }

            for direction in WheelDirection.allCases {
                let oldSlot = oldLayer.slot(for: direction)
                let newSlot = newLayer.slot(for: direction)
                guard !oldSlot.hasSameContent(as: newSlot) else { continue }
                changes.append(ConfigurationChange(
                    target: .slot(layer: index, direction: direction),
                    description: "Layer \(index + 1) · \(direction.displayName): \(newSlot.changeSummary(fallback: direction))"
                ))
            }
        }

        return changes
    }
}

extension QuickwheelSlot {
    /// Compares what a slot does, ignoring identities.
    func hasSameContent(as other: QuickwheelSlot) -> Bool {
        steps.count == other.steps.count && zip(steps, other.steps).allSatisfy { $0.hasSameContent(as: $1) }
    }

    func changeSummary(fallback direction: WheelDirection) -> String {
        guard isRunnable || steps.count > 1 else { return "cleared" }
        let parts = steps.map { $0.changeSummary(fallback: direction) }
        return parts.count == 1 ? parts[0] : parts.joined(separator: " → ")
    }
}

extension QuickwheelAction {
    func hasSameContent(as other: QuickwheelAction) -> Bool {
        var lhs = self
        var rhs = other
        lhs.id = rhs.id
        if lhs.kind != .keyboardShortcut {
            lhs.shortcutKeyCode = rhs.shortcutKeyCode
            lhs.shortcutModifiers = rhs.shortcutModifiers
        }
        rhs.id = lhs.id
        return lhs == rhs
    }

    /// "Inline Edit (⌘K)", "Safari (com.apple.Safari)".
    func changeSummary(fallback direction: WheelDirection) -> String {
        guard kind != .none else { return "empty" }
        let title = self.title.trimmedForQuickwheel
        let detail = kind == .keyboardShortcut ? shortcutSymbols : summary
        if title.isEmpty { return detail.isEmpty ? kind.displayName : "\(kind.displayName): \(detail)" }
        guard !detail.isEmpty, detail != title else { return title }
        return "\(title) (\(detail))"
    }

    /// ⌃⌥⇧⌘K style rendering of the shortcut.
    var shortcutSymbols: String {
        var symbols = ""
        if shortcutModifiers.contains(.control) { symbols += "⌃" }
        if shortcutModifiers.contains(.option) { symbols += "⌥" }
        if shortcutModifiers.contains(.shift) { symbols += "⇧" }
        if shortcutModifiers.contains(.command) { symbols += "⌘" }
        let key = QuickwheelShortcutParser.normalizedDisplayName(keyCode: shortcutKeyCode, modifiers: [])
        return symbols + (key.count == 1 ? key.uppercased() : key.capitalized)
    }
}

extension QuickwheelAction {
    /// Same kind doing the same thing (app, link, file, keys, command or
    /// text), whatever the title or icon.
    func hasSameTarget(as other: QuickwheelAction) -> Bool {
        guard kind == other.kind else { return false }
        func same(_ lhs: String, _ rhs: String) -> Bool {
            let lhs = lhs.trimmedForQuickwheel
            return !lhs.isEmpty && lhs.caseInsensitiveCompare(rhs.trimmedForQuickwheel) == .orderedSame
        }
        switch kind {
        case .none: return false
        case .launchApp: return same(bundleIdentifier, other.bundleIdentifier)
        case .openURL: return same(urlString, other.urlString)
        case .openFile, .revealInFinder:
            return same((filePath as NSString).expandingTildeInPath, (other.filePath as NSString).expandingTildeInPath)
        case .keyboardShortcut: return shortcutKeyCode == other.shortcutKeyCode && shortcutModifiers == other.shortcutModifiers
        case .shellCommand: return same(shellCommand, other.shellCommand)
        case .appleScript: return same(appleScript, other.appleScript)
        case .pasteText: return same(text, other.text)
        }
    }
}
