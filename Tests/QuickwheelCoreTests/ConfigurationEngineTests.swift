import XCTest
@testable import QuickwheelCore

final class ConfigurationEngineTests: XCTestCase {
    private func evaluate(_ json: String, current: QuickwheelSettings = .defaults) -> ConfigurationEvaluation {
        ConfigurationEngine.evaluate(Data(json.utf8), current: current)
    }

    // MARK: Merge semantics

    func testPartialSettingsMergeKeepsOtherGlobals() throws {
        var current = QuickwheelSettings.defaults
        current.triggerModifier = .rightOption
        current.showOverlayLabels = true

        let settings = try XCTUnwrap(evaluate(#"{"settings": {"overlaySize": 220}}"#, current: current).settings)

        XCTAssertEqual(settings.overlaySize, 220)
        XCTAssertEqual(settings.triggerModifier, .rightOption)
        XCTAssertTrue(settings.showOverlayLabels)
    }

    func testLayerPatchTouchesOnlyNamedSlotsAndNullClears() throws {
        let json = """
        {"layers": {"1": {"up": null, "right": {"kind": "openURL", "urlString": "https://example.com"}}, "3": {"name": "Coding"}}}
        """
        let evaluation = evaluate(json)
        let settings = try XCTUnwrap(evaluation.settings)

        XCTAssertEqual(settings.slot(layerIndex: 0, direction: .up).primaryAction.kind, .none)
        XCTAssertEqual(settings.slot(layerIndex: 0, direction: .down), QuickwheelSettings.defaults.slot(layerIndex: 0, direction: .down))
        XCTAssertEqual(settings.slot(layerIndex: 0, direction: .right).primaryAction.urlString, "https://example.com")
        XCTAssertEqual(settings.layers[2].name, "Coding")
        XCTAssertEqual(evaluation.changes.map(\.description), [
            "Layer 1 · Up: cleared",
            "Layer 1 · Right: Open URL: https://example.com",
            "Layer 3 renamed to Coding"
        ])
    }

    func testLayerArrayEntriesCanTargetLayerNumbers() throws {
        let json = #"{"layers": [{"layer": 4, "left": {"kind": "pasteText", "text": "Hi"}}]}"#
        let settings = try XCTUnwrap(evaluate(json).settings)

        XCTAssertEqual(settings.slot(layerIndex: 3, direction: .left).primaryAction.text, "Hi")
        XCTAssertEqual(settings.layers[0], QuickwheelSettings.defaults.layers[0])
    }

    func testMergingLayersLeavesOtherLayersIntact() throws {
        var current = QuickwheelSettings.defaults
        current.layers[5].name = "Keep Me"
        let settings = try XCTUnwrap(evaluate(#"{"layers": [{"name": "First"}]}"#, current: current).settings)

        XCTAssertEqual(settings.layers[0].name, "First")
        XCTAssertEqual(settings.layers[5].name, "Keep Me")
        XCTAssertEqual(settings.layers.count, QuickwheelSettings.layerCount)
    }

    func testReplaceModeStartsFromTheDocument() throws {
        let json = """
        {"mode": "replace", "settings": {"triggerModifier": "eitherShift", "layers": [{"up": {"kind": "pasteText", "text": "A"}}]}}
        """
        let settings = try XCTUnwrap(evaluate(json).settings)

        XCTAssertEqual(settings.triggerModifier, .eitherShift)
        XCTAssertEqual(settings.slot(layerIndex: 0, direction: .up).primaryAction.text, "A")
        XCTAssertEqual(settings.slot(layerIndex: 0, direction: .down).primaryAction.kind, .none)
    }

    func testExportedDocumentRoundTripsWithoutChanges() throws {
        var current = QuickwheelSettings.defaults
        current.layers[1].name = "Two"
        current.layers[1].up = QuickwheelSlot(steps: [
            QuickwheelAction(title: "A", iconName: "", kind: .openURL, urlString: "a://"),
            QuickwheelAction(title: "B", iconName: "", kind: .openURL, urlString: "b://")
        ])
        let data = try QuickwheelConfigurationCodec.encodeDocument(settings: current)
        let evaluation = ConfigurationEngine.evaluate(data, current: current)

        XCTAssertEqual(evaluation.changes, [])
        XCTAssertEqual(evaluation.settings, current)
    }

    // MARK: Validation

    func testValidatorSuggestsFixesForTypos() {
        let evaluation = evaluate(#"{"layers": {"2": {"up": {"kind": "launchapp", "bundleID": "com.apple.Safari"}}}}"#)

        XCTAssertNil(evaluation.settings)
        XCTAssertEqual(evaluation.errors.first?.path, "layers.2.up.kind")
        XCTAssertTrue(evaluation.errors.first?.message.contains("\"launchApp\"") == true)
        XCTAssertTrue(evaluation.warnings.contains { $0.path == "layers.2.up.bundleID" && $0.message.contains("bundleIdentifier") })
    }

    func testValidatorRejectsUnreadableShortcutsAndMissingFields() {
        let evaluation = evaluate("""
        {"slots": {"up": {"kind": "keyboardShortcut", "shortcutKey": "cmd+banana"}}}
        """)
        XCTAssertEqual(evaluation.errors.map(\.path), ["slots.up.shortcutKey"])

        let missing = evaluate(#"{"slots": {"down": {"kind": "openURL"}}}"#)
        XCTAssertEqual(missing.errors.map(\.message), ["openURL needs urlString"])
    }

    func testValidatorRejectsLayersOutOfRange() {
        XCTAssertFalse(evaluate(#"{"layers": {"12": {"name": "x"}}}"#).errors.isEmpty)
        XCTAssertFalse(evaluate(#"{"layers": [{"layer": 0}]}"#).errors.isEmpty)
    }

    func testDecodingErrorsNameTheField() {
        let evaluation = evaluate(#"{"settings": {"overlaySize": "big"}}"#)
        XCTAssertEqual(evaluation.errors.first?.path, "settings.overlaySize")
        XCTAssertEqual(evaluation.errors.first?.message, "expected a number")
    }

    func testInvalidJSONIsReported() {
        XCTAssertEqual(evaluate("{nope").errors.map(\.message), ["not valid JSON"])
    }

    // MARK: Service, history and bridge

    private func makeService() throws -> (ConfigurationService, () -> Void) {
        let suiteName = "quickwheel.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let store = SettingsStore(userDefaults: defaults, storageKey: "settings")
        let service = ConfigurationService(settingsStore: store, history: SettingsHistory(fileURL: nil), actionRunner: ActionRunner())
        return (service, { defaults.removePersistentDomain(forName: suiteName) })
    }

    func testAddFillsTheNextFreeSlotAndExplainsHowToUseIt() throws {
        let (service, cleanup) = try makeService()
        defer { cleanup() }
        let safari: [String: Any] = ["kind": "launchApp", "bundleIdentifier": "com.apple.Safari", "title": "Safari"]

        let first = service.add(action: safari, layer: nil, source: "Test Agent")
        XCTAssertTrue(first.applied)
        XCTAssertEqual(first.slot, SlotLocation(layer: 2, direction: "up"))
        XCTAssertTrue(first.message.contains("press 2, then click and drag up"), first.message)

        let second = service.add(action: ["kind": "keyboardShortcut", "shortcutKey": "cmd+shift+4"], layer: nil, source: "Test Agent")
        XCTAssertEqual(second.slot, SlotLocation(layer: 2, direction: "right"))
    }

    func testAddReportsAnActionAlreadyOnTheWheel() throws {
        let (service, cleanup) = try makeService()
        defer { cleanup() }
        _ = service.add(action: ["kind": "keyboardShortcut", "shortcutKey": "cmd+k"], layer: 3, source: "A")

        let again = service.add(action: ["kind": "keyboardShortcut", "shortcutKey": "command+K", "title": "Other"], layer: nil, source: "B")
        XCTAssertTrue(again.ok)
        XCTAssertFalse(again.applied)
        XCTAssertEqual(again.slot, SlotLocation(layer: 3, direction: "up"))
        XCTAssertEqual(service.history.entries.count, 1)
    }

    func testAddValidatesAndRespectsFullLayers() throws {
        let (service, cleanup) = try makeService()
        defer { cleanup() }

        let invalid = service.add(action: ["kind": "launchapp", "bundleIdentifier": "x"], layer: nil, source: "A")
        XCTAssertFalse(invalid.ok)
        XCTAssertTrue(invalid.errors.contains { $0.message.contains("did you mean \"launchApp\"") })

        let full = service.add(action: ["kind": "openURL", "urlString": "https://example.com"], layer: 1, source: "A")
        XCTAssertFalse(full.ok)
        XCTAssertTrue(full.message.contains("Layer 1 is full"))
    }

    func testApplyRecordsHistoryAndUndoRestores() throws {
        let (service, cleanup) = try makeService()
        defer { cleanup() }
        let before = service.settingsStore.settings

        let response = service.apply(Data(#"{"source": "Test Agent", "layers": {"2": {"name": "Agent"}}}"#.utf8), source: "fallback")
        XCTAssertTrue(response.applied)
        XCTAssertEqual(service.history.latest?.source, "Test Agent")
        XCTAssertEqual(service.settingsStore.settings.layers[1].name, "Agent")

        XCTAssertTrue(service.undo().ok)
        XCTAssertEqual(service.settingsStore.settings, before)
        XCTAssertFalse(service.undo().ok)
    }

    func testDryRunAndFailedApplyLeaveSettingsAlone() throws {
        let (service, cleanup) = try makeService()
        defer { cleanup() }
        let before = service.settingsStore.settings

        XCTAssertFalse(service.apply(Data(#"{"layers": {"2": {"name": "X"}}}"#.utf8), source: "t", dryRun: true).applied)
        XCTAssertFalse(service.apply(Data(#"{"slots": {"up": {"kind": "openURL"}}}"#.utf8), source: "t").ok)
        XCTAssertEqual(service.settingsStore.settings, before)
        XCTAssertNil(service.history.latest)
    }

    func testBridgeHandlesRequestEnvelopes() throws {
        let (service, cleanup) = try makeService()
        defer { cleanup() }
        let bridge = AgentBridge(service: service)

        let apply = bridge.handleRequest(Data("""
        {"op": "apply", "id": "r1", "source": "CLI", "document": {"layers": {"9": {"name": "Nine"}}}}
        """.utf8), fallbackID: "file")
        XCTAssertEqual(apply.id, "r1")
        XCTAssertTrue(apply.applied)

        let run = bridge.handleRequest(Data(#"{"op": "run", "layer": 9, "direction": "up"}"#.utf8), fallbackID: "file")
        XCTAssertFalse(run.ok)
        XCTAssertEqual(run.id, "file")

        let unknown = bridge.handleRequest(Data(#"{"op": "explode"}"#.utf8), fallbackID: "file")
        XCTAssertFalse(unknown.ok)

        let bare = bridge.handleRequest(Data(#"{"slots": {"left": null}}"#.utf8), fallbackID: "drop")
        XCTAssertTrue(bare.applied)
        XCTAssertEqual(service.history.latest?.source, "inbox/drop.json")
    }

    func testSafeFileNamesStayInsideTheOutbox() {
        XCTAssertEqual(AgentBridge.safeFileName("../../etc/passwd", fallback: "f"), "etcpasswd")
        XCTAssertEqual(AgentBridge.safeFileName("...", fallback: "f"), "f")
    }

    // MARK: Docs

    func testPublishedSchemaMatchesTheBundledSchema() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/quickwheel-config.schema.json")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), AgentGuide.schema)
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(AgentGuide.schema.utf8)))
    }
}
