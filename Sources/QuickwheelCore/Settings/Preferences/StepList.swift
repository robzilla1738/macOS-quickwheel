import SwiftUI

/// Form rows listing a slot's trigger-pattern steps, plus an Add Step row.
struct StepList: View {
    let slot: QuickwheelSlot
    let direction: WheelDirection
    @Binding var selection: Int
    let onAdd: () -> Void
    let onMove: (_ from: Int, _ to: Int) -> Void
    let onDuplicate: (Int) -> Void
    let onDelete: (Int) -> Void

    private var canAdd: Bool { slot.steps.count < QuickwheelSlot.maxSteps }

    var body: some View {
        ForEach(Array(slot.steps.enumerated()), id: \.element.id) { index, step in
            StepRow(
                index: index,
                step: step,
                direction: direction,
                isSelected: index == selection,
                showsControls: slot.steps.count > 1,
                isFirst: index == 0,
                isLast: index == slot.steps.count - 1,
                onSelect: { selection = index },
                onMoveUp: { onMove(index, index - 1) },
                onMoveDown: { onMove(index, index + 1) },
                onDelete: { onDelete(index) }
            )
            .contextMenu {
                Button("Move Up") { onMove(index, index - 1) }.disabled(index == 0)
                Button("Move Down") { onMove(index, index + 1) }.disabled(index == slot.steps.count - 1)
                Button("Duplicate Step") { onDuplicate(index) }.disabled(!canAdd)
                Divider()
                Button("Delete Step") { onDelete(index) }.disabled(slot.steps.count == 1)
            }
        }

        Button(action: onAdd) {
            Label("Add Step", systemImage: "plus")
        }
        .buttonStyle(.borderless)
        .disabled(!canAdd)
        .help(canAdd ? "Add a step. Each trigger runs the next step in order." : "A slot holds up to \(QuickwheelSlot.maxSteps) steps.")
    }
}

private struct StepRow: View {
    let index: Int
    let step: QuickwheelAction
    let direction: WheelDirection
    let isSelected: Bool
    let showsControls: Bool
    let isFirst: Bool
    let isLast: Bool
    let onSelect: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Metrics.Spacing.s) {
            Button(action: onSelect) {
                HStack(spacing: Metrics.Spacing.s) {
                    Text("\(index + 1)")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08)))

                    ActionIcon(action: step, direction: direction, size: 16)

                    Text(step.resolvedTitle(fallback: direction))
                        .fontWeight(isSelected ? .semibold : .regular)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: Metrics.Spacing.s)

                    Text(step.kind.displayName)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(step.summary)
            .accessibilityLabel("Step \(index + 1), \(step.resolvedTitle(fallback: direction))")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if showsControls {
                HStack(spacing: Metrics.Spacing.xs) {
                    rowButton("arrow.up", "Move up", action: onMoveUp).disabled(isFirst)
                    rowButton("arrow.down", "Move down", action: onMoveDown).disabled(isLast)
                    rowButton("minus.circle", "Delete step", action: onDelete)
                }
                .opacity(isSelected || isHovered ? 1 : 0)
            }
        }
        .onHover { isHovered = $0 }
    }

    private func rowButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 16, height: 16)
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// An action's resolved icon: custom image, app/file icon, or SF Symbol.
struct ActionIcon: View {
    let action: QuickwheelAction
    let direction: WheelDirection
    var size: CGFloat
    var tint: Color = .primary

    var body: some View {
        Group {
            if let image = QuickwheelActionIconResolver.image(for: action) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: QuickwheelActionIconResolver.symbolName(for: action, fallback: direction))
                    .font(.system(size: size * 0.85))
                    .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
    }
}
