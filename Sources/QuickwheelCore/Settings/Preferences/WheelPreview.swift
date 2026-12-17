import SwiftUI

/// The four slots of a layer in a cross around a center puck. Click to
/// select, drag one slot onto another to swap, right-click for more.
/// Arrow keys move the selection when the wheel has keyboard focus.
struct WheelPreview<SlotMenu: View>: View {
    let layer: WheelLayer
    let centerSymbol: String
    @Binding var selection: WheelDirection
    let nextStepIndex: (QuickwheelSlot) -> Int
    let onSwap: (WheelDirection, WheelDirection) -> Void
    @ViewBuilder let slotMenu: (WheelDirection) -> SlotMenu

    @State private var drag: DragState?

    private struct DragState {
        let source: WheelDirection
        var translation: CGSize
        var target: WheelDirection?
    }

    private typealias Geometry = WheelGeometry

    private struct Entry: Identifiable {
        let direction: WheelDirection
        let slot: QuickwheelSlot
        let id: AnyHashable
    }

    /// Tiles are identified by slot so a swap animates each slot to its new spot.
    private var entries: [Entry] {
        let slots = WheelDirection.allCases.map { ($0, layer.slot(for: $0)) }
        let idsAreUnique = Set(slots.map(\.1.id)).count == slots.count
        return slots.map { direction, slot in
            Entry(direction: direction, slot: slot, id: idsAreUnique ? AnyHashable(slot.id) : AnyHashable(direction))
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.hairline, lineWidth: 1)
                .frame(width: Geometry.ringRadius * 2, height: Geometry.ringRadius * 2)

            Circle()
                .fill(Color.controlFill)
                .overlay(Circle().strokeBorder(Color.hairline, lineWidth: 1))
                .overlay(
                    Image(systemName: QuickwheelSymbol.validatedName(centerSymbol, fallback: "command"))
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.secondary)
                )
                .frame(width: Geometry.puckSize, height: Geometry.puckSize)
                .accessibilityHidden(true)

            ForEach(entries) { entry in
                tile(for: entry)
            }
        }
        .frame(width: Geometry.canvasSize, height: Geometry.canvasSize)
        .coordinateSpace(name: CoordinateSpaceName.wheel)
        .focusable()
        .modifier(SelectionIsFocusIndicator())
        .onMoveCommand { direction in
            switch direction {
            case .up: selection = .up
            case .down: selection = .down
            case .left: selection = .left
            case .right: selection = .right
            @unknown default: break
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Wheel")
    }

    private func tile(for entry: Entry) -> some View {
        let direction = entry.direction
        let isDragging = drag?.source == direction

        return SlotTile(
            direction: direction,
            slot: entry.slot,
            nextStepIndex: nextStepIndex(entry.slot),
            isSelected: selection == direction,
            isDropTarget: drag?.target == direction,
            isDragging: isDragging
        )
        .position(Geometry.center(of: direction))
        .offset(isDragging ? drag?.translation ?? .zero : .zero)
        .zIndex(isDragging ? 1 : 0)
        .onTapGesture { selection = direction }
        .gesture(dragGesture(from: direction))
        .contextMenu { slotMenu(direction) }
        .accessibilityAction { selection = direction }
    }

    private func dragGesture(from source: WheelDirection) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(CoordinateSpaceName.wheel))
            .onChanged { value in
                let target = WheelDirection.allCases.first { candidate in
                    candidate != source && Geometry.distance(value.location, Geometry.center(of: candidate)) < Geometry.tileSize * 0.6
                }
                if drag == nil { selection = source }
                withAnimation(.easeOut(duration: 0.12)) {
                    drag = DragState(source: source, translation: value.translation, target: target)
                }
            }
            .onEnded { _ in
                let target = drag?.target
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                    if let target {
                        onSwap(source, target)
                        selection = target
                    }
                    drag = nil
                }
            }
    }

}

/// The selected tile already shows where arrow keys act, so the rectangular
/// focus ring around the whole wheel is redundant where it can be removed.
private struct SelectionIsFocusIndicator: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.focusEffectDisabled()
        } else {
            content
        }
    }
}

