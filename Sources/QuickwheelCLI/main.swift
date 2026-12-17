import Foundation

let usage = """
quickwheel — configure the Quickwheel radial menu

USAGE
  quickwheel get [--layer N]             Print the current configuration (JSON)
  quickwheel list                        Show configured slots
  quickwheel add ACTION [--layer N]      Put an action in the next free slot
  quickwheel set L DIR ACTION [OPTIONS]  Set a slot (L = layer 1–9, DIR = up|down|left|right)
  quickwheel clear L DIR                 Empty a slot
  quickwheel name L NAME                 Rename a layer
  quickwheel apply FILE|-                Apply a configuration document (merge by default)
  quickwheel validate FILE|-             Check a document without applying it
  quickwheel undo                        Undo the last change made outside the settings window
  quickwheel run L DIR                   Fire a slot
  quickwheel history                     Changes that can be undone
  quickwheel status                      App, permission and gesture status
  quickwheel schema                      JSON schema for configuration documents
  quickwheel guide                       Instructions for agents
  quickwheel mcp                         Run as an MCP server over stdio

EXAMPLES
  quickwheel add --app Safari
  quickwheel add --shortcut cmd+shift+4 --title "Screenshot" --icon camera.viewfinder
  quickwheel add --url https://github.com/notifications --title "GitHub Inbox"
  quickwheel set 2 up --shell "open -a Terminal ~/Code" --title "Code folder"

ACTIONS (one per add or set)
  --shortcut cmd+shift+p   --url https://…   --app Safari|com.apple.Safari|/path/App.app
  --open PATH   --reveal PATH   --shell "cmd"   --applescript "script"   --paste "text"

OPTIONS
  --title TEXT   --icon SF_SYMBOL   --image PATH   --append (add as the slot's next step)
  --source NAME  who is making the change (shown with Undo)
  --json         print Quickwheel's full JSON response
"""

struct Arguments {
    var positional: [String] = []
    var options: [String: String] = [:]
    var flags: Set<String> = []

    static let valueOptions: Set = [
        "shortcut", "url", "app", "open", "reveal", "shell", "applescript", "paste",
        "title", "icon", "image", "source", "layer"
    ]

    init(_ arguments: ArraySlice<String>) throws {
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            guard argument.hasPrefix("--"), argument.count > 2 else {
                positional.append(argument)
                continue
            }
            var name = String(argument.dropFirst(2))
            var inlineValue: String?
            if let equals = name.firstIndex(of: "=") {
                inlineValue = String(name[name.index(after: equals)...])
                name = String(name[..<equals])
            }
            if Self.valueOptions.contains(name) {
                guard let value = inlineValue ?? iterator.next() else { throw CLIError("--\(name) needs a value.") }
                options[name] = value
            } else {
                flags.insert(name)
            }
        }
    }

    func int(_ index: Int, _ label: String) throws -> Int {
        guard positional.indices.contains(index) else { throw CLIError("Missing \(label).") }
        guard let value = Int(positional[index]) else { throw CLIError("\(label.capitalized) must be a number, got \"\(positional[index])\".") }
        return value
    }

    func string(_ index: Int, _ label: String) throws -> String {
        guard positional.indices.contains(index) else { throw CLIError("Missing \(label).") }
        return positional[index]
    }
}

