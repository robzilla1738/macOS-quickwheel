import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Shows the chosen app's icon and name; choose from running apps, an open
/// panel, or drop an .app bundle.
struct AppChooser: View {
    @Binding var action: QuickwheelAction
    @State private var isDropTargeted = false

    private var bundleID: String { action.bundleIdentifier.trimmedForQuickwheel }
    private var appURL: URL? {
        bundleID.isEmpty ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    var body: some View {
        HStack(spacing: Metrics.Spacing.m) {
            Group {
                if let appURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                        .resizable()
                } else {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: Metrics.Spacing.xxs) {
                Text(appURL.map(Self.displayName) ?? (bundleID.isEmpty ? "No app chosen" : "App not found"))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !bundleID.isEmpty {
                    Text(bundleID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
            .help(appURL?.path ?? bundleID)

            Spacer(minLength: Metrics.Spacing.s)

            Menu {
                ForEach(Self.runningApps, id: \.bundleIdentifier) { app in
                    Button {
                        if let url = app.bundleURL { choose(url) }
                    } label: {
                        Label {
                            Text(app.localizedName ?? app.bundleIdentifier ?? "")
                        } icon: {
                            Image(nsImage: Self.menuIcon(app.icon))
                        }
                    }
                }
                Divider()
                Button("Other…", action: openPanel)
            } label: {
                Text("Choose…")
            } primaryAction: {
                openPanel()
            }
            .fixedSize()
            .help("Choose an app. The arrow lists running apps.")
        }
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            FileDrop.loadFirstURL(from: providers) { url in
                if url.pathExtension == "app" { choose(url) } else { NSSound.beep() }
            }
        }
        .modifier(DropHighlight(isTargeted: isDropTargeted))
    }

    private func openPanel() {
        if let url = FileDrop.choose(title: "Choose App", types: [.applicationBundle]) {
            choose(url)
        }
    }

    private func choose(_ url: URL) {
        guard let identifier = Bundle(url: url)?.bundleIdentifier else {
            NSSound.beep()
            return
        }
        // Rename the slot unless the person named it: an empty name, or the
        // previous app's name, follows the new app.
        let previousName = NSWorkspace.shared.urlForApplication(withBundleIdentifier: action.bundleIdentifier).map(Self.displayName)
        action.bundleIdentifier = identifier
        if action.title.trimmedForQuickwheel.isEmpty || action.title == previousName {
            action.title = Self.displayName(url)
        }
        // The wheel shows the app's own icon; a leftover symbol would only confuse.
        action.iconName = ""
    }

    private static func displayName(_ url: URL) -> String {
        // The file name, as people know the app; some apps localize their display name.
        url.deletingPathExtension().lastPathComponent
    }

    private static var runningApps: [NSRunningApplication] {
        let ownID = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { app in
                guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != ownID else { return false }
                return seen.insert(id).inserted
            }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private static func menuIcon(_ icon: NSImage?) -> NSImage {
        let image = (icon?.copy() as? NSImage) ?? NSImage()
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}

/// Path field with Choose… and drag-and-drop. Paths may use ~.
struct PathField: View {
    @Binding var path: String
    @State private var isDropTargeted = false

    var body: some View {
        HStack(spacing: Metrics.Spacing.s) {
            TextField("Path", text: $path, prompt: Text("~/Documents/Notes.md"))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.leading)
                .labelsHidden()
                .help(path)
            Button("Choose…") {
                if let url = FileDrop.choose(title: "Choose File or Folder", types: [], allowsDirectories: true) {
                    path = Self.abbreviated(url.path)
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            FileDrop.loadFirstURL(from: providers) { path = Self.abbreviated($0.path) }
        }
        .modifier(DropHighlight(isTargeted: isDropTargeted))
    }

    static func abbreviated(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}

/// Square well for a custom icon image; drop an image or choose one.
struct IconWell: View {
    @Binding var iconImagePath: String
    @State private var isDropTargeted = false

    private var image: NSImage? {
        iconImagePath.trimmedForQuickwheel.isEmpty ? nil : QuickwheelIconStore.image(forIconPath: iconImagePath)
    }

    var body: some View {
        HStack(spacing: Metrics.Spacing.s) {
            ZStack {
                RoundedRectangle(cornerRadius: Metrics.Radius.control, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
                RoundedRectangle(cornerRadius: Metrics.Radius.control, style: .continuous)
                    .strokeBorder(
                        isDropTargeted ? Color.accentColor : Color.hairline,
                        style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: image == nil && !isDropTargeted ? [3] : [])
                    )
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(3)
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: Metrics.controlHeight, height: Metrics.controlHeight)
            .help("Drop an image here")
            .accessibilityLabel("Custom image")

            Button(image == nil ? "Choose…" : "Change…", action: chooseImage)

            if image != nil {
                Button("Remove") { iconImagePath = "" }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            FileDrop.loadFirstURL(from: providers, importImage)
        }
    }

    private func chooseImage() {
        if let url = FileDrop.choose(title: "Choose Icon Image", types: [.image]) {
            importImage(from: url)
        }
    }

    private func importImage(from url: URL) {
        guard NSImage(contentsOf: url) != nil, let path = try? QuickwheelIconStore.importImage(from: url) else {
            NSSound.beep()
            return
        }
        iconImagePath = path
    }
}
