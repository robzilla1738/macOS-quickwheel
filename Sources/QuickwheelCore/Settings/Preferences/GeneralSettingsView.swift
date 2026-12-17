import ServiceManagement
import SwiftUI

struct GeneralSettingsView: View {
    @ObservedObject var settingsStore: SettingsStore
    @StateObject private var launchAtLogin = LaunchAtLogin()

    var body: some View {
        Form {
            Section {
                Toggle("Enable Quickwheel", isOn: binding(\.isEnabled))

                Picker("Activation modifier", selection: binding(\.triggerModifier)) {
                    ForEach(Array(TriggerModifier.allCases.enumerated()), id: \.element) { index, modifier in
                        if index > 0, index.isMultiple(of: 3) { Divider() }
                        Text(modifier.displayName).tag(modifier)
                    }
                }

                if launchAtLogin.isAvailable {
                    Toggle("Open at login", isOn: Binding(get: { launchAtLogin.isEnabled }, set: launchAtLogin.set))
                    if launchAtLogin.needsApproval {
                        LabeledContent {
                            Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                        } label: {
                            IssueRow(message: "Allow Quickwheel in Login Items to finish.")
                        }
                    }
                }
            } footer: {
                Text("Hold the modifier and click to open the wheel. Press 1–9 while holding it to switch layers.")
            }

            Section("Wheel") {
                SliderRow(title: "Dead zone", value: binding(\.deadZoneRadius), range: 12...120)
                SliderRow(title: "Wheel size", value: binding(\.overlaySize), range: 144...260)
                Toggle("Show slot labels", isOn: binding(\.showOverlayLabels))
            }

            Section("Icons") {
                LabeledContent("Menu bar") {
                    SymbolPickerButton(symbolName: binding(\.menuBarSymbolName))
                }
                LabeledContent("Wheel center") {
                    SymbolPickerButton(symbolName: binding(\.centerSymbolName))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 470)
        .onAppear(perform: launchAtLogin.refresh)
        .alert("Couldn't change Open at Login", isPresented: $launchAtLogin.hasError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(launchAtLogin.errorMessage)
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<QuickwheelSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settingsStore.settings[keyPath: keyPath] },
            set: { newValue in settingsStore.update { $0[keyPath: keyPath] = newValue } }
        )
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: Metrics.Spacing.m) {
                Slider(value: $value, in: range)
                    .labelsHidden()
                    .frame(width: 180)
                Text("\(Int(value.rounded())) pt")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }
}

/// Registers the app as a login item via SMAppService. Only offered when
/// running from an .app bundle (not `swift run`).
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var needsApproval = false
    @Published var hasError = false
    private(set) var errorMessage = ""

    let isAvailable = Bundle.main.bundleURL.pathExtension == "app"

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }

    func set(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
            hasError = true
        }
        refresh()
    }
}