func readDocument(_ path: String) throws -> JSONObject {
    let data = path == "-"
        ? FileHandle.standardInput.readDataToEndOfFile()
        : try Data(contentsOf: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
    guard let object = (try? JSONSerialization.jsonObject(with: data)) as? JSONObject else {
        throw CLIError("\(path == "-" ? "stdin" : path) is not a JSON object.")
    }
    return object
}

func printJSON(_ object: Any) {
    let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    if let data = try? JSONSerialization.data(withJSONObject: object, options: options) {
        print(String(decoding: data, as: UTF8.self))
    }
}

/// Prints a response for people, or as JSON with `--json`. Returns the exit code.
func report(_ response: JSONObject, json: Bool) -> Int32 {
    let ok = response["ok"] as? Bool ?? false
    if json {
        printJSON(response)
        return ok ? 0 : 1
    }

    if let message = response["message"] as? String, !message.isEmpty {
        print(message)
    }
    for change in response["changes"] as? [String] ?? [] {
        print("  • \(change)")
    }
    for (label, key) in [("error", "errors"), ("warning", "warnings")] {
        for issue in response[key] as? [JSONObject] ?? [] {
            let path = issue["path"] as? String ?? ""
            let message = issue["message"] as? String ?? ""
            FileHandle.standardError.write(Data("  \(label): \(path.isEmpty ? "" : "\(path): ")\(message)\n".utf8))
        }
    }
    if let status = response["status"] as? JSONObject {
        func text(_ value: Any?) -> String {
            switch value {
            case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID(): number.boolValue ? "yes" : "no"
            case let array as [Any]: array.map { "\($0)" }.joined(separator: ", ")
            case let value?: "\(value)"
            case nil: ""
            }
        }
        let rows: [(String, String)] = [
            ("Version", "version"), ("Enabled", "enabled"), ("Trigger", "trigger"),
            ("Accessibility", "accessibilityGranted"), ("Gesture active", "gestureActive"),
            ("Layers in use", "layersInUse"), ("Undo available", "undoAvailable"), ("Folder", "configurationFolder")
        ]
        for (label, key) in rows {
            print("  \(label.padding(toLength: 15, withPad: " ", startingAt: 0)) \(text(status[key]))")
        }
    }
    for item in response["history"] as? [JSONObject] ?? [] {
        print("  \(item["date"] ?? "")  \(item["source"] ?? "")")
        for change in item["changes"] as? [String] ?? [] {
            print("      \(change)")
        }
    }
    return ok ? 0 : 1
}

func runCommand() throws -> Int32 {
    let arguments = try Arguments(CommandLine.arguments.dropFirst())
    guard let command = arguments.positional.first else {
        print(usage)
        return arguments.flags.contains("help") || arguments.flags.contains("h") ? 0 : 64
    }

    let json = arguments.flags.contains("json")
    let commands = Commands(source: arguments.options["source"] ?? "Quickwheel CLI")
    var parsed = arguments
    parsed.positional = Array(arguments.positional.dropFirst())

    switch command {
    case "get":
        printJSON(try commands.get(layer: arguments.options["layer"].flatMap(Int.init)))
        return 0

    case "list", "ls":
        let document = try commands.client.currentConfiguration()
        if json {
            printJSON(document)
        } else {
            SlotDescription.lines(for: document).forEach { print($0) }
        }
        return 0

    case "add":
        let action = try Commands.action(from: arguments.options)
        return report(try commands.add(action: action, layer: arguments.options["layer"].flatMap(Int.init)), json: json)

    case "set":
        let layer = try parsed.int(0, "layer")
        let direction = try parsed.string(1, "direction")
        let action = try Commands.action(from: arguments.options)
        let response = arguments.flags.contains("append")
            ? try commands.append(layer: layer, direction: direction, action: action)
            : try commands.set(layer: layer, direction: direction, slot: action)
        return report(response, json: json)

    case "clear":
        return report(try commands.clear(layer: parsed.int(0, "layer"), direction: parsed.string(1, "direction")), json: json)

    case "name", "rename":
        let name = parsed.positional.dropFirst().joined(separator: " ")
        guard !name.isEmpty else { throw CLIError("Missing layer name.") }
        return report(try commands.rename(layer: parsed.int(0, "layer"), name: name), json: json)

    case "apply", "validate":
        let document = try readDocument(parsed.string(0, "file (or - for stdin)"))
        let dryRun = command == "validate" || arguments.flags.contains("dry-run")
        return report(try commands.apply(document, dryRun: dryRun), json: json)

    case "undo", "status", "history":
        return report(try commands.simple(command), json: json)

    case "run":
        return report(try commands.run(layer: parsed.int(0, "layer"), direction: parsed.string(1, "direction")), json: json)

    case "schema":
        print(try commands.client.readFolderFile("quickwheel-config.schema.json"), terminator: "")
        return 0

    case "guide":
        print(try commands.client.readFolderFile("AGENTS.md"))
        return 0

    case "mcp":
        var server = MCPServer(defaultSource: arguments.options["source"])
        server.run()
        return 0

    case "help":
        print(usage)
        return 0

    default:
        throw CLIError("Unknown command \"\(command)\". Run quickwheel help.")
    }
}

do {
    exit(try runCommand())
} catch {
    FileHandle.standardError.write(Data("quickwheel: \(error)\n".utf8))
    exit(1)
}
