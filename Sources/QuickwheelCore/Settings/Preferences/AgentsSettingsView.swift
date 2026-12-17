import SwiftUI

/// Placeholder for the Agents tab.
struct AgentsSettingsView: View {
    @ObservedObject var settingsStore: SettingsStore

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    var body: some View {
        Text("Agents")
            .foregroundStyle(.secondary)
            .frame(width: 520, height: 360)
    }
}
