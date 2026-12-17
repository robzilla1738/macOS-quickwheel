import AppKit
import SwiftUI

enum OverlayPhase: Equatable {
    /// Ordered out; the view rests in its pre-open state so the next open animates.
    case hidden
    case open
    case fired(WheelDirection)
    case cancelled

    var firedDirection: WheelDirection? {
        if case .fired(let direction) = self { direction } else { nil }
    }
}

/// Everything a slot renders, resolved once per layer/settings change so
/// pointer updates never touch icon lookup or the file system.
struct OverlaySlotContent: Equatable {
    var title: String
    var symbolName: String
    var image: NSImage?
    var stepBadge: String?

    static let empty = OverlaySlotContent(title: "", symbolName: "circle.dashed", image: nil, stepBadge: nil)
}

struct OverlayAppearance: Equatable {
    var wheelSize: CGFloat
    var deadZoneRadius: CGFloat
    var showsLabels: Bool
    var centerSymbolName: String
    var usesMultipleLayers: Bool
    var layerCount: Int
}

final class RadialOverlayModel: ObservableObject {
    @Published var phase = OverlayPhase.hidden
    @Published var selectedDirection: WheelDirection?
    @Published var activeLayerIndex = 0
    @Published var layerName = ""
    @Published var slots: [WheelDirection: OverlaySlotContent] = [:]
    @Published var appearance: OverlayAppearance
    /// False while a wheel opens so its first layer appears without a crossfade.
    var animatesLayerChange = false

    init(appearance: OverlayAppearance) {
        self.appearance = appearance
    }

    var layout: RadialOverlayLayout {
        RadialOverlayLayout(wheelSize: appearance.wheelSize)
    }

    var showsLayerIndicator: Bool {
        activeLayerIndex > 0 || appearance.usesMultipleLayers
    }
}

/// Pointer state lives apart from the main model so per-event drag updates
/// only invalidate the joystick, not the slots.
final class RadialOverlayPointer: ObservableObject {
    @Published var dragVector = CGVector(dx: 0, dy: 0)
}

/// Overlay geometry. Every point the wheel can draw into (pulsed tiles,
/// labels, the layer indicator, shadows) is accounted for here, and the canvas
/// is sized from those extents so nothing clips.
struct RadialOverlayLayout {
    static let minimumSafeMargin: CGFloat = 12
    static let selectedScale: CGFloat = 1.1
    static let firedScale: CGFloat = 1.18
    /// Gap between the puck at full travel and a selected tile.
    static let puckGap: CGFloat = 6
    static let labelGap: CGFloat = 6
    static let labelHeight: CGFloat = 20
    static let labelMaxWidth: CGFloat = 120
    static let layerChipHeight: CGFloat = 20
    static let layerDotsSpacing: CGFloat = 4
    static let layerDotSize: CGFloat = 4
    static let layerDotsPadding: CGFloat = 4
    static let layerIndicatorGap: CGFloat = 8
    static let shadowExtent: CGFloat = 14

    let wheelSize: CGFloat

    var slotDiameter: CGFloat {
        min(max(wheelSize * 0.25, 42), 54)
    }

    var slotCornerRadius: CGFloat {
        (slotDiameter * 0.28).rounded()
    }

    var puckDiameter: CGFloat {
        min(max(wheelSize * 0.26, 42), 54)
    }

    var slotOffset: CGFloat {
        let minimumTravel = max(wheelSize * 0.09, 12)
        let clearance = puckDiameter / 2 + minimumTravel + Self.puckGap + slotDiameter * Self.selectedScale / 2
        return max(wheelSize * 0.34, clearance)
    }

    /// The farthest the puck center can travel while staying clear of a selected tile.
    var travelRadius: CGFloat {
        slotOffset - puckDiameter / 2 - Self.puckGap - slotDiameter * Self.selectedScale / 2
    }

    /// Distance from a slot's center to the near edge of its label, which
    /// always sits on the slot's outward side and clears the pulsed tile.
    var labelInset: CGFloat {
        slotDiameter * Self.firedScale / 2 + Self.labelGap
    }

    /// Offset from a slot's center to its label's center (SwiftUI orientation).
    func labelOffset(for direction: WheelDirection) -> CGSize {
        let unit = direction.unitVector
        let distance = direction.isHorizontal
            ? labelInset + Self.labelMaxWidth / 2
            : labelInset + Self.labelHeight / 2
        return CGSize(width: unit.dx * distance, height: -unit.dy * distance)
    }

    static var layerIndicatorHeight: CGFloat {
        layerChipHeight + layerDotsSpacing + layerDotSize + layerDotsPadding * 2
    }