private enum WheelGeometry {
    static let canvasSize: CGFloat = 320
    static let tileSize: CGFloat = 96
    static let ringRadius: CGFloat = 108
    static let puckSize: CGFloat = 60

    static func center(of direction: WheelDirection) -> CGPoint {
        let mid = canvasSize / 2
        switch direction {
        case .up: return CGPoint(x: mid, y: mid - ringRadius)
        case .down: return CGPoint(x: mid, y: mid + ringRadius)
        case .left: return CGPoint(x: mid - ringRadius, y: mid)
        case .right: return CGPoint(x: mid + ringRadius, y: mid)
        }
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}

private enum CoordinateSpaceName {
    static let wheel = "quickwheel.preview"
}

private struct SlotTile: View {
    let direction: WheelDirection
    let slot: QuickwheelSlot
    let nextStepIndex: Int
    let isSelected: Bool
    let isDropTarget: Bool
    let isDragging: Bool
    @State private var isHovered = false

    private var action: QuickwheelAction { slot.primaryAction }
    private var isEmpty: Bool {
        slot.steps.count == 1 && action.kind == .none && action.title.trimmedForQuickwheel.isEmpty
    }
    private var hasIssue: Bool { ActionValidation.slotHasIssue(slot) }

    var body: some View {
        VStack(spacing: Metrics.Spacing.s) {
            if isEmpty {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .light))
                    .frame(width: 28, height: 28)
                    .foregroundStyle(.tertiary)
                Text(direction.displayName)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            } else {
                ActionIcon(action: action, direction: direction, size: 28, tint: isSelected ? .accentColor : .primary)
                Text(action.resolvedTitle(fallback: direction))
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, Metrics.Spacing.s)
            }
        }
        .frame(width: WheelGeometry.tileSize, height: WheelGeometry.tileSize)
        .overlay(alignment: .bottom) {
            if slot.steps.count > 1 {
                StepDots(count: slot.steps.count, next: nextStepIndex)
                    .padding(.bottom, Metrics.Spacing.s)
            }
        }
        .overlay(alignment: .topTrailing) {
            if hasIssue {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.warning)
                    .padding(Metrics.Spacing.s)
            }
        }
        .background(background)
        .contentShape(RoundedRectangle(cornerRadius: Metrics.Radius.tile, style: .continuous))
        .scaleEffect(isDragging ? 1.06 : 1)
        .shadow(color: .black.opacity(isDragging ? 0.18 : 0), radius: 10, y: 4)
        .onHover { isHovered = $0 }
        .help(helpText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(direction.displayName) slot, \(isEmpty ? "empty" : action.resolvedTitle(fallback: direction))")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.Radius.tile, style: .continuous)
        let stroke: Color = isSelected || isDropTarget ? .accentColor : .hairline
        let lineWidth: CGFloat = isSelected || isDropTarget ? 2 : 1

        return shape
            .fill(isEmpty && !isSelected ? Color(nsColor: .windowBackgroundColor) : Color.controlFill)
            .overlay(shape.fill(Color.accentColor.opacity(isSelected ? 0.10 : (isDropTarget ? 0.06 : 0))))
            .overlay(shape.fill(isHovered && !isSelected ? Color.hoverFill : .clear))
            .overlay(
                shape.strokeBorder(stroke, style: StrokeStyle(lineWidth: lineWidth, dash: isEmpty && !isSelected && !isDropTarget ? [4, 3] : []))
            )
    }

    private var helpText: String {
        if isEmpty { return "\(direction.displayName): empty" }
        let title = action.resolvedTitle(fallback: direction)
        let steps = slot.steps.count > 1 ? " · \(slot.steps.count) steps" : ""
        return "\(direction.displayName): \(title)\(steps)"
    }
}

/// One dot per step; the step that fires next is emphasized.
private struct StepDots: View {
    let count: Int
    let next: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<count, id: \.self) { index in
                Circle()
                    .fill(Color.primary.opacity(index == next ? 0.7 : 0.2))
                    .frame(width: 4, height: 4)
            }
        }
        .accessibilityHidden(true)
    }
}
