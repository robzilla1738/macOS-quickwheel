import Foundation

/// Installs the bundled `quickwheel` command as a symlink on the person's PATH.
enum CommandLineTool {
    static let name = "quickwheel"

    static var bundledURL: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(name)")
    }

    static var isBundled: Bool {
        FileManager.default.isExecutableFile(atPath: bundledURL.path)
    }

    /// Folders tried in order: Homebrew's (on PATH for most developers and
    /// writable without admin rights), then ~/.local/bin.
    static var candidateDirectories: [URL] {
        [
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin")
        ]
    }

    /// Where the command is linked to this app, if anywhere.
    static var installedURL: URL? {
        candidateDirectories
            .map { $0.appendingPathComponent(name) }
            .first { link in
                guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) else { return false }
                return URL(fileURLWithPath: destination).resolvingSymlinksInPath().path == bundledURL.resolvingSymlinksInPath().path
            }
    }

    static var mcpCommand: String {
        "claude mcp add quickwheel -- \(shellQuoted(bundledURL.path)) mcp"
    }

    static var mcpJSON: String {
        """
        {
          "mcpServers": {
            "quickwheel": {
              "command": "\(bundledURL.path)",
              "args": ["mcp"]
            }
          }
        }
        """
    }

    static var agentPrompt: String {
        "Set up my Quickwheel radial menu. Run `\(installedURL == nil ? bundledURL.path : name) guide` to learn how, look at what I have with `list`, then ask me what I want on it."
    }

    @discardableResult
    static func install() throws -> URL {
        let fileManager = FileManager.default
        let directory = candidateDirectories.first { fileManager.isWritableFile(atPath: $0.path) }
            ?? candidateDirectories[candidateDirectories.count - 1]
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let link = directory.appendingPathComponent(name)
        if (try? fileManager.destinationOfSymbolicLink(atPath: link.path)) != nil {
            try fileManager.removeItem(at: link)
        } else if fileManager.fileExists(atPath: link.path) {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: link.path])
        }
        try fileManager.createSymbolicLink(at: link, withDestinationURL: bundledURL)
        return link
    }

    static func uninstall() throws {
        if let installedURL {
            try FileManager.default.removeItem(at: installedURL)
        }
    }

    private static func shellQuoted(_ path: String) -> String {
        path.contains(" ") ? "\"\(path)\"" : path
    }
}
