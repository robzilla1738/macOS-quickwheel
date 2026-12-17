import Foundation

/// A `quickwheel` skill for local coding agents, so "make a Safari shortcut
/// for Quickwheel" works from any folder. The skill lives in
/// `~/.agents/skills` (read by Codex, OpenCode and others) and is linked
/// into Claude Code's and Cursor's skill folders when those agents are set up.
enum AgentSkill {
    static let name = "quickwheel"

    struct Agent {
        let name: String
        let skillsDirectory: URL
    }

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    static var skillURL: URL { home.appendingPathComponent(".agents/skills/\(name)", isDirectory: true) }
    private static var skillFileURL: URL { skillURL.appendingPathComponent("SKILL.md") }

    /// Agents whose skill folders get a link, when the agent is set up here.
    private static var linkedAgents: [(name: String, root: String)] {
        [("Claude Code", ".claude"), ("Cursor", ".cursor")]
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: skillFileURL.path)
    }

    /// Agents the installed skill reaches.
    static var reachedAgents: [String] {
        guard isInstalled else { return [] }
        let linked = linkedAgents.filter { agent in
            let link = home.appendingPathComponent("\(agent.root)/skills/\(name)")
            return (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil
        }
        return ["Codex"] + linked.map(\.name)
    }

    static func install(commandPath: String) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: skillURL, withIntermediateDirectories: true)
        try Data(markdown(commandPath: commandPath).utf8).write(to: skillFileURL, options: .atomic)

        for agent in linkedAgents where fileManager.fileExists(atPath: home.appendingPathComponent(agent.root).path) {
            let skills = home.appendingPathComponent("\(agent.root)/skills", isDirectory: true)
            let link = skills.appendingPathComponent(name)
            try fileManager.createDirectory(at: skills, withIntermediateDirectories: true)
            if (try? fileManager.destinationOfSymbolicLink(atPath: link.path)) != nil {
                try fileManager.removeItem(at: link)
            } else if fileManager.fileExists(atPath: link.path) {
                continue // Someone's own quickwheel skill: leave it alone.
            }
            try fileManager.createSymbolicLink(at: link, withDestinationURL: skillURL)
        }
    }

    static func uninstall() throws {
        let fileManager = FileManager.default
        for agent in linkedAgents {
            let link = home.appendingPathComponent("\(agent.root)/skills/\(name)")
            if let destination = try? fileManager.destinationOfSymbolicLink(atPath: link.path),
               URL(fileURLWithPath: destination).standardizedFileURL == skillURL.standardizedFileURL {
                try fileManager.removeItem(at: link)
            }
        }
        if isInstalled {
            try fileManager.removeItem(at: skillURL)
        }
    }

    /// Keeps an installed skill current when the app moves or updates.
    static func refreshIfInstalled(commandPath: String) {
        guard isInstalled else { return }
        let current = try? String(contentsOf: skillFileURL, encoding: .utf8)
        let latest = markdown(commandPath: commandPath)
        if current != latest {
            try? Data(latest.utf8).write(to: skillFileURL, options: .atomic)
        }
    }

    static func markdown(commandPath: String) -> String {
        """
        ---
        name: quickwheel
        description: Add, change or remove shortcuts on the person's Quickwheel radial menu (macOS menu-bar app). Use when they ask to make, add, put or bind a shortcut, app, URL, command or action on Quickwheel or "the wheel", or to see what is on it.
        ---

        # Quickwheel

        Quickwheel is a radial menu: hold a modifier key, click, flick up/down/left/right. It has 9 layers of
        4 slots. Change it only through its command, which validates every change and shows the person a
        notice with Undo. Never edit its preferences or files directly.

        Command: `\(commandPath)` (also `quickwheel` if it is on PATH). It starts Quickwheel if needed.
        Pass `--source "<your name>"` (for example "Claude Code") so the notice says who made the change.

        ## Add a shortcut

        ```sh
        quickwheel add --app Safari --source "Claude Code"
        quickwheel add --shortcut cmd+shift+4 --title "Screenshot" --icon camera.viewfinder --source "Claude Code"
        quickwheel add --url https://github.com/notifications --title "GitHub Inbox" --source "Claude Code"
        ```

        `add` puts it in the next free slot and prints where it went and how to trigger it. Tell the person
        that line. If the same action is already on the wheel, it says where instead of adding a copy.

        One action per call:

        | Flag | Does |
        | --- | --- |
        | `--app NAME` | Opens an app (name, bundle id or path). The wheel shows the app's own icon. |
        | `--shortcut KEYS` | Presses keys: `cmd+shift+p`, `ctrl+space`, `option+left`, `cmd+f12` |
        | `--url URL` | Opens a link or app URL scheme (`raycast://…`, `spokenly://…`) |
        | `--open PATH` / `--reveal PATH` | Opens a file or folder, or shows it in Finder |
        | `--shell "CMD"` | Runs a command with zsh |
        | `--applescript "SCRIPT"` | Runs AppleScript |
        | `--paste "TEXT"` | Pastes text |

        Optional: `--title TEXT` (label on the wheel), `--icon SF_SYMBOL` (not for apps), `--layer N` (only
        that layer).

        ## Other commands

        ```sh
        quickwheel list                          # what is on the wheel now
        quickwheel set 2 up --app Cursor         # a specific slot (replaces it; check list first)
        quickwheel set 3 right --url spokenly://toggle --title Stop --append   # extra step: a toggle
        quickwheel clear 2 up
        quickwheel name 2 Coding
        quickwheel undo                          # revert the last change
        quickwheel guide                         # full format, for whole layouts via `apply`
        ```

        Ask before replacing a slot that is already in use. If a command fails, read its error: it names
        the field and usually the fix.
        """
    }
}
