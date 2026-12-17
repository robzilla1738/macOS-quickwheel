import Foundation

/// A Model Context Protocol server over stdio (newline-delimited JSON-RPC),
/// exposing Quickwheel's configuration as tools.
struct MCPServer {
    private static let supportedProtocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    var defaultSource: String?
    private var commands = Commands(source: "MCP client")

    init(defaultSource: String?) {
        self.defaultSource = defaultSource
        if let defaultSource { commands.source = defaultSource }
    }

    mutating func run() {
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            guard
                let data = line.data(using: .utf8),
                let message = (try? JSONSerialization.jsonObject(with: data)) as? JSONObject
            else {
                send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
                continue
            }
            if let reply = handle(message) {
                send(reply)
            }
        }
    }

    private mutating func handle(_ message: JSONObject) -> JSONObject? {
        let method = message["method"] as? String ?? ""
        let params = message["params"] as? JSONObject ?? [:]
        guard let id = message["id"] else { return nil } // notification

        func result(_ value: Any) -> JSONObject { ["jsonrpc": "2.0", "id": id, "result": value] }
        func failure(_ code: Int, _ text: String) -> JSONObject {
            ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": text]]
        }

        switch method {
        case "initialize":
            if defaultSource == nil, let client = (params["clientInfo"] as? JSONObject)?["name"] as? String {
                commands.source = Self.readableName(client)
            }
            let requested = params["protocolVersion"] as? String ?? ""
            return result([
                "protocolVersion": Self.supportedProtocolVersions.contains(requested) ? requested : Self.supportedProtocolVersions[0],
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "quickwheel", "title": "Quickwheel", "version": Self.version],
                "instructions": Self.instructions
            ])
        case "ping":
            return result([:] as JSONObject)
        case "tools/list":
            return result(["tools": Self.tools])
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let arguments = params["arguments"] as? JSONObject ?? [:]
            return result(callTool(name, arguments))
        default:
            return failure(-32601, "Method not found: \(method)")
        }
    }

    private func callTool(_ name: String, _ arguments: JSONObject) -> JSONObject {
        do {
            let response: Any
            switch name {
            case "quickwheel_get_config":
                response = try commands.get(layer: arguments["layer"] as? Int)
            case "quickwheel_list_slots":
                response = SlotDescription.lines(for: try commands.client.currentConfiguration()).joined(separator: "\n")
            case "quickwheel_add":
                guard let action = arguments["action"] as? JSONObject else { throw CLIError("Pass \"action\".") }
                response = try commands.add(action: action, layer: arguments["layer"] as? Int)
            case "quickwheel_set_slot":
                let slot: Any
                if let steps = arguments["steps"] as? [JSONObject] {
                    slot = ["steps": steps]
                } else if let action = arguments["action"] as? JSONObject {
                    slot = action
                } else {
                    throw CLIError("Pass \"action\" (one action) or \"steps\" (1–4 actions).")
                }
                response = try commands.set(layer: int(arguments, "layer"), direction: string(arguments, "direction"), slot: slot)
            case "quickwheel_clear_slot":
                response = try commands.clear(layer: int(arguments, "layer"), direction: string(arguments, "direction"))
            case "quickwheel_rename_layer":
                response = try commands.rename(layer: int(arguments, "layer"), name: string(arguments, "name"))
            case "quickwheel_apply_config":
                guard let document = arguments["document"] as? JSONObject else { throw CLIError("Pass \"document\".") }
                response = try commands.apply(document, dryRun: arguments["dryRun"] as? Bool ?? false)
            case "quickwheel_undo":
                response = try commands.simple("undo")
            case "quickwheel_run_slot":
                response = try commands.run(layer: int(arguments, "layer"), direction: string(arguments, "direction"))
            case "quickwheel_status":
                response = try commands.simple("status")
            case "quickwheel_guide":
                response = try commands.client.readFolderFile("AGENTS.md")
            default:
                throw CLIError("Unknown tool \(name).")
            }

            let isError = ((response as? JSONObject)?["ok"] as? Bool) == false
            return ["content": [["type": "text", "text": Self.text(response)]], "isError": isError]
        } catch {
            return ["content": [["type": "text", "text": "\(error)"]], "isError": true]
        }
    }

    private func int(_ arguments: JSONObject, _ key: String) throws -> Int {
        if let value = arguments[key] as? Int { return value }
        if let value = (arguments[key] as? String).flatMap(Int.init) { return value }
        throw CLIError("Pass \"\(key)\" as a number.")
    }

    private func string(_ arguments: JSONObject, _ key: String) throws -> String {
        guard let value = arguments[key] as? String, !value.isEmpty else { throw CLIError("Pass \"\(key)\".") }
        return value
    }

    private func send(_ message: JSONObject) {
        guard let data = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
        FileHandle.standardOutput.write(data + Data("\n".utf8))
    }

    private static func text(_ value: Any) -> String {
        if let string = value as? String { return string }
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: options) else { return "\(value)" }
        return String(decoding: data, as: UTF8.self)
    }

    /// "claude-code" → "Claude Code".
    static func readableName(_ client: String) -> String {
        client
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private static var version: String {
        guard let appURL = AppClient.appURL, let bundle = Bundle(url: appURL) else { return "dev" }
        return bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private static let instructions = """
    Quickwheel is the person's radial menu: hold a modifier, click, flick up/down/left/right. It has 9 layers \
    of 4 slots. To add one shortcut ("make a Safari shortcut"), call quickwheel_add: it picks the next free slot \
    and returns how to trigger it, which you should tell the person. For a placed slot or a whole set, read the \
    wheel with quickwheel_list_slots first, ask before replacing slots the person already uses, and prefer an \
    empty layer. Every change shows the person a notice with Undo; quickwheel_undo reverts the last one.
    """

    private static let layerProperty: JSONObject = ["type": "integer", "minimum": 1, "maximum": 9, "description": "Layer number, 1–9."]
    private static let directionProperty: JSONObject = ["type": "string", "enum": directions]

    private static let actionSchema: JSONObject = [
        "type": "object",
        "description": "A Quickwheel action. Set kind and its field: keyboardShortcut→shortcutKey (e.g. cmd+shift+p), openURL→urlString, launchApp→bundleIdentifier, openFile/revealInFinder→filePath, shellCommand→shellCommand, appleScript→appleScript, pasteText→text. Optional: title, iconName (SF Symbol; omit for app/file actions to use the real icon), iconImagePath.",
        "properties": [
            "kind": ["type": "string", "enum": ["keyboardShortcut", "openURL", "launchApp", "openFile", "revealInFinder", "shellCommand", "appleScript", "pasteText", "none"]],
            "title": ["type": "string"],
            "iconName": ["type": "string"],
            "iconImagePath": ["type": "string"],
            "shortcutKey": ["type": "string"],
            "urlString": ["type": "string"],
            "bundleIdentifier": ["type": "string"],
            "filePath": ["type": "string"],
            "shellCommand": ["type": "string"],
            "appleScript": ["type": "string"],
            "text": ["type": "string"]
        ] as JSONObject,
        "required": ["kind"]
    ]

    private static func tool(_ name: String, _ title: String, _ description: String, _ properties: JSONObject = [:], required: [String] = [], readOnly: Bool = false, destructive: Bool = false) -> JSONObject {
        [
            "name": name,
            "title": title,
            "description": description,
            "inputSchema": ["type": "object", "properties": properties, "required": required, "additionalProperties": false] as JSONObject,
            "annotations": ["readOnlyHint": readOnly, "destructiveHint": destructive, "idempotentHint": readOnly, "openWorldHint": false]
        ]
    }

    private static let tools: [JSONObject] = [
        tool("quickwheel_list_slots", "List slots", "Readable list of every configured slot, by layer.", readOnly: true),
        tool("quickwheel_get_config", "Get configuration", "The full configuration document, or one layer.", ["layer": layerProperty], readOnly: true),
        tool(
            "quickwheel_add", "Add shortcut",
            "Add an action to the wheel in the next free slot (or the next free slot on `layer`). Use this when the person asks for a new shortcut and doesn't say where. Returns where it went and how to trigger it. If the same action is already on the wheel, it says where instead of adding a copy.",
            ["action": actionSchema, "layer": layerProperty],
            required: ["action"]
        ),
        tool(
            "quickwheel_set_slot", "Set slot",
            "Set one slot to an action, or to 1–4 steps that run in turn on each trigger (e.g. start/stop toggles). Validated before applying.",
            [
                "layer": layerProperty,
                "direction": directionProperty,
                "action": actionSchema,
                "steps": ["type": "array", "items": actionSchema, "minItems": 1, "maxItems": 4] as JSONObject
            ],
            required: ["layer", "direction"],
            destructive: true
        ),
        tool("quickwheel_clear_slot", "Clear slot", "Empty one slot.", ["layer": layerProperty, "direction": directionProperty], required: ["layer", "direction"], destructive: true),
        tool("quickwheel_rename_layer", "Rename layer", "Name a layer (shown on the wheel).", ["layer": layerProperty, "name": ["type": "string"] as JSONObject], required: ["layer", "name"]),
        tool(
            "quickwheel_apply_config", "Apply configuration document",
            "Apply a configuration document (schemaVersion 3). mode \"merge\" (default) changes only what it names; layers is an object keyed \"1\"–\"9\"; a slot set to null is cleared. Use dryRun to validate. See quickwheel_guide for the format.",
            ["document": ["type": "object"] as JSONObject, "dryRun": ["type": "boolean"] as JSONObject],
            required: ["document"],
            destructive: true
        ),
        tool("quickwheel_undo", "Undo last change", "Revert the most recent change made outside the settings window."),
        tool("quickwheel_run_slot", "Run slot", "Fire a slot's next step now.", ["layer": layerProperty, "direction": directionProperty], required: ["layer", "direction"]),
        tool("quickwheel_status", "Status", "Version, enabled state, trigger, Accessibility permission and layers in use.", readOnly: true),
        tool("quickwheel_guide", "Guide", "The full guide to Quickwheel's configuration format and actions.", readOnly: true)
    ]
}
