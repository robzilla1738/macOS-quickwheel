import SwiftUI

/// Edits the selected slot: its trigger pattern and the selected step.
struct SlotInspector: View {
    @ObservedObject var settingsStore: SettingsStore
    let actionRunner: ActionRunner
    let layerIndex: Int
    let direction: WheelDirection
    @Binding var stepIndex: Int

    private var slot: QuickwheelSlot { settingsStore.settings.slot(layerIndex: layerIndex, direction: direction) }
    private var step: QuickwheelAction { slot.step(at: stepIndex) }

    /// Shortcuts and pasted text go to the frontmost app, which is this window.
    static func canTest(_ action: QuickwheelAction) -> Bool {
        action.kind != .keyboardShortcut && action.kind != .pasteText && ActionValidation.issue(for: action) == nil && action.isRunnable
    }

    var body: some View {
        VStack(spacing: 0) {
            // Inset to line up with the grouped form's row content.
            header
                .padding(.horizontal, Metrics.Spacing.xl + 10)
                .padding(.top, Metrics.Spacing.l)

            Form {
                Section {
                    StepList(
                        slot: slot,
                        direction: direction,
                        selection: $stepIndex,
                        onAdd: addStep,
                        onMove: moveStep,
                        onDuplicate: duplicateStep,
                        onDelete: deleteStep
                    )
                } header: {
                    Text("Trigger Pattern")
                } footer: {
                    if slot.steps.count > 1 {
                        Text("Each trigger runs the next step, then starts over.")
                    }
                }

                Section(slot.steps.count > 1 ? "Step \(stepIndex + 1)" : "Action") {
                    ActionFields(action: stepBinding, direction: direction)
                }

                Section("Icon") {
                    IconFields(action: stepBinding, direction: direction)
                }
            }
            .formStyle(.grouped)
        }
    }

    private var header: some View {
        HStack(spacing: Metrics.Spacing.m) {
            ActionIcon(action: step, direction: direction, size: 28)

            VStack(alignment: .leading, spacing: Metrics.Spacing.xxs) {
                Text(headerTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Label(headerSubtitle, systemImage: direction.symbolName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .labelStyle(DirectionLabelStyle())
            }
            .help(headerTitle)

            Spacer(minLength: Metrics.Spacing.s)

            TestButton(action: step, runner: actionRunner)
        }
    }

    private var headerTitle: String {
        let title = step.title.trimmedForQuickwheel
        if !title.isEmpty { return title }
        return step.kind == .none ? "Empty Slot" : step.kind.displayName
    }

    private var headerSubtitle: String {
        let slotName = "\(direction.displayName) slot"
        return slot.steps.count > 1 ? "\(slotName) · Step \(stepIndex + 1) of \(slot.steps.count)" : slotName
    }

    private var stepBinding: Binding<QuickwheelAction> {
        let layerIndex = layerIndex
        let direction = direction
        let stepIndex = stepIndex
        return Binding(
            get: { settingsStore.settings.slot(layerIndex: layerIndex, direction: direction).step(at: stepIndex) },
            set: { newValue in
                settingsStore.updateStep(layerIndex: layerIndex, direction: direction, stepIndex: stepIndex) { $0 = newValue }
            }
        )
    }

    private func editSlot(_ edit: (inout QuickwheelSlot) -> Void) {
        settingsStore.updateSlot(layerIndex: layerIndex, direction: direction, edit)
    }

    private func addStep() {
        guard slot.steps.count < QuickwheelSlot.maxSteps else { return }
        editSlot { $0.steps.append(QuickwheelAction()) }
        stepIndex = slot.steps.count - 1
    }

    private func duplicateStep(_ index: Int) {
        guard slot.steps.count < QuickwheelSlot.maxSteps, slot.steps.indices.contains(index) else { return }
        editSlot { slot in
            var copy = slot.steps[index]
            copy.id = UUID()
            slot.steps.insert(copy, at: index + 1)
        }
        stepIndex = index + 1
    }

    private func moveStep(from source: Int, to destination: Int) {
        guard slot.steps.indices.contains(source), slot.steps.indices.contains(destination) else { return }
        editSlot { $0.steps.swapAt(source, destination) }
        stepIndex = destination
    }

    private func deleteStep(_ index: Int) {
        guard slot.steps.count > 1, slot.steps.indices.contains(index) else { return }
        editSlot { $0.steps.remove(at: index) }
        stepIndex = min(stepIndex, slot.steps.count - 1)
    }
}

private struct DirectionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Metrics.Spacing.xs) {
            configuration.icon
            configuration.title
        }
    }
}

/// Runs a step once. Confirms briefly without changing width.
private struct TestButton: View {
    let action: QuickwheelAction
    let runner: ActionRunner
    @State private var didRun = false

    private var helpText: String {
        switch action.kind {
        case .keyboardShortcut, .pasteText:
            "Shortcuts and pasted text go to the frontmost app. Try this step from the wheel."
        case .none:
            "This step does nothing."
        default:
            SlotInspector.canTest(action) ? "Run this step now" : "Fix the issue below to test this step."
        }
    }

    var body: some View {
        Button {
            runner.run(action)
            didRun = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { didRun = false }
        } label: {
            Label {
                Text("Test")
            } icon: {
                Image(systemName: didRun ? "checkmark" : "play.fill")
                    .frame(width: 14)
            }
        }
        .disabled(!SlotInspector.canTest(action))
        .help(helpText)
    }
}
