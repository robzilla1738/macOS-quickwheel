import SwiftUI

/// Segmented 1–9 layer selector. A dot marks layers with configured slots;
/// hovering shows the layer name. ⌘1–⌘9 switch layers.
struct LayerBar: View {
    let layers: [WheelLayer]
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: Metrics.Spacing.xxs) {
            ForEach(layers.indices, id: \.self) { index in
                LayerSegment(
                    number: index + 1,
                    name: layers[index].name,
                    isConfigured: layers[index].isConfigured,
                    isSelected: selection == index
                ) {
                    selection = index
                }
            }
        }
        .padding(Metrics.Spacing.xxs)
        .background(
            RoundedRectangle(cornerRadius: Metrics.Radius.control + Metrics.Spacing.xxs, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Layers")
    }
}

private struct LayerSegment: View {
    let number: Int
    let name: String
    let isConfigured: Bool
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: Metrics.Spacing.xxs) {
                Text("\(number)")
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .monospacedDigit()
                Circle()
                    .frame(width: 4, height: 4)
                    .opacity(isConfigured ? (isSelected ? 0.9 : 0.45) : 0)
            }
            .padding(.top, Metrics.Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: 30)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: Metrics.Radius.segment, style: .continuous)
                    .fill(isSelected ? Color.accentColor : (isHovered ? Color.hoverFill : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
        .help("\(name) (⌘\(number))")
        .accessibilityLabel(name)
        .accessibilityValue(isConfigured ? "Configured" : "Empty")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
