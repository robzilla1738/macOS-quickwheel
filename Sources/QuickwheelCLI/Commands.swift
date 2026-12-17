import AppKit
import Foundation

let directions = ["up", "down", "left", "right"]

/// The operations shared by the command line and the MCP server. Each returns
/// Quickwheel's response object.
struct Commands {
    let client = AppClient()
    var source: String

    func get(layer: Int?) throws -> JSONObject {
        let document = try client.currentConfiguration()
        guard let layer else { return document }
        try checkLayer(layer)
        let layers = (document["settings"] as? JSONObject)?["layers"] as? [JSONObject] ?? []
        guard layers.indices.contains(layer - 1) else { throw CLIError("Layer \(layer) is not in the configuration.") }
        return layers[layer - 1]
    }

    func set(layer: Int, direction: String, slot: Any) throws -> JSONObject {
        try checkLayer(layer)
        let direction = try checkDirection(direction)
        return try apply(["mode": "merge", "layers": ["\(layer)": [direction: slot]]], dryRun: false)
    }

    /// Puts an action in the next free slot (Quickwheel picks it, so
    /// concurrent adds never collide), or says where it already is.
    func add(action: JSONObject, layer: Int?) throws -> JSONObject {
        if let layer { try checkLayer(layer) }
        var request: JSONObject = ["op": "add", "source": source, "action": action]
        request["layer"] = layer
        return try client.send(request)
    }

    /// Adds an action as the next step of a slot, making a trigger pattern.
    func append(layer: Int, direction: String, action: JSONObject) throws -> JSONObject {
        let direction = try checkDirection(direction)
        let current = try get(layer: layer)[direction] as? JSONObject
        var steps = current?["steps"] as? [JSONObject] ?? []
        steps = steps.filter { ($0["kind"] as? String ?? "none") != "none" }
        steps.append(action)
        return try set(layer: layer, direction: direction, slot: ["steps": steps])
    }

    func clear(layer: Int, direction: String) throws -> JSONObject {
        try set(layer: layer, direction: direction, slot: NSNull())
    }

    func rename(layer: Int, name: String) throws -> JSONObject {
        try checkLayer(layer)
        return try apply(["mode": "merge", "layers": ["\(layer)": ["name": name]]], dryRun: false)
    }

    func apply(_ document: JSONObject, dryRun: Bool) throws -> JSONObject {
        var document = document
        if document["schemaVersion"] == nil { document["schemaVersion"] = 3 }
        return try client.send([
            "op": dryRun ? "validate" : "apply",
            "source": source,
            "document": document
        ])
    }

    func run(layer: Int, direction: String) throws -> JSONObject {
        try checkLayer(layer)
        return try client.send(["op": "run", "layer": layer, "direction": checkDirection(direction), "source": source])
    }

    func simple(_ op: String) throws -> JSONObject {
        try client.send(["op": op, "source": source])
    }

    // MARK: Building actions from flags

    /// Builds an action from `--shortcut cmd+k`, `--app Safari`, … plus
    /// optional `--title`, `--icon` and `--image`.
    static func action(from options: [String: String]) throws -> JSONObject {
        let kinds: [(flag: String, kind: String, field: String)] = [
            ("shortcut", "keyboardShortcut", "shortcutKey"),
            ("url", "openURL", "urlString"),
            ("app", "launchApp", "bundleIdentifier"),
            ("open", "openFile", "filePath"),
            ("reveal", "revealInFinder", "filePath"),
            ("shell", "shellCommand", "shellCommand"),
            ("applescript", "appleScript", "appleScript"),
            ("paste", "pasteText", "text")
        ]
        let given = kinds.filter { options[$0.flag] != nil }
        guard given.count == 1, let chosen = given.first, let value = options[chosen.flag] else {
            throw CLIError("Give exactly one of: \(kinds.map { "--\($0.flag)" }.joined(separator: ", ")).")
        }

        var action: JSONObject = ["kind": chosen.kind, chosen.field: value]
        var title = options["title"]

        switch chosen.flag {
        case "app":
            let app = try resolveApp(value)
            action["bundleIdentifier"] = app.bundleIdentifier
            title = title ?? app.name
        case "url":
            title = title ?? URL(string: value)?.host?.replacingOccurrences(of: "www.", with: "")
        case "open", "reveal":
            let path = (value as NSString).expandingTildeInPath
            action["filePath"] = path
            title = title ?? URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        default:
            break
        }

        if let title { action["title"] = title }
        if let icon = options["icon"] { action["iconName"] = icon }
        if let image = options["image"] { action["iconImagePath"] = (image as NSString).expandingTildeInPath }
        return action
    }