    func layerIndicatorOffset(labelsVisible: Bool) -> CGFloat {
        let labelReserve = labelsVisible ? Self.labelGap + Self.labelHeight : 0
        return slotOffset + slotDiameter * Self.firedScale / 2 + labelReserve
            + Self.layerIndicatorGap + Self.layerIndicatorHeight / 2
    }

    /// Farthest extent from the wheel center the content can reach.
    func contentExtent(labelsVisible: Bool) -> CGFloat {
        let tileExtent = slotOffset + slotDiameter * Self.firedScale / 2 + Self.shadowExtent
        let indicatorExtent = layerIndicatorOffset(labelsVisible: labelsVisible) + Self.layerIndicatorHeight / 2
        guard labelsVisible else { return max(tileExtent, indicatorExtent) }

        let verticalLabelExtent = slotOffset + labelInset + Self.labelHeight
        let horizontalLabelExtent = slotOffset + labelInset + Self.labelMaxWidth
        return max(tileExtent, indicatorExtent, verticalLabelExtent, horizontalLabelExtent)
    }

    /// Square canvas sized for the worst case (labels and layer indicator visible).
    var canvasSize: CGFloat {
        2 * (contentExtent(labelsVisible: true) + Self.minimumSafeMargin).rounded(.up)
    }

    func edgeMargin(labelsVisible: Bool) -> CGFloat {
        canvasSize / 2 - contentExtent(labelsVisible: labelsVisible)
    }

    func slotCenter(for direction: WheelDirection) -> CGSize {
        let unit = direction.unitVector
        return CGSize(width: unit.dx * slotOffset, height: -unit.dy * slotOffset)
    }

    /// Puck displacement (AppKit orientation) for a pointer drag. The puck
    /// reaches 80% of its travel exactly at the dead-zone edge, where a slot
    /// becomes selected, then rubber-bands asymptotically toward full travel.
    static func puckDisplacement(for drag: CGVector, deadZoneRadius: CGFloat, travelRadius: CGFloat) -> CGVector {
        let length = hypot(drag.dx, drag.dy)
        guard length > 0, deadZoneRadius > 0 else { return CGVector(dx: 0, dy: 0) }

        let knee: CGFloat = 0.8
        let progress = length / deadZoneRadius
        let eased = progress <= 1
            ? progress * knee
            : knee + (1 - knee) * (1 - exp(-(progress - 1) * knee / (1 - knee)))
        let scale = travelRadius * eased / length
        return CGVector(dx: drag.dx * scale, dy: drag.dy * scale)
    }
}

private enum OverlayMotion {
    static let open = Animation.spring(response: 0.2, dampingFraction: 0.86)
    static let selection = Animation.spring(response: 0.18, dampingFraction: 0.78)
    static let firePulse = Animation.spring(response: 0.16, dampingFraction: 0.62)
    static let fireFade = Animation.easeOut(duration: 0.14).delay(0.06)
    static let dim = Animation.easeOut(duration: 0.1)
    static let cancel = Animation.easeOut(duration: 0.12)
    static let puckReturn = Animation.spring(response: 0.22, dampingFraction: 0.8)
    static let layerSwitch = Animation.easeOut(duration: 0.18)
    static let reducedOpen = Animation.easeOut(duration: 0.12)

    static func phase(_ phase: OverlayPhase, reduceMotion: Bool) -> Animation? {
        switch phase {
        case .hidden: nil
        case .open: reduceMotion ? reducedOpen : open
        case .fired: fireFade
        case .cancelled: cancel
        }
    }
}

private enum SlotState: Equatable {
    case idle
    case selected
    case fired
    case dimmed

    var isHighlighted: Bool {
        self == .selected || self == .fired
    }
}

