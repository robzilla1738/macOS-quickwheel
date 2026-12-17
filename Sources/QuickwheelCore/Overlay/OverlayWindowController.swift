import AppKit
import Combine
import SwiftUI

final class OverlayWindowController {
    /// How long the out animations run before the panel is ordered out.
    private static let firedDismissalDuration: TimeInterval = 0.22
    private static let cancelledDismissalDuration: TimeInterval = 0.14

    private let settingsStore: SettingsStore
    private let model: RadialOverlayModel
    private let pointer = RadialOverlayPointer()
    private let panel: NSPanel
    private var settings: QuickwheelSettings
    private var iconCache: [UUID: (symbolName: String, image: NSImage?)] = [:]
    private var settingsCancellable: AnyCancellable?
    private var center = NSPoint.zero
    /// Bumped by every show/hide so a pending ordered-out from an earlier
    /// dismissal can never hide a wheel that has since reopened.
    private var dismissalGeneration = 0

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        settings = settingsStore.settings
        model = RadialOverlayModel(appearance: Self.appearance(for: settingsStore.settings))
        panel = Self.makePanel(rootView: RadialOverlayView(model: model, pointer: pointer))
        apply(settingsStore.settings)
        positionPanel()
        // Render the resting (hidden) state once so the very first open animates.
        panel.contentView?.layoutSubtreeIfNeeded()

        settingsCancellable = settingsStore.$settings
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] settings in
                self?.apply(settings)
            }
    }

    func show(centeredAt point: NSPoint, layerIndex: Int = 0) {
        dismissalGeneration += 1
        center = point
        model.animatesLayerChange = false
        setLayer(layerIndex)
        set(\.selectedDirection, nil)
        setDragVector(CGVector(dx: 0, dy: 0))
        positionPanel()
        panel.orderFrontRegardless()
        // From .hidden this springs in; from a dismissal still in flight it
        // retargets the same animation, so a rapid re-open never flickers.
        set(\.phase, .open)
    }

    func setActiveLayer(_ layerIndex: Int) {
        model.animatesLayerChange = true
        setLayer(layerIndex)
    }

    func updateGesture(selection direction: WheelDirection?, dragVector: CGVector) {
        guard model.phase == .open else { return }
        set(\.selectedDirection, direction)
        setDragVector(dragVector)
    }

    /// Plays the out animation and orders the panel out when it finishes.
    /// Pass the fired direction to pulse its slot; nil for a cancel.
    func dismiss(firing direction: WheelDirection?) {
        guard model.phase == .open else { return }

        if let direction {
            set(\.selectedDirection, direction)
            model.phase = .fired(direction)
        } else {
            set(\.selectedDirection, nil)
            setDragVector(CGVector(dx: 0, dy: 0))
            model.phase = .cancelled
        }

        dismissalGeneration += 1
        let generation = dismissalGeneration
        let duration = direction == nil ? Self.cancelledDismissalDuration : Self.firedDismissalDuration
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self, generation == dismissalGeneration else { return }
            hide()
        }
    }

    /// Orders the panel out immediately and resets to the resting state.
    func hide() {
        dismissalGeneration += 1
        panel.orderOut(nil)

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            set(\.phase, .hidden)
            set(\.selectedDirection, nil)
            setDragVector(CGVector(dx: 0, dy: 0))
        }
    }

    private func apply(_ settings: QuickwheelSettings) {
        self.settings = settings
        iconCache = [:]
        set(\.appearance, Self.appearance(for: settings))
        setLayer(model.activeLayerIndex)
        if panel.isVisible {
            positionPanel()
        }
    }

    private func setLayer(_ layerIndex: Int) {
        let index = settings.clampedLayerIndex(layerIndex)
        var slots: [WheelDirection: OverlaySlotContent] = [:]
        for direction in WheelDirection.allCases {
            slots[direction] = slotContent(for: settings.slot(layerIndex: index, direction: direction), direction: direction)
        }

        set(\.activeLayerIndex, index)
        let name = settings.layers.indices.contains(index) ? settings.layers[index].name : ""
        set(\.layerName, name.trimmingCharacters(in: .whitespacesAndNewlines))
        set(\.slots, slots)
    }

    private func slotContent(for slot: QuickwheelSlot, direction: WheelDirection) -> OverlaySlotContent {
        let stepIndex = settingsStore.cycleIndex(forSlotID: slot.id, stepCount: slot.steps.count)
        let action = slot.step(at: stepIndex)
        let icon = cachedIcon(for: action, direction: direction)
        return OverlaySlotContent(
            title: action.resolvedTitle(fallback: direction),
            symbolName: icon.symbolName,
            image: icon.image,
            stepBadge: slot.steps.count > 1 ? "\(stepIndex + 1)/\(slot.steps.count)" : nil
        )
    }

    /// Icon resolution can hit the file system and NSWorkspace, so it runs
    /// once per action per settings change rather than on every open.
    private func cachedIcon(for action: QuickwheelAction, direction: WheelDirection) -> (symbolName: String, image: NSImage?) {
        if let icon = iconCache[action.id] {
            return icon
        }
        let icon = (
            symbolName: QuickwheelActionIconResolver.symbolName(for: action, fallback: direction),
            image: QuickwheelActionIconResolver.image(for: action)
        )
        iconCache[action.id] = icon
        return icon
    }

    private func positionPanel() {
        let size = model.layout.canvasSize
        let frame = NSRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        if panel.frame != frame {
            panel.setFrame(frame, display: false)
        }
    }

    private func set<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<RadialOverlayModel, Value>, _ value: Value) {
        if model[keyPath: keyPath] != value {
            model[keyPath: keyPath] = value
        }
    }

    private func setDragVector(_ vector: CGVector) {
        if pointer.dragVector != vector {
            pointer.dragVector = vector
        }
    }

    private static func appearance(for settings: QuickwheelSettings) -> OverlayAppearance {
        OverlayAppearance(
            wheelSize: CGFloat(settings.overlaySize),
            deadZoneRadius: CGFloat(settings.deadZoneRadius),
            showsLabels: settings.showOverlayLabels,
            centerSymbolName: QuickwheelSymbol.validatedName(settings.centerSymbolName, fallback: "command"),
            usesMultipleLayers: settings.usesMultipleLayers,
            layerCount: settings.layers.count
        )
    }

    private static func makePanel(rootView: RadialOverlayView) -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.level = .statusBar
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle,
            .stationary
        ]

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        return panel
    }
}
