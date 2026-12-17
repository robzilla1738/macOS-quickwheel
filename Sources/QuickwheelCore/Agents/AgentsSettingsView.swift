import AppKit
import SwiftUI

/// Settings › Agents: connect agents (command, MCP, files) and review or undo
/// what they changed.
struct AgentsSettingsView: View {
    let service: ConfigurationService
    @ObservedObject var history: SettingsHistory

    @State private var installedURL = CommandLineTool.installedURL
    @State private var installError: String?
    @State private var copied: String?

    init(service: ConfigurationService) {
        self.service = service
        history = service.history
    }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    HStack(spacing: 8) {
                        if installedURL != nil {
                            Button("Remove", action: uninstall)
                        }
                        Button(installedURL == nil ? "Install" : "Reinstall", action: install)
                            .disabled(!CommandLineTool.isBundled)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("quickwheel command")
                        Text(commandStatus)
                            .font(.caption)
                            .foregroundStyle(installError == nil ? Color.secondary : Color.red)
                            .textSelection(.enabled)
                    }
                }

                copyRow(
                    "Prompt for your agent",
                    detail: "Paste into Claude Code, Cursor or any agent",
                    value: CommandLineTool.agentPrompt,
                    id: "prompt"
                )
            } header: {
                Text("Command line")
            }

            Section {
                copyRow("Claude Code", detail: CommandLineTool.mcpCommand, value: CommandLineTool.mcpCommand, id: "claude", monospaced: true)
                copyRow("Other clients", detail: "mcpServers JSON for Cursor, Claude Desktop and others", value: CommandLineTool.mcpJSON, id: "json")
            } header: {
                Text("MCP server")
            }

            Section {
                LabeledContent {
                    HStack(spacing: 8) {
                        Button("Agent Guide") {
                            NSWorkspace.shared.open(QuickwheelConfigurationFiles.agentGuideURL)
                        }
                        Button("Open Folder") {
                            NSWorkspace.shared.open(QuickwheelConfigurationFiles.directoryURL)
                        }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Configuration folder")
                        Text("Drop JSON in inbox/ · live config in active.quickwheel.json")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Files")
            }

            Section {
                if history.entries.isEmpty {
                    Text("Changes made by agents, imports and starter sets appear here.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(history.entries.prefix(8).enumerated()), id: \.element.id) { index, entry in
                        HistoryRow(entry: entry, isLatest: index == 0) {
                            service.undo()
                        }
                    }
                }
            } header: {
                Text("Recent changes")
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 600)
        .onAppear { installedURL = CommandLineTool.installedURL }
    }

    private var commandStatus: String {
        if let installError { return installError }
        if !CommandLineTool.isBundled { return "Not available in this build" }
        if let installedURL { return "Installed at \(installedURL.path)" }
        return "Links the command into \(CommandLineTool.candidateDirectories.first { FileManager.default.isWritableFile(atPath: $0.path) }?.path ?? "~/.local/bin")"
    }

    private func copyRow(_ title: String, detail: String, value: String, id: String, monospaced: Bool = false) -> some View {
        LabeledContent {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                copied = id
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if copied == id { copied = nil }
                }
            } label: {
                Text(copied == id ? "Copied" : "Copy")
                    .frame(minWidth: 52)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(monospaced ? .system(.caption, design: .monospaced) : .caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(value)
            }
        }
    }

    private func install() {
        do {
            installedURL = try CommandLineTool.install()
            installError = nil
        } catch {
            installError = error.localizedDescription
        }
    }

    private func uninstall() {
        do {
            try CommandLineTool.uninstall()
            installedURL = CommandLineTool.installedURL
            installError = nil
        } catch {
            installError = error.localizedDescription
        }
    }
}

private struct HistoryRow: View {
    let entry: SettingsHistoryEntry
    let isLatest: Bool
    let onUndo: () -> Void

    var body: some View {
        LabeledContent {
            if isLatest {
                Button("Undo", action: onUndo)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.source)
                    Text(entry.date.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(entry.changes.joined(separator: "\n"))
            }
        }
    }

    private var summary: String {
        guard let first = entry.changes.first else { return "" }
        return entry.changes.count > 1 ? "\(first) and \(entry.changes.count - 1) more" : first
    }
}
