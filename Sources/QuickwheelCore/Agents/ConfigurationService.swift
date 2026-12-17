import Combine
import Foundation

/// The reply to an agent request, written to `outbox/<id>.json`.
struct AgentResponse: Encodable, Equatable {
    var id: String
    var op: String
    var ok: Bool
    var applied = false
    var message: String
    var changes: [String] = []
    var errors: [ConfigurationIssue] = []
    var warnings: [ConfigurationIssue] = []
    var status: AgentStatus?
    var history: [AgentHistoryItem]?
    var slot: SlotLocation?
}

struct SlotLocation: Encodable, Equatable {
    var layer: Int
    var direction: String
}

struct AgentStatus: Encodable, Equatable {
    var version: String
    var enabled: Bool
    var trigger: String
    var accessibilityGranted: Bool
    var gestureActive: Bool
    var configurationFolder: String
    var layersInUse: [Int]
    var undoAvailable: Bool
}

struct AgentHistoryItem: Encodable, Equatable {
    var date: Date
    var source: String
    var changes: [String]
}

/// A change made outside the settings window, announced so the person can
/// see it and undo it.
struct ExternalChange {
    var source: String
    var changes: [String]
    var issues: [String] = []
    var canUndo: Bool

    var failed: Bool { changes.isEmpty && !issues.isEmpty }
}

/// Applies configuration changes from agents, the CLI, files and menus with
/// validation, history and undo, so every outside change goes through one path.
final class ConfigurationService {
    let settingsStore: SettingsStore
    let history: SettingsHistory
    let externalChanges = PassthroughSubject<ExternalChange, Never>()
    var statusProvider: () -> (accessibilityGranted: Bool, gestureActive: Bool) = { (false, false) }

    private let actionRunner: ActionRunner

    init(settingsStore: SettingsStore, history: SettingsHistory, actionRunner: ActionRunner) {
        self.settingsStore = settingsStore
        self.history = history
        self.actionRunner = actionRunner
    }

    // MARK: Applying

    func apply(_ data: Data, source: String, dryRun: Bool = false, id: String = UUID().uuidString) -> AgentResponse {
        let evaluation = ConfigurationEngine.evaluate(data, current: settingsStore.settings)
        let source = evaluation.document?.source?.trimmedForQuickwheel.nonEmpty ?? source
        var response = AgentResponse(
            id: id,
            op: dryRun ? "validate" : "apply",
            ok: evaluation.errors.isEmpty,
            message: "",
            changes: evaluation.changes.map(\.description),
            errors: evaluation.errors,
            warnings: evaluation.warnings
        )

        guard let settings = evaluation.settings else {
            response.message = "Not applied: \(evaluation.errors.count == 1 ? "1 error" : "\(evaluation.errors.count) errors")."
            if !dryRun {
                externalChanges.send(ExternalChange(source: source, changes: [], issues: evaluation.errors.map(\.description), canUndo: false))
            }
            return response
        }

        if dryRun {
            response.message = evaluation.changes.isEmpty ? "Valid; nothing would change." : "Valid; \(Self.count(evaluation.changes.count)) would apply."
            return response
        }

        guard !evaluation.changes.isEmpty else {
            response.message = "Nothing changed."
            return response
        }

        commit(settings, source: source, changes: response.changes)
        response.applied = true
        response.message = "Applied \(Self.count(response.changes.count))."
        return response
    }

    /// Puts an action in the first empty slot (or the first on `layer`). The
    /// choice happens here, on the main queue, so agents adding at the same
    /// time never pick the same slot. An action already on the wheel is
    /// reported, not duplicated.
    func add(action: Any, layer: Int?, source: String, id: String = UUID().uuidString) -> AgentResponse {
        let settings = settingsStore.settings
        if let layer, !(1...QuickwheelSettings.layerCount).contains(layer) {
            return AgentResponse(id: id, op: "add", ok: false, message: "Layer \(layer) does not exist; use 1–\(QuickwheelSettings.layerCount).")
        }
        let layers = layer.map { [$0] } ?? Array(1...QuickwheelSettings.layerCount)
        let fillOrder: [WheelDirection] = [.up, .right, .down, .left]
        let target = layers.lazy.flatMap { number in fillOrder.map { (number, $0) } }.first { number, direction in
            !settings.slot(layerIndex: number - 1, direction: direction).steps.contains { $0.kind != .none }
        }

        // Validate against a real slot even when the wheel is full, so a bad
        // action gets its own error first.
        let (layerNumber, direction) = target ?? (layer ?? 1, .up)
        let document: [String: Any] = [
            "schemaVersion": QuickwheelConfigurationDocument.currentSchemaVersion,
            "mode": "merge",
            "source": source,
            "layers": ["\(layerNumber)": [direction.rawValue: action]]
        ]
        guard
            JSONSerialization.isValidJSONObject(document),
            let data = try? JSONSerialization.data(withJSONObject: document)
        else {
            return AgentResponse(id: id, op: "add", ok: false, message: "add needs an \"action\" object.")
        }
        let evaluation = ConfigurationEngine.evaluate(data, current: settings)
        guard let resolved = evaluation.settings else {
            var response = apply(data, source: source, dryRun: true, id: id)
            response.op = "add"
            response.message = "Not added: \(evaluation.errors.count == 1 ? "1 error" : "\(evaluation.errors.count) errors")."
            return response
        }

        let newAction = resolved.slot(layerIndex: layerNumber - 1, direction: direction).primaryAction
        if let existing = location(of: newAction, in: settings) {
            return AgentResponse(
                id: id,
                op: "add",
                ok: true,
                message: "Already on Layer \(existing.layer) · \(existing.direction.displayName). "
                    + howToUse(layer: existing.layer, direction: existing.direction)
                    + " To place it somewhere else too, set a specific slot.",
                slot: SlotLocation(layer: existing.layer, direction: existing.direction.rawValue)
            )
        }

        guard target != nil else {
            let message = layer.map { "Layer \($0) is full. Choose another layer, or replace a slot." }
                ?? "Every slot is full. Replace a slot, or clear one first."
            return AgentResponse(id: id, op: "add", ok: false, message: message)
        }

        var response = apply(data, source: source, id: id)
        response.op = "add"
        if response.applied {
            response.slot = SlotLocation(layer: layerNumber, direction: direction.rawValue)
            response.message = "Added to Layer \(layerNumber) · \(direction.displayName). " + howToUse(layer: layerNumber, direction: direction)
        }
        return response
    }

