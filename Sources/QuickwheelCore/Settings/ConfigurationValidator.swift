import AppKit
import Foundation

struct ConfigurationIssue: Codable, Equatable {
    enum Severity: String, Codable {
        case error
        case warning
    }

    var severity: Severity
    var path: String
    var message: String

    static func error(_ path: String, _ message: String) -> ConfigurationIssue {
        ConfigurationIssue(severity: .error, path: path, message: message)
    }

    static func warning(_ path: String, _ message: String) -> ConfigurationIssue {
        ConfigurationIssue(severity: .warning, path: path, message: message)
    }

    var description: String {
        path.isEmpty ? message : "\(path): \(message)"
    }
}

/// Checks configuration documents before they are applied. Structural checks
/// run on the raw JSON (unknown keys, bad enum values, too many steps) so the
/// messages point at what was written; semantic checks run on the actions a
/// document actually changes.
enum ConfigurationValidator {
    // MARK: Structure

    static func structuralIssues(in data: Data) -> [ConfigurationIssue] {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return [.error("", "not valid JSON")]
        }
        guard let document = root as? [String: Any] else {
            return [.error("", "expected a JSON object")]
        }

        var issues: [ConfigurationIssue] = []
        let isBareSettings = Set(document.keys).isDisjoint(with: Keys.document) && !Set(document.keys).isDisjoint(with: Keys.settings)
        if isBareSettings {
            checkSettings(document, path: "", issues: &issues)
            return issues
        }

