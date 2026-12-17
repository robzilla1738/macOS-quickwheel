import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Click-to-record shortcut field. Writes the normalized `shortcutKey`
/// string plus `shortcutKeyCode`/`shortcutModifiers` so configs stay
/// compatible with hand-written JSON.
struct ShortcutRecorder: View {
    @Binding var action: QuickwheelAction
    @StateObject private var recorder = KeyRecorder()
    @State private var isTextEntryPresented = false

    private var effectiveShortcut: ParsedQuickwheelShortcut? {
        let shortcut = action.shortcutKey.trimmedForQuickwheel
        if shortcut.isEmpty {
            return ParsedQuickwheelShortcut(keyCode: action.shortcutKeyCode, modifiers: action.shortcutModifiers)
        }
        return QuickwheelShortcutParser.parse(shortcut)
    }

    var body: some View {
        HStack(spacing: Metrics.Spacing.s) {
            Button {
                recorder.isRecording ? recorder.stop() : recorder.start(onRecord: record)
            } label: {
                recorderLabel
            }
            .buttonStyle(RecorderButtonStyle(isRecording: recorder.isRecording))
            .help(recorder.isRecording ? "Press a shortcut, or Escape to cancel" : "Click to record a shortcut")
            .accessibilityLabel("Shortcut")
            .accessibilityValue(effectiveShortcut.map { KeyGlyphs.spokenName(for: $0) } ?? action.shortcutKey)
            .background(FrameReader(frame: $recorder.frameInWindow))

            Button {
                isTextEntryPresented = true
            } label: {
                Image(systemName: "character.cursor.ibeam")
            }
            .buttonStyle(.borderless)
            .help("Type the shortcut as text, like cmd+shift+p")
            .accessibilityLabel("Type shortcut as text")
            .popover(isPresented: $isTextEntryPresented, arrowEdge: .bottom) {
                ShortcutTextEntry(initialText: action.shortcutKey, apply: apply, dismiss: { isTextEntryPresented = false })
            }
        }
        .onDisappear { recorder.stop() }
    }

    @ViewBuilder
    private var recorderLabel: some View {
        if recorder.isRecording {
            HStack(spacing: Metrics.Spacing.xxs) {
                if recorder.liveModifiers.isEmpty {
                    Text("Press shortcut…").foregroundStyle(.secondary)
                } else {
                    KeycapRow(glyphs: KeyGlyphs.modifierGlyphs(recorder.liveModifiers))
                }
            }
        } else if let effectiveShortcut {
            KeycapRow(glyphs: KeyGlyphs.glyphs(for: effectiveShortcut))
        } else {
            Text(action.shortcutKey).foregroundStyle(Color.warning)
        }
    }

    private func record(keyCode: Int, modifiers: ShortcutModifiers) {
        action.shortcutKeyCode = keyCode
        action.shortcutModifiers = modifiers
        action.shortcutKey = QuickwheelShortcutParser.normalizedDisplayName(keyCode: keyCode, modifiers: modifiers)
    }

    private func apply(_ text: String) -> Bool {
        let trimmed = text.trimmedForQuickwheel
        guard let parsed = QuickwheelShortcutParser.parse(trimmed) else { return false }
        action.shortcutKey = trimmed
        action.shortcutKeyCode = parsed.keyCode
        action.shortcutModifiers = parsed.modifiers
        return true
    }
}

private struct RecorderButtonStyle: ButtonStyle {
    let isRecording: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12))
            .padding(.horizontal, Metrics.Spacing.xs)
            .frame(minWidth: 120, minHeight: Metrics.controlHeight, maxHeight: Metrics.controlHeight)
            .background(
                RoundedRectangle(cornerRadius: Metrics.Radius.control, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.Radius.control, style: .continuous)
                    .strokeBorder(isRecording ? Color.accentColor : Color.hairline, lineWidth: isRecording ? 2 : 1)
            )
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct KeycapRow: View {
    let glyphs: [String]

    var body: some View {
        HStack(spacing: Metrics.Spacing.xxs) {
            ForEach(Array(glyphs.enumerated()), id: \.offset) { _, glyph in
                Text(glyph)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 16)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.Radius.keycap, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
            }
        }
    }
}

private struct ShortcutTextEntry: View {
    @State var initialText: String
    let apply: (String) -> Bool
    let dismiss: () -> Void
    @State private var isInvalid = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.Spacing.s) {
            HStack(spacing: Metrics.Spacing.s) {
                TextField("cmd+shift+p", text: $initialText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .focused($isFocused)
                    .onSubmit(submit)
                    .onChange(of: initialText) { _ in isInvalid = false }
                Button("Apply", action: submit)
                    .keyboardShortcut(.defaultAction)
            }

            Label(
                isInvalid ? "Not a shortcut Quickwheel understands." : "Examples: cmd+k, ctrl+space, opt+shift+f, f5",
                systemImage: isInvalid ? "exclamationmark.triangle.fill" : "info.circle"
            )
            .font(.caption)
            .foregroundStyle(isInvalid ? Color.warning : Color.secondary)
        }
        .padding(Metrics.Spacing.m)
        .frame(width: 300)
        .onAppear { isFocused = true }
    }

    private func submit() {
        if apply(initialText) {
            dismiss()
        } else {
            isInvalid = true
            NSSound.beep()
        }
    }
}

/// Captures the next key press in the app while recording.
final class KeyRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var liveModifiers: ShortcutModifiers = []
    var frameInWindow: CGRect = .zero

    private var monitor: Any?
    private var onRecord: ((Int, ShortcutModifiers) -> Void)?

    func start(onRecord: @escaping (Int, ShortcutModifiers) -> Void) {
        stop()
        self.onRecord = onRecord
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handle(event) ?? event
        }
        NotificationCenter.default.addObserver(self, selector: #selector(windowResignedKey), name: NSWindow.didResignKeyNotification, object: nil)
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        onRecord = nil
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        if isRecording { isRecording = false }
        if !liveModifiers.isEmpty { liveModifiers = [] }
    }

    @objc private func windowResignedKey() {
        stop()
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .flagsChanged:
            liveModifiers = ShortcutModifiers(event.modifierFlags)
            return nil

        case .keyDown:
            let modifiers = ShortcutModifiers(event.modifierFlags)
            if Int(event.keyCode) == kVK_Escape, modifiers.isEmpty {
                stop()
            } else {
                onRecord?(Int(event.keyCode), modifiers)
                stop()
            }
            return nil

        default:
            // A click elsewhere cancels; a click on the recorder toggles it itself.
            if let window = event.window, let contentView = window.contentView {
                let point = event.locationInWindow
                let flipped = CGPoint(x: point.x, y: contentView.bounds.height - point.y)
                if !frameInWindow.contains(flipped) { stop() }
            }
            return event
        }
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        NotificationCenter.default.removeObserver(self)
    }
}

private extension ShortcutModifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.control) { insert(.control) }
    }
}

/// Reports a view's frame in window content coordinates (top-left origin).
private struct FrameReader: View {
    @Binding var frame: CGRect

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { frame = proxy.frame(in: .global) }
                .onChange(of: proxy.frame(in: .global)) { frame = $0 }
        }
    }
}