    private func location(of action: QuickwheelAction, in settings: QuickwheelSettings) -> (layer: Int, direction: WheelDirection)? {
        for layerIndex in settings.layers.indices {
            for direction in WheelDirection.allCases
            where settings.slot(layerIndex: layerIndex, direction: direction).steps.contains(where: { $0.hasSameTarget(as: action) }) {
                return (layerIndex + 1, direction)
            }
        }
        return nil
    }

    /// "To use it: hold Left Command, press 2, then click and drag right."
    private func howToUse(layer: Int, direction: WheelDirection) -> String {
        let trigger = settingsStore.settings.triggerModifier.displayName
        let layerStep = layer == 1 ? "" : ", press \(layer)"
        return "To use it: hold \(trigger)\(layerStep), then click and drag \(direction.displayName.lowercased())."
    }

    /// Replaces the configuration from a menu or settings action (starter set,
    /// import, reset) so it can be undone like an agent change.
    func replace(with settings: QuickwheelSettings, source: String, announce: Bool = true) {
        var settings = settings
        settings.clampEditableValues()
        let changes = ConfigurationChange.differences(from: settingsStore.settings, to: settings).map(\.description)
        guard !changes.isEmpty else { return }
        commit(settings, source: source, changes: changes, announce: announce)
    }

    private func commit(_ settings: QuickwheelSettings, source: String, changes: [String], announce: Bool = true) {
        history.record(source: source, changes: changes, previousSettings: settingsStore.settings)
        settingsStore.replaceSettings(settings)
        if announce {
            externalChanges.send(ExternalChange(source: source, changes: changes, canUndo: true))
        }
    }

    // MARK: Undo

    @discardableResult
    func undo(id: String = UUID().uuidString) -> AgentResponse {
        guard let entry = history.popLatest() else {
            return AgentResponse(id: id, op: "undo", ok: false, message: "Nothing to undo.")
        }

        let reverted = ConfigurationChange.differences(from: settingsStore.settings, to: entry.previousSettings)
        settingsStore.replaceSettings(entry.previousSettings)
        return AgentResponse(
            id: id,
            op: "undo",
            ok: true,
            applied: true,
            message: "Undid the change from \(entry.source).",
            changes: reverted.map(\.description)
        )
    }

    // MARK: Running

    func run(layerNumber: Int, direction: WheelDirection, id: String = UUID().uuidString) -> AgentResponse {
        guard (1...QuickwheelSettings.layerCount).contains(layerNumber) else {
            return AgentResponse(id: id, op: "run", ok: false, message: "Layer \(layerNumber) does not exist; use 1–\(QuickwheelSettings.layerCount).")
        }
        let slot = settingsStore.settings.slot(layerIndex: layerNumber - 1, direction: direction)
        guard slot.isRunnable else {
            return AgentResponse(id: id, op: "run", ok: false, message: "Layer \(layerNumber) · \(direction.displayName) is empty.")
        }
        let action = runSlot(slot)
        return AgentResponse(
            id: id,
            op: "run",
            ok: true,
            message: "Ran \(action.changeSummary(fallback: direction))."
        )
    }

    /// Runs the slot's next step and advances its trigger pattern.
    @discardableResult
    func runSlot(_ slot: QuickwheelSlot) -> QuickwheelAction {
        let stepIndex = settingsStore.advanceCycle(forSlotID: slot.id, stepCount: slot.steps.count)
        let action = slot.step(at: stepIndex)
        actionRunner.run(action)
        return action
    }

    // MARK: Reading

    func status(id: String = UUID().uuidString) -> AgentResponse {
        let settings = settingsStore.settings
        let runtime = statusProvider()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return AgentResponse(
            id: id,
            op: "status",
            ok: true,
            message: "Quickwheel \(version) is running.",
            status: AgentStatus(
                version: version,
                enabled: settings.isEnabled,
                trigger: settings.triggerModifier.rawValue,
                accessibilityGranted: runtime.accessibilityGranted,
                gestureActive: runtime.gestureActive,
                configurationFolder: QuickwheelConfigurationFiles.directoryURL.path,
                layersInUse: settings.layers.indices.filter { settings.layers[$0].hasRunnableSlot }.map { $0 + 1 },
                undoAvailable: history.latest != nil
            )
        )
    }

    func historyResponse(id: String = UUID().uuidString) -> AgentResponse {
        AgentResponse(
            id: id,
            op: "history",
            ok: true,
            message: history.entries.isEmpty ? "No outside changes yet." : "\(history.entries.count) changes can be undone, newest first.",
            history: history.entries.map { AgentHistoryItem(date: $0.date, source: $0.source, changes: $0.changes) }
        )
    }

    private static func count(_ changes: Int) -> String {
        changes == 1 ? "1 change" : "\(changes) changes"
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
