import SwiftUI

/// A popup-style button that opens a searchable SF Symbol grid.
/// An empty `symbolName` means "Automatic" when `automaticSymbol` is set.
struct SymbolPickerButton: View {
    @Binding var symbolName: String
    /// The symbol shown when the value is automatic. Nil disables "Automatic".
    var automaticSymbol: String?
    var automaticImage: NSImage?
    @State private var isPresented = false

    private var isAutomatic: Bool {
        automaticSymbol != nil && symbolName.trimmedForQuickwheel.isEmpty
    }

    private var displayedSymbol: String {
        QuickwheelSymbol.validatedName(isAutomatic ? (automaticSymbol ?? "") : symbolName, fallback: "questionmark.square.dashed")
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: Metrics.Spacing.s) {
                Group {
                    if isAutomatic, let automaticImage {
                        Image(nsImage: automaticImage).resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: displayedSymbol)
                    }
                }
                .frame(width: 16, height: 16)

                if isAutomatic {
                    Text("Automatic")
                }

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .help(isAutomatic ? "Automatic icon" : symbolName)
        .accessibilityLabel("Icon")
        .accessibilityValue(isAutomatic ? "Automatic" : symbolName)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            SymbolPickerPopover(
                selection: $symbolName,
                allowsAutomatic: automaticSymbol != nil,
                dismiss: { isPresented = false }
            )
        }
    }
}

private struct SymbolPickerPopover: View {
    @Binding var selection: String
    let allowsAutomatic: Bool
    let dismiss: () -> Void
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private let columns = Array(repeating: GridItem(.fixed(32), spacing: Metrics.Spacing.xs), count: 9)

    private var results: [String] { SymbolCatalog.search(query) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Metrics.Spacing.s) {
                TextField("Search symbols", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .onSubmit { if let first = results.first { choose(first) } }

                if allowsAutomatic {
                    Button("Automatic") { choose("") }
                        .help("Use the app or file icon when there is one, otherwise the action type's symbol")
                }
            }
            .padding(Metrics.Spacing.m)

            Divider()

            ScrollView {
                if query.trimmedForQuickwheel.isEmpty {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Metrics.Spacing.xs) {
                        ForEach(SymbolCatalog.groups) { group in
                            Section {
                                ForEach(group.symbols, id: \.self, content: cell)
                            } header: {
                                Text(group.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, Metrics.Spacing.s)
                            }
                        }
                    }
                    .padding(Metrics.Spacing.m)
                } else if results.isEmpty {
                    Text("No symbols match “\(query)”")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Metrics.Spacing.xs) {
                        ForEach(results, id: \.self, content: cell)
                    }
                    .padding(Metrics.Spacing.m)
                }
            }
        }
        .frame(width: 356, height: 380)
        .onAppear { searchFocused = true }
    }

    private func cell(_ name: String) -> some View {
        SymbolCell(name: name, isSelected: name == selection) { choose(name) }
    }

    private func choose(_ name: String) {
        selection = name
        dismiss()
    }
}

private struct SymbolCell: View {
    let name: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 15))
                .frame(width: 32, height: 32)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(
                    RoundedRectangle(cornerRadius: Metrics.Radius.control, style: .continuous)
                        .fill(isSelected ? Color.accentColor : (isHovered ? Color.hoverFill : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(name)
        .accessibilityLabel(name)
    }
}