struct RadialOverlayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @ObservedObject var model: RadialOverlayModel
    let pointer: RadialOverlayPointer

    var body: some View {
        let layout = model.layout
        let hairline = 1 / max(displayScale, 1)

        ZStack {
            ForEach(WheelDirection.allCases) { direction in
                OverlaySlotView(
                    direction: direction,
                    content: model.slots[direction] ?? .empty,
                    layout: layout,
                    state: slotState(for: direction),
                    showsLabel: model.appearance.showsLabels,
                    layerIndex: model.activeLayerIndex,
                    animatesLayerChange: model.animatesLayerChange,
                    reduceMotion: reduceMotion,
                    hairline: hairline
                )
                .offset(layout.slotCenter(for: direction))
            }

            if model.showsLayerIndicator {
                OverlayLayerIndicator(
                    layerIndex: model.activeLayerIndex,
                    layerName: model.layerName,
                    layerCount: model.appearance.layerCount,
                    animatesLayerChange: model.animatesLayerChange,
                    hairline: hairline
                )
                .opacity(model.phase.firedDirection == nil ? 1 : 0)
                .animation(OverlayMotion.dim, value: model.phase)
                .offset(y: layout.layerIndicatorOffset(labelsVisible: model.appearance.showsLabels))
            }

            OverlayJoystick(
                pointer: pointer,
                layout: layout,
                deadZoneRadius: model.appearance.deadZoneRadius,
                centerSymbolName: model.appearance.centerSymbolName,
                isSelected: model.selectedDirection != nil || model.phase.firedDirection != nil,
                phase: model.phase,
                hairline: hairline
            )
        }
        .frame(width: layout.canvasSize, height: layout.canvasSize)
        .scaleEffect(containerScale)
        .opacity(model.phase == .open ? 1 : 0)
        .animation(OverlayMotion.phase(model.phase, reduceMotion: reduceMotion), value: model.phase)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var containerScale: CGFloat {
        guard !reduceMotion else { return 1 }
        switch model.phase {
        case .hidden: return 0.86
        case .open, .fired: return 1
        case .cancelled: return 0.94
        }
    }

    private func slotState(for direction: WheelDirection) -> SlotState {
        if let fired = model.phase.firedDirection {
            return fired == direction ? .fired : .dimmed
        }
        return model.selectedDirection == direction ? .selected : .idle
    }

    private var accessibilityLabel: String {
        guard let direction = model.selectedDirection else {
            return "Quickwheel, no direction selected"
        }
        let title = model.slots[direction]?.title ?? direction.displayName
        return "Quickwheel, \(direction.displayName) selected: \(title)"
    }
}

private struct OverlaySlotView: View {
    let direction: WheelDirection
    let content: OverlaySlotContent
    let layout: RadialOverlayLayout
    let state: SlotState
    let showsLabel: Bool
    let layerIndex: Int
    let animatesLayerChange: Bool
    let reduceMotion: Bool
    let hairline: CGFloat

    var body: some View {
        ZStack {
            tile
                .scaleEffect(tileScale)

            if showsLabel, state.isHighlighted {
                OverlayCaption(hairline: hairline, alignment: labelAlignment) {
                    Text(content.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                }
                .offset(layout.labelOffset(for: direction))
                // Slides outward from the tile as it fades in.
                .transition(.opacity.combined(with: .offset(labelEntryOffset)))
            }
        }
        .opacity(state == .dimmed ? 0 : 1)
        .animation(stateAnimation, value: state)
    }

    private var tile: some View {
        let shape = RoundedRectangle(cornerRadius: layout.slotCornerRadius, style: .continuous)
        let highlighted = state.isHighlighted

        return ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(highlighted ? Color.accentColor.opacity(state == .fired ? 0.92 : 0.78) : Color.black.opacity(0.24))
            shape.strokeBorder(Color.white.opacity(highlighted ? 0.45 : 0.14), lineWidth: hairline)

            OverlaySlotIcon(content: content, size: layout.slotDiameter * 0.46, highlighted: highlighted)
                .id(layerIndex)
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.8)),
                        removal: .opacity.combined(with: .scale(scale: 1.1))
                    )
                )
        }
        .animation(animatesLayerChange ? OverlayMotion.layerSwitch : nil, value: layerIndex)
        .frame(width: layout.slotDiameter, height: layout.slotDiameter)
        .overlay(alignment: .bottomTrailing) {
            if let badge = content.stepBadge {
                Text(badge)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(Color.black.opacity(0.62), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: hairline))
                    .offset(x: 4, y: 4)
            }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(highlighted ? 0.34 : 0.26), radius: highlighted ? 10 : 7, y: highlighted ? 5 : 3)
    }

    private var tileScale: CGFloat {
        switch state {
        case .idle, .dimmed: 1
        case .selected: RadialOverlayLayout.selectedScale
        case .fired: reduceMotion ? RadialOverlayLayout.selectedScale : RadialOverlayLayout.firedScale
        }
    }

    /// Side labels hug their tile; vertical labels center on it.
    private var labelAlignment: Alignment {
        switch direction {
        case .left: .trailing
        case .right: .leading
        case .up, .down: .center
        }
    }

    private var labelEntryOffset: CGSize {
        let unit = direction.unitVector
        return CGSize(width: -unit.dx * 4, height: unit.dy * 4)
    }

    private var stateAnimation: Animation {
        switch state {
        case .fired: OverlayMotion.firePulse
        case .dimmed: OverlayMotion.dim
        case .idle, .selected: OverlayMotion.selection
        }
    }
}

