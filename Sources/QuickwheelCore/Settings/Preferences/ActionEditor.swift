import SwiftUI

/// Form rows for one step: name, type, the kind's fields, and inline validation.
struct ActionFields: View {
    @Binding var action: QuickwheelAction
    let direction: WheelDirection

    var body: some View {
        TextField("Name", text: $action.title, prompt: Text(direction.displayName))

        Picker("Type", selection: $action.kind) {
            ForEach(ActionKind.allCases) { kind in
                Label(kind.displayName, systemImage: kind.symbolName).tag(kind)
                if kind == .none || kind == .launchApp || kind == .appleScript {
                    Divider()
                }
            }
        }

        kindFields

        if let issue = ActionValidation.issue(for: action) {
            IssueRow(message: issue)
        }
    }

    @ViewBuilder
    private var kindFields: some View {
        switch action.kind {
        case .none:
            EmptyView()

        case .openURL:
            TextField("URL", text: $action.urlString, prompt: Text("https://example.com"))

        case .openFile, .revealInFinder:
            LabeledContent("Path") {
                PathField(path: $action.filePath)
            }

        case .launchApp:
            AppChooser(action: $action)

        case .shellCommand:
            MultilineField(title: "Command", text: $action.shellCommand, prompt: "open -a Notes", monospaced: true, lines: 1...4)

        case .appleScript:
            MultilineField(title: "Script", text: $action.appleScript, prompt: "tell application \"Music\" to playpause", monospaced: true, lines: 3...10)

        case .pasteText:
            MultilineField(title: "Text", text: $action.text, prompt: "Text to paste", monospaced: false, lines: 2...8)

        case .keyboardShortcut:
            LabeledContent("Shortcut") {
                ShortcutRecorder(action: $action)
            }
        }
    }
}

/// A labeled multi-line field that spans the row width.
private struct MultilineField: View {
    let title: String
    @Binding var text: String
    let prompt: String
    let monospaced: Bool
    let lines: ClosedRange<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.Spacing.s) {
            Text(title)
            TextField(title, text: $text, prompt: Text(prompt), axis: .vertical)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .lineLimit(lines)
                .font(monospaced ? .system(.body, design: .monospaced) : .body)
        }
    }
}

struct IssueRow: View {
    let message: String

    var body: some View {
        Label {
            Text(message)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.warning)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

/// Icon rows: SF Symbol (or automatic) and an optional custom image.
struct IconFields: View {
    @Binding var action: QuickwheelAction
    let direction: WheelDirection

    var body: some View {
        LabeledContent("Symbol") {
            SymbolPickerButton(
                symbolName: $action.iconName,
                automaticSymbol: automaticSymbol,
                automaticImage: automaticImage
            )
        }
        LabeledContent("Image") {
            IconWell(iconImagePath: $action.iconImagePath)
        }
    }

    private var automaticAction: QuickwheelAction {
        var automatic = action
        automatic.iconName = ""
        automatic.iconImagePath = ""
        return automatic
    }

    private var automaticSymbol: String {
        QuickwheelActionIconResolver.symbolName(for: automaticAction, fallback: direction)
    }

    private var automaticImage: NSImage? {
        QuickwheelActionIconResolver.image(for: automaticAction)
    }
}
