import Combine
import Foundation

struct SettingsHistoryEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var source: String
    var changes: [String]
    /// The configuration before this change; restoring it undoes the change.
    var previousSettings: QuickwheelSettings
}

/// Undo stack for changes made outside the settings window (agents, the CLI,
/// imports, starter sets). Persisted so an agent's change can be undone after
/// a relaunch, and readable by agents at `history.json`.
final class SettingsHistory: ObservableObject {
    static let limit = 25

    @Published private(set) var entries: [SettingsHistoryEntry]
    private let fileURL: URL?

    /// Pass `nil` to keep history in memory only.
    init(fileURL: URL?) {
        self.fileURL = fileURL
        entries = fileURL.flatMap(Self.load) ?? []
    }

    var latest: SettingsHistoryEntry? { entries.first }

    func record(source: String, changes: [String], previousSettings: QuickwheelSettings, date: Date = Date()) {
        entries.insert(
            SettingsHistoryEntry(date: date, source: source, changes: changes, previousSettings: previousSettings),
            at: 0
        )
        if entries.count > Self.limit {
            entries.removeLast(entries.count - Self.limit)
        }
        save()
    }

    func popLatest() -> SettingsHistoryEntry? {
        guard !entries.isEmpty else { return nil }
        let entry = entries.removeFirst()
        save()
        return entry
    }

    private func save() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(entries).write(to: fileURL, options: [.atomic])
        } catch {
            NSLog("Quickwheel could not save history: \(error.localizedDescription)")
        }
    }

    private static func load(from url: URL) -> [SettingsHistoryEntry]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode([SettingsHistoryEntry].self, from: data)
    }
}