private struct OverlaySlotIcon: View {
    let content: OverlaySlotContent
    let size: CGFloat
    let highlighted: Bool

    var body: some View {
        Group {
            if let image = content.image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: max(size * 0.2, 4), style: .continuous))
            } else {
                Image(systemName: content.symbolName)
                    .font(.system(size: size * 0.82, weight: .semibold))
                    .foregroundStyle(.white.opacity(highlighted ? 1 : 0.86))
            }
        }
        .frame(width: size, height: size)
    }
}

/// Small dark-glass capsule used for the selected label and the layer chip.
private struct OverlayCaption<Content: View>: View {
    let hairline: CGFloat
    var alignment = Alignment.center
    @ViewBuilder let content: Content

    var body: some View {
        content
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 9)
            .frame(height: RadialOverlayLayout.labelHeight)
            .background(Capsule().fill(.ultraThinMaterial))
            .background(Capsule().fill(Color.black.opacity(0.32)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: hairline))
            .compositingGroup()
            .shadow(color: .black.opacity(0.24), radius: 5, y: 2)
            .frame(maxWidth: RadialOverlayLayout.labelMaxWidth, alignment: alignment)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct OverlayLayerIndicator: View {
    let layerIndex: Int
    let layerName: String
    let layerCount: Int
    let animatesLayerChange: Bool
    let hairline: CGFloat

    var body: some View {
        VStack(spacing: RadialOverlayLayout.layerDotsSpacing) {
            OverlayCaption(hairline: hairline) {
                HStack(spacing: 5) {
                    if layerName.isEmpty {
                        Text("Layer").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                        number
                    } else {
                        number
                        Text(layerName).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
                    }
                }
                .id(layerIndex)
                .transition(.opacity)
            }

            HStack(spacing: 4) {
                ForEach(0..<layerCount, id: \.self) { index in
                    Circle()
                        .fill(index == layerIndex ? Color.accentColor : Color.white.opacity(0.32))
                        .frame(width: RadialOverlayLayout.layerDotSize, height: RadialOverlayLayout.layerDotSize)
                        .scaleEffect(index == layerIndex ? 1.25 : 1)
                }
            }
            .padding(RadialOverlayLayout.layerDotsPadding)
            .background(Capsule().fill(.ultraThinMaterial))
            .background(Capsule().fill(Color.black.opacity(0.32)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: hairline))
        }
        .animation(animatesLayerChange ? OverlayMotion.layerSwitch : nil, value: layerIndex)
    }

    private var number: some View {
        Text("\(layerIndex + 1)")
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.accentColor)
    }
}

private struct OverlayJoystick: View {
    @ObservedObject var pointer: RadialOverlayPointer
    let layout: RadialOverlayLayout
    let deadZoneRadius: CGFloat
    let centerSymbolName: String
    let isSelected: Bool
    let phase: OverlayPhase
    let hairline: CGFloat

    var body: some View {
        let displacement = RadialOverlayLayout.puckDisplacement(
            for: pointer.dragVector,
            deadZoneRadius: deadZoneRadius,
            travelRadius: layout.travelRadius
        )

        ZStack {
            Circle()
                .fill(Color.black.opacity(0.34))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: hairline))
                .frame(width: layout.puckDiameter - 4, height: layout.puckDiameter - 4)

            puck
                .scaleEffect(isSelected ? 1.04 : 1)
                .animation(OverlayMotion.selection, value: isSelected)
                // Tracks the pointer 1:1; only springs when the phase changes
                // (a cancel returns it to center, a new open resets it).
                .offset(x: displacement.dx, y: -displacement.dy)
                .animation(OverlayMotion.puckReturn, value: phase)
        }
    }

    private var puck: some View {
        ZStack {
            Circle().fill(.ultraThinMaterial)
            Circle().fill(Color.white.opacity(isSelected ? 0.12 : 0.05))
            Circle().fill(
                LinearGradient(
                    colors: [.white.opacity(0.14), .clear],
                    startPoint: .top,
                    endPoint: .center
                )
            )
            Circle().strokeBorder(Color.white.opacity(isSelected ? 0.5 : 0.22), lineWidth: hairline)

            Image(systemName: centerSymbolName)
                .font(.system(size: layout.puckDiameter * 0.38, weight: .medium))
                .foregroundStyle(.white.opacity(isSelected ? 1 : 0.85))
        }
        .frame(width: layout.puckDiameter, height: layout.puckDiameter)
        .compositingGroup()
        .shadow(color: .black.opacity(0.36), radius: 10, y: 5)
    }
}
