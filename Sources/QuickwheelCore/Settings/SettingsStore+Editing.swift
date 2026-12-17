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

    /// Copies all four slots of one layer onto another. The target keeps its name.
    func copyLayer(from sourceLayer: Int, to targetLayer: Int) {
        guard sourceLayer != targetLayer, settings.layers.indices.contains(sourceLayer) else { return }
        let source = settings.layers[sourceLayer]
        updateLayer(at: targetLayer) { layer in
            for direction in WheelDirection.allCases {
                layer.setSlot(source.slot(for: direction).withRegeneratedIDs(), for: direction)
            }
        }
    }

    func clearLayer(at layerIndex: Int) {
        updateLayer(at: layerIndex) { layer in
            for direction in WheelDirection.allCases {
                layer.setSlot(QuickwheelSlot(), for: direction)
            }
        }
    }

    /// Loads a starter set's slots into one layer, leaving other layers alone.
    func loadPreset(_ preset: QuickwheelPreset, intoLayer layerIndex: Int) {
        let presetLayer = preset.settings.layers.first ?? WheelLayer()
        updateLayer(at: layerIndex) { layer in
            for direction in WheelDirection.allCases {
                layer.setSlot(presetLayer.slot(for: direction).withRegeneratedIDs(), for: direction)
            }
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
