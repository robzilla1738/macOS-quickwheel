import SwiftUI

/// The Wheel tab: layer selector and interactive wheel on the left, an
/// inspector for the selected slot on the right.
struct WheelSettingsView: View {
    @ObservedObject var settingsStore: SettingsStore
    let actionRunner: ActionRunner
    let configurationService: ConfigurationService

    @State private var layerIndex = 0
    @State private var direction: WheelDirection = .up
    @State private var stepIndex = 0
    @State private var pendingConfirmation: Confirmation?
    @FocusState private var isWheelFocused: Bool

    private enum Confirmation: Identifiable {
        case clearLayer, resetWheel
        var id: Self { self }
    }

    private var settings: QuickwheelSettings { settingsStore.settings }
    private var layer: WheelLayer { settings.layers[settings.clampedLayerIndex(layerIndex)] }
    private var slot: QuickwheelSlot { layer.slot(for: direction) }
    private var clampedStepIndex: Int { slot.steps.indices.contains(stepIndex) ? stepIndex : 0 }

    var body: some View {
        HStack(spacing: 0) {
            wheelPane
                .frame(width: 360)
            Divider()
            SlotInspector(
                settingsStore: settingsStore,
                actionRunner: actionRunner,
                layerIndex: layerIndex,
                direction: direction,
                stepIndex: Binding(get: { clampedStepIndex }, set: { stepIndex = $0 })
            )
            .frame(maxWidth: .infinity)
        }
        .frame(width: 900, height: 600)
        // Arrow keys pick slots right away instead of editing the layer name.
        .onAppear { isWheelFocused = true }
        .onChange(of: layerIndex) { _ in stepIndex = 0 }
        .onChange(of: direction) { _ in stepIndex = 0 }
        .confirmationDialog(confirmationTitle, isPresented: confirmationBinding, presenting: pendingConfirmation) { confirmation in
            switch confirmation {
            case .clearLayer:
                Button("Clear Layer", role: .destructive) { commit("Clear \(layer.name)") { $0.clearLayer(at: layerIndex) } }
            case .resetWheel:
                Button("Reset All Layers", role: .destructive) { commit("Reset All Layers") { $0 = .defaults } }
            }
        } message: { confirmation in
            switch confirmation {
            case .clearLayer: Text("All four slots on this layer will be emptied. You can undo this from the Quickwheel menu.")
            case .resetWheel: Text("Every layer returns to the default wheel. You can undo this from the Quickwheel menu.")
            }
        }
    }

    /// Whole-layer edits go through the configuration service so they land in
    /// the undo history alongside agent changes.
    private func commit(_ source: String, _ edit: (inout QuickwheelSettings) -> Void) {
        var updated = settings
        edit(&updated)
        configurationService.replace(with: updated, source: source, announce: false)
    }

    // MARK: Wheel pane

    private var wheelPane: some View {
        VStack(spacing: Metrics.Spacing.m) {
            LayerBar(layers: settings.layers, selection: $layerIndex)

            HStack(spacing: Metrics.Spacing.s) {
                LayerNameField(settingsStore: settingsStore, layerIndex: layerIndex)
                layerMenu
            }

            Spacer(minLength: 0)

            WheelPreview(
                layer: layer,
                centerSymbol: settings.centerSymbolName,
                selection: $direction,
                nextStepIndex: { settingsStore.cycleIndex(forSlotID: $0.id, stepCount: $0.steps.count) },
                onSwap: { settingsStore.swapSlots(layerIndex: layerIndex, $0, $1) },
                slotMenu: slotMenu
            )
            .focused($isWheelFocused)

            Spacer(minLength: 0)

            Text("Drag a slot onto another to swap. Right-click for more.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(Metrics.Spacing.xl)
    }

    private var layerMenu: some View {
        Menu {
            Menu("Load Starter Set") {
                ForEach(QuickwheelPreset.starterSets) { preset in
                    Button {
                        commit(preset.name) { $0.loadPreset(preset, intoLayer: layerIndex) }
                        stepIndex = 0
                    } label: {
                        Label(preset.name, systemImage: preset.symbolName)
                    }
                }
            }
            Menu("Copy Layer To") {
                layerTargets { target in commit("Copy \(layer.name)") { $0.copyLayer(from: layerIndex, to: target) } }
            }
            Divider()
            Button("Clear Layer…") { pendingConfirmation = .clearLayer }
                .disabled(!layer.isConfigured)
            Button("Reset All Layers…") { pendingConfirmation = .resetWheel }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Layer actions and starter sets")
        .accessibilityLabel("Layer actions")
    }

    @ViewBuilder
    private func slotMenu(_ target: WheelDirection) -> some View {
        let targetSlot = layer.slot(for: target)
        let nextStep = targetSlot.step(at: settingsStore.cycleIndex(forSlotID: targetSlot.id, stepCount: targetSlot.steps.count))

        Button("Test") { actionRunner.run(nextStep) }
            .disabled(!SlotInspector.canTest(nextStep))
        Menu("Swap With") {
            ForEach(WheelDirection.allCases.filter { $0 != target }) { other in
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                        settingsStore.swapSlots(layerIndex: layerIndex, target, other)
                    }
                    direction = other
                } label: {
                    Label(other.displayName, systemImage: other.symbolName)
                }
            }
        }
        Menu("Copy to Layer") {
            layerTargets { settingsStore.copySlot(fromLayer: layerIndex, direction: target, toLayer: $0) }
        }
        Divider()
        Button("Clear Slot") { settingsStore.clearSlot(layerIndex: layerIndex, direction: target) }
    }

    /// Menu items for every other layer, e.g. "2 · Browser".
    private func layerTargets(_ perform: @escaping (Int) -> Void) -> some View {
        ForEach(settings.layers.indices.filter { $0 != layerIndex }, id: \.self) { index in
            Button("\(index + 1) · \(settings.layers[index].name)") { perform(index) }
        }
    }

    private var confirmationTitle: String {
        switch pendingConfirmation {
        case .clearLayer: "Clear \(layer.name)?"
        case .resetWheel: "Reset all layers?"
        case nil: ""
        }
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(get: { pendingConfirmation != nil }, set: { if !$0 { pendingConfirmation = nil } })
    }
}

/// Edits a layer's name, saving as you type. Clearing it restores "Layer N".
private struct LayerNameField: View {
    @ObservedObject var settingsStore: SettingsStore
    let layerIndex: Int
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    private var storedName: String {
        settingsStore.settings.layers[settingsStore.settings.clampedLayerIndex(layerIndex)].name
    }

    var body: some View {
        TextField("Layer name", text: Binding(
            get: { draft },
            set: { newValue in
                draft = newValue
                if !newValue.trimmedForQuickwheel.isEmpty {
                    settingsStore.renameLayer(at: layerIndex, to: newValue)
                }
            }
        ), prompt: Text("Layer \(layerIndex + 1)"))
        .textFieldStyle(.roundedBorder)
        .labelsHidden()
        .focused($isFocused)
        .onSubmit(commit)
        .onAppear { draft = storedName }
        .onChange(of: layerIndex) { _ in draft = storedName }
        .onChange(of: isFocused) { focused in if !focused { commit() } }
        .onChange(of: storedName) { name in if !isFocused { draft = name } }
    }

    private func commit() {
        if draft.trimmedForQuickwheel.isEmpty {
            settingsStore.renameLayer(at: layerIndex, to: "")
        }
        draft = storedName
    }
}