    /// Accepts a bundle identifier, a path to an .app, or an app name.
    static func resolveApp(_ value: String) throws -> (bundleIdentifier: String, name: String) {
        let workspace = NSWorkspace.shared
        let fileManager = FileManager.default

        // Titles use the app's file name, which is what people type; some apps
        // localize their display name to something else entirely.
        func describe(_ url: URL) -> (String, String)? {
            guard let identifier = Bundle(url: url)?.bundleIdentifier else { return nil }
            return (identifier, url.deletingPathExtension().lastPathComponent)
        }

        if value.hasSuffix(".app") || value.contains("/") {
            let url = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
            if let app = describe(url) { return app }
            throw CLIError("\(value) is not an app.")
        }

        if value.contains("."), !value.contains(" "), let url = workspace.urlForApplication(withBundleIdentifier: value) {
            return (value, describe(url)?.1 ?? value)
        }

        let folders = [
            "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
            "/System/Library/CoreServices", ("~/Applications" as NSString).expandingTildeInPath
        ]
        let candidates = folders.flatMap { folder -> [URL] in
            let urls = (try? fileManager.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? []
            return urls.filter { $0.pathExtension == "app" }
        }
        let wanted = value.lowercased()
        let exact = candidates.filter { $0.deletingPathExtension().lastPathComponent.lowercased() == wanted }
        let partial = candidates.filter { $0.deletingPathExtension().lastPathComponent.lowercased().contains(wanted) }

        if let url = exact.first ?? (partial.count == 1 ? partial.first : nil), let app = describe(url) {
            return app
        }
        if partial.count > 1 {
            let names = partial.prefix(6).map { $0.deletingPathExtension().lastPathComponent }
            throw CLIError("\"\(value)\" matches several apps: \(names.joined(separator: ", ")).")
        }
        if value.contains(".") {
            return (value, value)
        }
        throw CLIError("No app named \"\(value)\" found. Pass its bundle identifier or path instead.")
    }

    // MARK: Checks

    func checkLayer(_ layer: Int) throws {
        guard (1...9).contains(layer) else { throw CLIError("Layer must be 1–9, got \(layer).") }
    }

    func checkDirection(_ direction: String) throws -> String {
        let lowered = direction.lowercased()
        guard directions.contains(lowered) else { throw CLIError("Direction must be up, down, left or right, got \"\(direction)\".") }
        return lowered
    }
}

// MARK: Readable slot listing

enum SlotDescription {
    static func lines(for document: JSONObject) -> [String] {
        let layers = (document["settings"] as? JSONObject)?["layers"] as? [JSONObject] ?? []
        var lines: [String] = []
        for (index, layer) in layers.enumerated() {
            let configured = directions.compactMap { direction -> String? in
                guard let slot = layer[direction] as? JSONObject else { return nil }
                let steps = (slot["steps"] as? [JSONObject]) ?? [slot]
                let runnable = steps.filter { ($0["kind"] as? String ?? "none") != "none" }
                guard !runnable.isEmpty else { return nil }
                let text = runnable.map(describe).joined(separator: "  →  ")
                return "  \(direction.padding(toLength: 6, withPad: " ", startingAt: 0)) \(text)"
            }
            guard !configured.isEmpty else { continue }
            let name = layer["name"] as? String ?? "Layer \(index + 1)"
            lines.append(name == "Layer \(index + 1)" ? name : "Layer \(index + 1) · \(name)")
            lines += configured
        }
        return lines.isEmpty ? ["No slots are configured."] : lines
    }

    static func describe(_ action: JSONObject) -> String {
        let kind = action["kind"] as? String ?? "none"
        let detail: String = switch kind {
        case "keyboardShortcut": action["shortcutKey"] as? String ?? "key code \(action["shortcutKeyCode"] ?? "?")"
        case "openURL": action["urlString"] as? String ?? ""
        case "launchApp": action["bundleIdentifier"] as? String ?? ""
        case "openFile", "revealInFinder": action["filePath"] as? String ?? ""
        case "shellCommand": action["shellCommand"] as? String ?? ""
        case "appleScript": "AppleScript"
        case "pasteText": "paste \"\((action["text"] as? String ?? "").prefix(30))\""
        default: kind
        }
        let title = (action["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return title.map { "\($0) (\(detail))" } ?? detail
    }
}
