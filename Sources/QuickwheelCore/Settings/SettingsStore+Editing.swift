import Foundation

/// Focused editing operations used by the settings UI. Each call is one
/// `update`, so it saves once and publishes once.
extension SettingsStore {
    func updateLayer(at layerIndex: Int, _ edit: (inout WheelLayer) -> Void) {
        update { settings in
            guard settings.layers.indices.contains(layerIndex) else { return }
            edit(&settings.layers[layerIndex])
        }
    }

    func updateSlot(layerIndex: Int, direction: WheelDirection, _ edit: (inout QuickwheelSlot) -> Void) {
        updateLayer(at: layerIndex) { layer in
            var slot = layer.slot(for: direction)
            edit(&slot)
            slot.clampSteps()
            layer.setSlot(slot, for: direction)
        }
    }

    func updateStep(layerIndex: Int, direction: WheelDirection, stepIndex: Int, _ edit: (inout QuickwheelAction) -> Void) {
        updateSlot(layerIndex: layerIndex, direction: direction) { slot in
            guard slot.steps.indices.contains(stepIndex) else { return }
            edit(&slot.steps[stepIndex])
        }
    }

    /// Blank names fall back to "Layer N" when settings are sanitized.
    func renameLayer(at layerIndex: Int, to name: String) {
        updateLayer(at: layerIndex) { $0.name = name.trimmedForQuickwheel }
    }

    /// Swaps two slots within a layer. Slot identities travel with their
    /// content, so trigger-pattern positions follow the moved slot.
    func swapSlots(layerIndex: Int, _ first: WheelDirection, _ second: WheelDirection) {
        guard first != second else { return }
        updateLayer(at: layerIndex) { layer in
            let firstSlot = layer.slot(for: first)
            layer.setSlot(layer.slot(for: second), for: first)
            layer.setSlot(firstSlot, for: second)
        }
    }

    func clearSlot(layerIndex: Int, direction: WheelDirection) {
        updateLayer(at: layerIndex) { $0.setSlot(QuickwheelSlot(), for: direction) }
    }

    /// Copies a slot into the same direction of another layer, replacing what
    /// was there.
    func copySlot(fromLayer sourceLayer: Int, direction: WheelDirection, toLayer targetLayer: Int) {
        let slot = settings.slot(layerIndex: sourceLayer, direction: direction).withRegeneratedIDs()
        updateLayer(at: targetLayer) { $0.setSlot(slot, for: direction) }
    }

    func copyLayer(from sourceLayer: Int, to targetLayer: Int) {
        update { $0.copyLayer(from: sourceLayer, to: targetLayer) }
    }

    func clearLayer(at layerIndex: Int) {
        update { $0.clearLayer(at: layerIndex) }
    }

    func loadPreset(_ preset: QuickwheelPreset, intoLayer layerIndex: Int) {
        update { $0.loadPreset(preset, intoLayer: layerIndex) }
    }
}

/// Whole-layer edits, kept on the value so the settings window can route them
/// through `ConfigurationService` and make them undoable.
extension QuickwheelSettings {
    /// Copies all four slots of one layer onto another. The target keeps its name.
    mutating func copyLayer(from sourceLayer: Int, to targetLayer: Int) {
        guard sourceLayer != targetLayer, layers.indices.contains(sourceLayer) else { return }
        let source = layers[sourceLayer]
        replaceSlots(inLayer: targetLayer) { source.slot(for: $0).withRegeneratedIDs() }
    }

    mutating func clearLayer(at layerIndex: Int) {
        replaceSlots(inLayer: layerIndex) { _ in QuickwheelSlot() }
    }

    /// Loads a starter set's slots into one layer, leaving other layers alone.
    mutating func loadPreset(_ preset: QuickwheelPreset, intoLayer layerIndex: Int) {
        let presetLayer = preset.settings.layers.first ?? WheelLayer()
        replaceSlots(inLayer: layerIndex) { presetLayer.slot(for: $0).withRegeneratedIDs() }
    }

    private mutating func replaceSlots(inLayer layerIndex: Int, with slot: (WheelDirection) -> QuickwheelSlot) {
        guard layers.indices.contains(layerIndex) else { return }
        for direction in WheelDirection.allCases {
            layers[layerIndex].setSlot(slot(direction), for: direction)
        }
    }
}

extension WheelLayer {
    /// True when any slot has a step that does something.
    var isConfigured: Bool {
        WheelDirection.allCases.contains { direction in
            slot(for: direction).steps.contains { $0.kind != .none }
        }
    }
}
