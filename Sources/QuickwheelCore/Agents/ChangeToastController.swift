import AppKit
import SwiftUI

/// A small notice under the menu-bar icon when something outside the settings
/// window changes the wheel, with Undo.
final class ChangeToastController {
    private var panel: NSPanel?
    private var dismissWork: DispatchWorkItem?
    private let model = ChangeToastModel()
    private let anchorFrame: () -> NSRect?

    /// `anchorFrame` returns the status item's screen frame.
    init(anchorFrame: @escaping () -> NSRect?) {
        self.anchorFrame = anchorFrame
    }

    func show(_ change: ExternalChange, onUndo: @escaping () -> Void) {
        model.change = change
        model.state = .shown
        model.onUndo = { [weak self] in
            onUndo()
            self?.model.state = .undone
            self?.scheduleDismiss(after: 1.4)
        }
        model.onHoverChanged = { [weak self] hovering in
            if hovering {
                self?.dismissWork?.cancel()
            } else {
                self?.scheduleDismiss(after: 2.5)
            }
        }
        model.onClose = { [weak self] in self?.dismiss() }

        let panel = panel ?? makePanel()
        self.panel = panel
        position(panel)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            panel.animator().alphaValue = 1
        }
        scheduleDismiss(after: change.failed ? 9 : 6)
    }

    func dismiss() {
        dismissWork?.cancel()
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.2
            panel.animator().alphaValue = 0
        } completionHandler: {
            panel.orderOut(nil)
        }
    }

    private func scheduleDismiss(after delay: TimeInterval) {
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: ChangeToastView.width, height: 72),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = FirstMouseHostingView(rootView: ChangeToastView(model: model))
        return panel
    }

    private func position(_ panel: NSPanel) {
        let size = panel.contentView?.fittingSize ?? NSSize(width: ChangeToastView.width, height: 72)
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? .zero
        var origin: NSPoint
        if let anchor = anchorFrame(), anchor != .zero {
            origin = NSPoint(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 6)
        } else {
            origin = NSPoint(x: visible.maxX - size.width - 12, y: visible.maxY - size.height - 8)
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class ChangeToastModel: ObservableObject {
    enum State { case shown, undone }

    @Published var change = ExternalChange(source: "", changes: [], canUndo: false)
    @Published var state = State.shown
    var onUndo: () -> Void = {}
    var onHoverChanged: (Bool) -> Void = { _ in }
    var onClose: () -> Void = {}
}

private struct ChangeToastView: View {
    static let width: CGFloat = 340

    @ObservedObject var model: ChangeToastModel

    private var change: ExternalChange { model.change }

    private var title: String {
        if model.state == .undone { return "Change undone" }
        return change.failed ? "\(change.source) couldn't change your wheel" : "\(change.source) changed your wheel"
    }

    private var detail: String {
        let lines = change.failed ? change.issues : change.changes
        guard let first = lines.first else { return "" }
        return lines.count > 1 ? "\(first) and \(lines.count - 1) more" : first
    }

    private var symbol: String {
        if model.state == .undone { return "arrow.uturn.backward.circle.fill" }
        return change.failed ? "exclamationmark.triangle.fill" : "circle.grid.cross.fill"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(change.failed && model.state == .shown ? Color.orange : Color.accentColor)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if model.state == .shown, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help((change.failed ? change.issues : change.changes).joined(separator: "\n"))

            if model.state == .shown, change.canUndo {
                Button("Undo", action: model.onUndo)
                    .controlSize(.small)
                    .keyboardShortcut("z", modifiers: .command)
            } else if model.state == .shown {
                Button(action: model.onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: Self.width)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .onHover(perform: model.onHoverChanged)
        .accessibilityElement(children: .contain)
    }
}
