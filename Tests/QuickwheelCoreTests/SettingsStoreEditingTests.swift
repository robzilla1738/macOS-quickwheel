import XCTest
@testable import QuickwheelCore

final class SettingsStoreEditingTests: XCTestCase {
    private var suiteName = ""
    private var store: SettingsStore!

    override func setUpWithError() throws {
        suiteName = "quickwheel.tests.\(UUID().uuidString)"
        store = SettingsStore(userDefaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        store.replaceSettings(.defaults)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    func testSwapSlotsKeepsSlotIdentity() {
        let up = store.settings.slot(layerIndex: 0, direction: .up)
        let left = store.settings.slot(layerIndex: 0, direction: .left)

        store.swapSlots(layerIndex: 0, .up, .left)

        XCTAssertEqual(store.settings.slot(layerIndex: 0, direction: .up), left)
        XCTAssertEqual(store.settings.slot(layerIndex: 0, direction: .left), up)
    }

    func testCopySlotRegeneratesIDsAndLeavesSourceAlone() {
        let source = store.settings.slot(layerIndex: 0, direction: .down)

        store.copySlot(fromLayer: 0, direction: .down, toLayer: 4)

        let copy = store.settings.slot(layerIndex: 4, direction: .down)
        XCTAssertEqual(copy.primaryAction.title, source.primaryAction.title)
        XCTAssertNotEqual(copy.id, source.id)
        XCTAssertEqual(store.settings.slot(layerIndex: 0, direction: .down), source)
    }

    func testCopyLayerKeepsTargetName() {
        store.renameLayer(at: 2, to: "Writing")

        store.copyLayer(from: 0, to: 2)

        XCTAssertEqual(store.settings.layers[2].name, "Writing")
        XCTAssertEqual(store.settings.slot(layerIndex: 2, direction: .up).primaryAction.title, "Search")
    }

    func testClearingSlotAndLayerEmptiesThem() {
        store.clearSlot(layerIndex: 0, direction: .up)
        XCTAssertEqual(store.settings.slot(layerIndex: 0, direction: .up).primaryAction.kind, ActionKind.none)
        XCTAssertTrue(store.settings.layers[0].isConfigured)

        store.clearLayer(at: 0)
        XCTAssertFalse(store.settings.layers[0].isConfigured)
    }

    func testBlankLayerNameFallsBackToNumber() {
        store.renameLayer(at: 3, to: "  ")
        XCTAssertEqual(store.settings.layers[3].name, "Layer 4")
    }

    func testUpdateSlotClampsSteps() {
        store.updateSlot(layerIndex: 0, direction: .right) { slot in
            slot.steps = Array(repeating: QuickwheelAction(), count: QuickwheelSlot.maxSteps + 2)
        }
        XCTAssertEqual(store.settings.slot(layerIndex: 0, direction: .right).steps.count, QuickwheelSlot.maxSteps)
    }

    func testLoadPresetOnlyTouchesTargetLayer() throws {
        let preset = try XCTUnwrap(QuickwheelPreset.starterSets.first { $0.id == "browser" })
        let layerOne = store.settings.layers[0]

        store.loadPreset(preset, intoLayer: 1)

        XCTAssertEqual(store.settings.slot(layerIndex: 1, direction: .down).primaryAction.title, "New Tab")
        XCTAssertEqual(store.settings.layers[0], layerOne)
    }
}