        checkKeys(document, allowed: Keys.document, path: "", issues: &issues)
        if let version = document["schemaVersion"] as? Int, version > QuickwheelConfigurationDocument.currentSchemaVersion {
            issues.append(.warning("schemaVersion", "\(version) is newer than this Quickwheel understands (\(QuickwheelConfigurationDocument.currentSchemaVersion)); update Quickwheel"))
        }
        checkEnum(document["mode"], allowed: QuickwheelConfigurationImportMode.allCases.map(\.rawValue), path: "mode", issues: &issues)
        if let settings = document["settings"] as? [String: Any] {
            checkSettings(settings, path: "settings", issues: &issues)
        }
        if let slots = document["slots"] as? [String: Any] {
            checkLayer(slots, path: "slots", issues: &issues)
        }
        if let layers = document["layers"] {
            checkLayers(layers, path: "layers", issues: &issues)
        }
        return issues
    }

    private static func checkSettings(_ settings: [String: Any], path: String, issues: inout [ConfigurationIssue]) {
        checkKeys(settings, allowed: Keys.settings, path: path, issues: &issues)
        checkEnum(settings["triggerModifier"], allowed: TriggerModifier.allCases.map(\.rawValue), path: join(path, "triggerModifier"), issues: &issues)
        checkRange(settings["deadZoneRadius"], 12...120, path: join(path, "deadZoneRadius"), issues: &issues)
        checkRange(settings["overlaySize"], 144...260, path: join(path, "overlaySize"), issues: &issues)
        for direction in WheelDirection.allCases {
            if let slot = settings[direction.rawValue] {
                checkSlot(slot, path: join(path, direction.rawValue), issues: &issues)
            }
        }
        if let layers = settings["layers"] {
            checkLayers(layers, path: join(path, "layers"), issues: &issues)
        }
    }

    private static func checkLayers(_ layers: Any, path: String, issues: inout [ConfigurationIssue]) {
        if let array = layers as? [Any] {
            if array.count > QuickwheelSettings.layerCount {
                issues.append(.error(path, "has \(array.count) layers; Quickwheel has \(QuickwheelSettings.layerCount)"))
            }
            for (index, layer) in array.enumerated() {
                guard let layer = layer as? [String: Any] else {
                    issues.append(.error("\(path)[\(index)]", "expected a layer object"))
                    continue
                }
                checkLayer(layer, path: "\(path)[\(index)]", issues: &issues)
            }
        } else if let object = layers as? [String: Any] {
            for (key, layer) in object {
                let layerPath = "\(path).\(key)"
                guard let number = Int(key), (1...QuickwheelSettings.layerCount).contains(number) else {
                    issues.append(.error(layerPath, "layer keys must be 1–\(QuickwheelSettings.layerCount)"))
                    continue
                }
                guard let layer = layer as? [String: Any] else {
                    issues.append(.error(layerPath, "expected a layer object"))
                    continue
                }
                checkLayer(layer, path: layerPath, issues: &issues)
            }
        } else {
            issues.append(.error(path, "expected an array or an object keyed 1–\(QuickwheelSettings.layerCount)"))
        }
    }

    private static func checkLayer(_ layer: [String: Any], path: String, issues: inout [ConfigurationIssue]) {
        checkKeys(layer, allowed: Keys.layer, path: path, issues: &issues)
        if let number = layer["layer"] as? Int, !(1...QuickwheelSettings.layerCount).contains(number) {
            issues.append(.error(join(path, "layer"), "layer \(number) does not exist; use 1–\(QuickwheelSettings.layerCount)"))
        }
        for direction in WheelDirection.allCases {
            if let slot = layer[direction.rawValue] {
                checkSlot(slot, path: join(path, direction.rawValue), issues: &issues)
            }
        }
    }

    private static func checkSlot(_ slot: Any, path: String, issues: inout [ConfigurationIssue]) {
        if slot is NSNull { return }
        guard let object = slot as? [String: Any] else {
            issues.append(.error(path, "expected an action object, {\"steps\": [...]}, or null"))
            return
        }
        guard let steps = object["steps"] else {
            checkAction(object, path: path, issues: &issues)
            return
        }

        checkKeys(object, allowed: Keys.slot, path: path, issues: &issues)
        guard let stepArray = steps as? [Any], !stepArray.isEmpty else {
            issues.append(.error(join(path, "steps"), "expected 1–\(QuickwheelSlot.maxSteps) actions"))
            return
        }
        if stepArray.count > QuickwheelSlot.maxSteps {
            issues.append(.warning(join(path, "steps"), "has \(stepArray.count) steps; only the first \(QuickwheelSlot.maxSteps) are kept"))
        }
        for (index, step) in stepArray.enumerated() {
            guard let action = step as? [String: Any] else {
                issues.append(.error("\(path).steps[\(index)]", "expected an action object"))
                continue
            }
            checkAction(action, path: "\(path).steps[\(index)]", issues: &issues)
        }
    }

    private static func checkAction(_ action: [String: Any], path: String, issues: inout [ConfigurationIssue]) {
        checkKeys(action, allowed: Keys.action, path: path, issues: &issues)
        checkEnum(action["kind"], allowed: ActionKind.allCases.map(\.rawValue), path: join(path, "kind"), issues: &issues)
        if let shortcut = action["shortcutKey"] as? String,
           !shortcut.trimmedForQuickwheel.isEmpty,
           QuickwheelShortcutParser.parse(shortcut) == nil {
            issues.append(.error(join(path, "shortcutKey"), "can't read \"\(shortcut)\"; use a form like cmd+shift+p, ctrl+space or keyCode:123"))
        }
    }

    private static func checkKeys(_ object: [String: Any], allowed: Set<String>, path: String, issues: inout [ConfigurationIssue]) {
        for key in object.keys.sorted() where !allowed.contains(key) {
            var message = "unknown key"
            if let suggestion = closest(to: key, in: allowed) {
                message += "; did you mean \"\(suggestion)\"?"
            }
            issues.append(.warning(join(path, key), message))
        }
    }

    private static func checkEnum(_ value: Any?, allowed: [String], path: String, issues: inout [ConfigurationIssue]) {
        guard let value else { return }
        guard let string = value as? String else {
            issues.append(.error(path, "expected one of \(allowed.joined(separator: ", "))"))
            return
        }
        guard !allowed.contains(string) else { return }
        var message = "\"\(string)\" is not valid"
        if let suggestion = closest(to: string, in: Set(allowed)) {
            message += "; did you mean \"\(suggestion)\"?"
        } else {
            message += "; use one of \(allowed.joined(separator: ", "))"
        }
        issues.append(.error(path, message))
    }

    private static func checkRange(_ value: Any?, _ range: ClosedRange<Double>, path: String, issues: inout [ConfigurationIssue]) {
        guard let number = value as? Double, !range.contains(number) else { return }
        issues.append(.warning(path, "\(number) is outside \(Int(range.lowerBound))–\(Int(range.upperBound)) and will be clamped"))
    }

    private static func join(_ path: String, _ key: String) -> String {
        path.isEmpty ? key : "\(path).\(key)"
    }

    /// The closest allowed spelling, ignoring case, `_` and `-`, when it is a
    /// plausible typo.
    static func closest(to key: String, in candidates: Set<String>) -> String? {
        func normalized(_ value: String) -> String {
            value.lowercased().filter { $0 != "_" && $0 != "-" }
        }
        let target = normalized(key)
        if let alias = commonAliases[target], candidates.contains(alias) {
            return alias
        }
        let prefixed = candidates.filter {
            let candidate = normalized($0)
            return target.count >= 4 && (candidate.hasPrefix(target) || target.hasPrefix(candidate))
        }
        if prefixed.count == 1 {
            return prefixed.first
        }
        let scored = candidates.map { ($0, editDistance(target, normalized($0))) }
        guard let best = scored.min(by: { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }) else { return nil }
        return best.1 <= max(2, target.count / 3) ? best.0 : nil
    }

    /// Names agents commonly guess, mapped to the real key.
    private static let commonAliases: [String: String] = [
        "url": "urlString", "link": "urlString", "href": "urlString",
        "path": "filePath", "file": "filePath",
        "bundleid": "bundleIdentifier", "app": "bundleIdentifier", "appid": "bundleIdentifier",
        "command": "shellCommand", "cmd": "shellCommand", "shell": "shellCommand",
        "script": "appleScript", "applescript": "appleScript",
        "icon": "iconName", "symbol": "iconName", "sfsymbol": "iconName", "image": "iconImagePath",
        "label": "title", "name": "title",
        "keys": "shortcutKey", "hotkey": "shortcutKey", "keycombo": "shortcutKey",
        "type": "kind", "action": "kind",
        "paste": "text", "string": "text"
    ]

    private static func editDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs), b = Array(rhs)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)
                )
            }
            previous = current
        }
        return previous[b.count]
    }

    private enum Keys {
        static let document: Set = ["$schema", "schemaVersion", "name", "source", "mode", "settings", "slots", "layers"]
        static let settings: Set = [
            "isEnabled", "triggerModifier", "menuBarSymbolName", "centerSymbolName", "deadZoneRadius",
            "overlaySize", "showOverlayLabels", "layers", "up", "down", "left", "right"
        ]
        static let layer: Set = ["id", "layer", "name", "up", "down", "left", "right"]
        static let slot: Set = ["id", "steps"]
        static let action: Set = [
            "id", "title", "iconName", "iconImagePath", "kind", "urlString", "filePath", "bundleIdentifier",
            "shellCommand", "appleScript", "text", "shortcutKey", "shortcut", "shortcutKeyCode", "shortcutModifiers"
        ]
    }

    // MARK: Semantics

    /// Problems with the actions a change introduces. Unrunnable actions are
    /// errors; things that may be fine on another Mac (a missing app or file)
    /// are warnings.
    static func semanticIssues(for changes: [ConfigurationChange], in settings: QuickwheelSettings) -> [ConfigurationIssue] {
        changes.flatMap { change -> [ConfigurationIssue] in
            guard case .slot(let layerIndex, let direction) = change.target else { return [] }
            let slot = settings.slot(layerIndex: layerIndex, direction: direction)
            let slotPath = "layers.\(layerIndex + 1).\(direction.rawValue)"
            return slot.steps.enumerated().flatMap { index, action in
                issues(for: action, path: slot.steps.count > 1 ? "\(slotPath).steps[\(index)]" : slotPath)
            }
        }
    }

    static func issues(for action: QuickwheelAction, path: String) -> [ConfigurationIssue] {
        var issues: [ConfigurationIssue] = []

        switch action.kind {
        case .none:
            break
        case .openURL:
            let value = action.urlString.trimmedForQuickwheel
            if value.isEmpty {
                issues.append(.error(path, "openURL needs urlString"))
            } else if URL(string: value)?.scheme == nil {
                issues.append(.error(path, "\"\(value)\" is not a URL with a scheme (https://, raycast://…)"))
            }
        case .openFile, .revealInFinder:
            let value = action.filePath.trimmedForQuickwheel
            if value.isEmpty {
                issues.append(.error(path, "\(action.kind.rawValue) needs filePath"))
            } else if !FileManager.default.fileExists(atPath: (value as NSString).expandingTildeInPath) {
                issues.append(.warning(path, "\(value) does not exist on this Mac"))
            }
        case .launchApp:
            let value = action.bundleIdentifier.trimmedForQuickwheel
            if value.isEmpty {
                issues.append(.error(path, "launchApp needs bundleIdentifier"))
            } else if NSWorkspace.shared.urlForApplication(withBundleIdentifier: value) == nil {
                issues.append(.warning(path, "no app with bundle identifier \(value) is installed"))
            }
        case .shellCommand:
            if action.shellCommand.trimmedForQuickwheel.isEmpty {
                issues.append(.error(path, "shellCommand needs shellCommand"))
            }
        case .appleScript:
            if action.appleScript.trimmedForQuickwheel.isEmpty {
                issues.append(.error(path, "appleScript needs appleScript"))
            }
        case .pasteText:
            if action.text.isEmpty {
                issues.append(.error(path, "pasteText needs text"))
            }
        case .keyboardShortcut:
            if !action.isRunnable {
                issues.append(.error(path, "shortcutKey \"\(action.shortcutKey)\" can't be read"))
            }
        }

        let symbol = action.iconName.trimmedForQuickwheel
        if !symbol.isEmpty, NSImage(systemSymbolName: symbol, accessibilityDescription: nil) == nil {
            issues.append(.warning(path, "\"\(symbol)\" is not an SF Symbol; a default icon is shown"))
        }
        if !action.iconImagePath.trimmedForQuickwheel.isEmpty,
           QuickwheelIconStore.image(forIconPath: action.iconImagePath) == nil {
            issues.append(.warning(path, "iconImagePath \(action.iconImagePath) could not be loaded"))
        }
        return issues
    }
}
