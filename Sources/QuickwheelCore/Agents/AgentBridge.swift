import Combine
import Foundation

/// File-based bridge for agents and the `quickwheel` command:
///
/// - `inbox/*.json` requests (or plain configuration documents) are applied
///   and answered in `outbox/<id>.json`, then removed.
/// - `active.quickwheel.json` always mirrors the live configuration; edits to
///   it are applied like any other document.
final class AgentBridge {
    private let service: ConfigurationService
    private let fileManager = FileManager.default
    private var watchers: [DispatchSourceFileSystemObject] = []
    private var settingsCancellable: AnyCancellable?
    private var pendingScan: DispatchWorkItem?
    /// What Quickwheel last wrote to the mirror, so its own writes are not
    /// mistaken for edits.
    private var lastWrittenMirror: Data?
    /// The last invalid mirror edit already reported, so it is reported once.
    private var lastRejectedMirror: Data?

    init(service: ConfigurationService) {
        self.service = service
    }

    deinit {
        watchers.forEach { $0.cancel() }
    }

    func start() {
        do {
            try QuickwheelConfigurationFiles.ensureDirectory()
        } catch {
            NSLog("Quickwheel could not create its configuration folder: \(error.localizedDescription)")
            return
        }

        try? Data("\(ProcessInfo.processInfo.processIdentifier)".utf8)
            .write(to: QuickwheelConfigurationFiles.processIDURL, options: .atomic)
        removeStaleResults()
        applyMirrorEditIfNeeded()
        writeMirror(service.settingsStore.settings)
        processInbox()

        settingsCancellable = service.settingsStore.$settings
            .dropFirst()
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] settings in
                self?.writeMirror(settings)
            }

        watch(QuickwheelConfigurationFiles.inboxURL)
        watch(QuickwheelConfigurationFiles.directoryURL)
    }

    // MARK: Watching

    private func watch(_ directory: URL) {
        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else {
            NSLog("Quickwheel could not watch \(directory.path)")
            return
        }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete],
            queue: .main
        )
        source.setEventHandler { [weak self] in self?.scheduleScan() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watchers.append(source)
    }

    private func scheduleScan(after delay: TimeInterval = 0.05) {
        pendingScan?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.applyMirrorEditIfNeeded()
            self?.processInbox()
        }
        pendingScan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: Inbox

    private func processInbox() {
        let urls = (try? fileManager.contentsOfDirectory(
            at: QuickwheelConfigurationFiles.inboxURL,
            includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        let requests = urls
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { creationDate($0) < creationDate($1) }

        for url in requests {
            guard let data = try? Data(contentsOf: url) else { continue }

            // A file still being written by a non-atomic writer: try again shortly.
            if (try? JSONSerialization.jsonObject(with: data)) == nil, isRecentlyModified(url) {
                scheduleScan(after: 0.3)
                continue
            }

            let fallbackID = url.deletingPathExtension().lastPathComponent
            let response = handleRequest(data, fallbackID: fallbackID)
            // Readers of active.quickwheel.json see the change before the answer arrives.
            writeMirror(service.settingsStore.settings)
            writeResult(response, name: Self.safeFileName(response.id, fallback: fallbackID))
            try? fileManager.removeItem(at: url)
        }
    }

    /// Handles a request envelope (`{"op": ...}`) or a bare configuration document.
    func handleRequest(_ data: Data, fallbackID: String) -> AgentResponse {
        guard
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let op = object["op"] as? String
        else {
            return service.apply(data, source: "inbox/\(fallbackID).json", id: fallbackID)
        }

        let id = (object["id"] as? String)?.nonEmpty ?? fallbackID
        let source = (object["source"] as? String)?.nonEmpty ?? "An agent"

        switch op {
        case "apply", "validate":
            guard
                let document = object["document"],
                JSONSerialization.isValidJSONObject(document),
                let documentData = try? JSONSerialization.data(withJSONObject: document)
            else {
                return AgentResponse(id: id, op: op, ok: false, message: "\(op) needs a \"document\" object.")
            }
            let dryRun = op == "validate" || (object["dryRun"] as? Bool ?? false)
            return service.apply(documentData, source: source, dryRun: dryRun, id: id)

        case "add":
            guard let action = object["action"] as? [String: Any] else {
                return AgentResponse(id: id, op: op, ok: false, message: "add needs an \"action\" object.")
            }
            return service.add(action: action, layer: object["layer"] as? Int, source: source, id: id)

        case "undo":
            return service.undo(id: id)

        case "run":
            guard
                let layer = object["layer"] as? Int,
                let rawDirection = object["direction"] as? String,
                let direction = WheelDirection(rawValue: rawDirection.lowercased())
            else {
                return AgentResponse(id: id, op: op, ok: false, message: "run needs \"layer\" (1–9) and \"direction\" (up, down, left, right).")
            }
            return service.run(layerNumber: layer, direction: direction, id: id)

        case "status":
            return service.status(id: id)

        case "history":
            return service.historyResponse(id: id)

        default:
            return AgentResponse(id: id, op: op, ok: false, message: "Unknown op \"\(op)\"; use add, apply, validate, undo, run, status or history.")
        }
    }

    private func writeResult(_ response: AgentResponse, name: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(response) else { return }
        let url = QuickwheelConfigurationFiles.outboxURL.appendingPathComponent("\(name).json")
        try? data.write(to: url, options: [.atomic])
    }

    private func removeStaleResults() {
        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
        let urls = (try? fileManager.contentsOfDirectory(
            at: QuickwheelConfigurationFiles.outboxURL,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        for url in urls where modificationDate(url) < cutoff {
            try? fileManager.removeItem(at: url)
        }
    }

    // MARK: Mirror

    private func writeMirror(_ settings: QuickwheelSettings) {
        guard let data = try? QuickwheelConfigurationCodec.encodeDocument(
            settings: settings,
            name: "Active Quickwheel Configuration"
        ) else { return }

        let url = QuickwheelConfigurationFiles.activeConfigurationURL
        lastWrittenMirror = data
        guard (try? Data(contentsOf: url)) != data else { return }
        do {
            try data.write(to: url, options: [.atomic])
        } catch {
            NSLog("Quickwheel could not write \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// Applies `active.quickwheel.json` when someone other than Quickwheel
    /// changed it, including while Quickwheel was not running.
    private func applyMirrorEditIfNeeded() {
        let url = QuickwheelConfigurationFiles.activeConfigurationURL
        guard
            let data = try? Data(contentsOf: url),
            data != lastWrittenMirror,
            data != lastRejectedMirror
        else { return }

        if lastWrittenMirror != nil, (try? JSONSerialization.jsonObject(with: data)) == nil, isRecentlyModified(url) {
            scheduleScan(after: 0.3)
            return
        }

        let response = service.apply(data, source: url.lastPathComponent, id: "active.quickwheel")
        if response.applied || !response.ok {
            writeResult(response, name: "active.quickwheel")
        }
        if response.ok {
            lastRejectedMirror = nil
            writeMirror(service.settingsStore.settings)
        } else {
            lastRejectedMirror = data
        }
    }

    // MARK: Helpers

    private func creationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }

    private func modificationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    private func isRecentlyModified(_ url: URL) -> Bool {
        Date().timeIntervalSince(modificationDate(url)) < 2
    }

    static func safeFileName(_ value: String, fallback: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let cleaned = String(value.unicodeScalars.filter { allowed.contains($0) }).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return cleaned.isEmpty ? fallback : String(cleaned.prefix(120))
    }
}
