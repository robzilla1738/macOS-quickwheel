import AppKit
import Combine
import Sparkle
import UniformTypeIdentifiers

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settingsStore = SettingsStore(userDefaults: QuickwheelConfigurationFiles.settingsDefaults)
    private lazy var history = SettingsHistory(fileURL: QuickwheelConfigurationFiles.historyURL)
    private lazy var configurationService = ConfigurationService(
        settingsStore: settingsStore,
        history: history,
        actionRunner: actionRunner
    )
    private lazy var agentBridge = AgentBridge(service: configurationService)
    private lazy var changeToast = ChangeToastController { [weak self] in
        guard let button = self?.statusItem?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }
    private lazy var updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )
    private lazy var actionRunner = ActionRunner()
    private lazy var overlayController = OverlayWindowController(settingsStore: settingsStore)
    private lazy var preferencesController = PreferencesWindowController(
        settingsStore: settingsStore,
        actionRunner: actionRunner,
        configurationService: configurationService
    )
    private lazy var onboardingController = OnboardingWindowController(
        recheckHandler: { [weak self] in
            self?.checkAccessibilityAndStartInput(prompt: false)
        }
    )

    private var inputController: InputController?
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    public override init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = updaterController
        configureStatusItem()
        settingsStore.$settings
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rebuildStatusMenu()
                self?.updateStatusItemIcon()
            }
            .store(in: &cancellables)
        history.$entries
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildStatusMenu() }
            .store(in: &cancellables)
        configurationService.externalChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] change in
                self?.changeToast.show(change) { self?.configurationService.undo() }
            }
            .store(in: &cancellables)
        configurationService.statusProvider = { [weak self] in
            (AccessibilityPermission.isTrusted(prompt: false), self?.inputController?.isRunning == true)
        }
        agentBridge.start()
        if CommandLineTool.isBundled {
            AgentSkill.refreshIfInstalled(commandPath: CommandLineTool.bundledURL.path)
        }
        checkAccessibilityAndStartInput(prompt: true)
    }

    public func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(handleURL)
    }

    /// `quickwheel://run?layer=2&direction=up`, `quickwheel://settings`, `quickwheel://undo`.
    private func handleURL(_ url: URL) {
        guard url.scheme?.lowercased() == "quickwheel" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        switch url.host?.lowercased() {
        case "run":
            guard
                let layer = Int(value("layer") ?? "1"),
                let direction = WheelDirection(rawValue: (value("direction") ?? "").lowercased())
            else { return }
            _ = configurationService.run(layerNumber: layer, direction: direction)
        case "undo":
            configurationService.undo()
        case "settings", "preferences", nil:
            openPreferences(nil)
        default:
            break
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        inputController?.stop()
    }

    @objc private func openPreferences(_ sender: Any?) {
        preferencesController.show(.wheel)
    }

    @objc private func toggleEnabled(_ sender: Any?) {
        settingsStore.update { settings in
            settings.isEnabled.toggle()
        }
    }

    @objc private func runDirectionFromMenu(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String else { return }

        let components = rawValue.split(separator: ":", maxSplits: 1)
        let layerIndex: Int
        let rawDirection: String

        if components.count == 2, let parsedLayer = Int(components[0]) {
            layerIndex = parsedLayer
            rawDirection = String(components[1])
        } else {
            layerIndex = 0
            rawDirection = rawValue
        }

        guard let direction = WheelDirection(rawValue: rawDirection) else { return }

        configurationService.runSlot(settingsStore.settings.slot(layerIndex: layerIndex, direction: direction))
    }

    @objc private func loadPresetFromMenu(_ sender: NSMenuItem) {
        guard
            let presetID = sender.representedObject as? String,
            let preset = QuickwheelPreset.starterSets.first(where: { $0.id == presetID })
        else {
            return
        }

        var settings = settingsStore.settings
        let presetLayer = preset.settings.layers.first ?? WheelLayer()
        for direction in WheelDirection.allCases {
            settings.layers[0].setSlot(presetLayer.slot(for: direction).withRegeneratedIDs(), for: direction)
        }
        configurationService.replace(with: settings, source: preset.name)
    }

    @objc private func undoLastChange(_ sender: Any?) {
        configurationService.undo()
    }

    @objc private func importConfiguration(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)

        let panel = NSOpenPanel()
        panel.title = "Load Quickwheel Configuration"
        panel.message = "Choose a Quickwheel JSON configuration file."
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json]

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        do {
            let response = configurationService.apply(try Data(contentsOf: url), source: url.lastPathComponent)
            if !response.ok {
                showAlert(
                    title: "Could Not Load Configuration",
                    message: response.errors.map(\.description).joined(separator: "\n")
                )
            }
        } catch {
            showAlert(
                title: "Could Not Load Configuration",
                message: error.localizedDescription
            )
        }
    }

    @objc private func openConfigurationFolder(_ sender: Any?) {
        do {
            try QuickwheelConfigurationFiles.ensureDirectory()
            NSWorkspace.shared.open(QuickwheelConfigurationFiles.directoryURL)
        } catch {
            showAlert(
                title: "Could Not Open Configuration Folder",
                message: error.localizedDescription
            )
        }
    }

    @objc private func exportConfiguration(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)

        let panel = NSSavePanel()
        panel.title = "Save Quickwheel Configuration"
        panel.nameFieldStringValue = "Quickwheel Configuration.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        do {
            let data = try settingsStore.encodedSettings()
            try data.write(to: url, options: [.atomic])
        } catch {
            showAlert(
                title: "Could Not Save Configuration",
                message: error.localizedDescription
            )
        }
    }

    @objc private func checkAccessibilityFromMenu(_ sender: Any?) {
        checkAccessibilityAndStartInput(prompt: true)
    }

    @objc private func checkForUpdates(_ sender: Any?) {
        updaterController.checkForUpdates(sender)
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.imagePosition = .imageOnly
        statusItem = item
        updateStatusItemIcon()
        rebuildStatusMenu()
    }

    private func rebuildStatusMenu() {
        guard let statusItem else { return }

        let settings = settingsStore.settings
        let menu = NSMenu()

        let titleItem = NSMenuItem(title: "Quickwheel", action: nil, keyEquivalent: "")
        titleItem.image = statusImage(named: settings.menuBarSymbolName, accessibilityDescription: "Quickwheel")
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(.separator())

        let enabledItem = NSMenuItem(
            title: "Enable Quickwheel",
            action: #selector(toggleEnabled(_:)),
            keyEquivalent: ""
        )
        enabledItem.target = self
        enabledItem.state = settings.isEnabled ? .on : .off
        menu.addItem(enabledItem)

        let triggerItem = NSMenuItem(
            title: "Trigger: \(settings.triggerModifier.shortcutDescription)",
            action: nil,
            keyEquivalent: ""
        )
        triggerItem.image = statusImage(named: "cursorarrow.click", accessibilityDescription: "Trigger")
        triggerItem.isEnabled = false
        menu.addItem(triggerItem)

        if settings.usesMultipleLayers {
            let layerHintItem = NSMenuItem(
                title: "Hold 1–9 to pick a layer",
                action: nil,
                keyEquivalent: ""
            )
            layerHintItem.image = statusImage(named: "square.3.layers.3d", accessibilityDescription: "Layers")
            layerHintItem.isEnabled = false
            menu.addItem(layerHintItem)
        }

        let runMenu = NSMenu()
        let showsAllLayers = settings.usesMultipleLayers

        for (layerIndex, layer) in settings.layers.enumerated() {
            if layerIndex > 0, !showsAllLayers {
                break
            }

            // With up to nine layers, skip empty alternates so the Run Action
            // menu lists only the primary layer plus the ones actually in use.
            if layerIndex > 0, !layer.hasRunnableSlot {
                continue
            }

            let directionItems = WheelDirection.allCases.map { direction -> NSMenuItem in
                let slot = layer.slot(for: direction)
                let action = slot.primaryAction
                var title = "\(action.resolvedTitle(fallback: direction)) - \(action.kind.displayName)"
                if slot.steps.count > 1 {
                    title = "\(action.resolvedTitle(fallback: direction)) - \(slot.steps.count) steps"
                }

                let item = NSMenuItem(
                    title: title,
                    action: #selector(runDirectionFromMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = "\(layerIndex):\(direction.rawValue)"
                item.image = menuImage(for: action, direction: direction)
                item.isEnabled = slot.isRunnable
                return item
            }

            if showsAllLayers {
                let layerMenu = NSMenu()
                directionItems.forEach { layerMenu.addItem($0) }
                let layerItem = NSMenuItem(title: layer.name, action: nil, keyEquivalent: "")
                layerItem.image = statusImage(
                    named: "\(layerIndex + 1).circle",
                    accessibilityDescription: layer.name
                )
                layerItem.submenu = layerMenu
                runMenu.addItem(layerItem)
            } else {
                directionItems.forEach { runMenu.addItem($0) }
            }
        }

        let runItem = NSMenuItem(title: "Run Action", action: nil, keyEquivalent: "")
        runItem.submenu = runMenu
        menu.addItem(runItem)

        let presetMenu = NSMenu()
        for preset in QuickwheelPreset.starterSets {
            let item = NSMenuItem(
                title: preset.name,
                action: #selector(loadPresetFromMenu(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = preset.id
            item.image = statusImage(named: preset.symbolName, accessibilityDescription: preset.name)
            presetMenu.addItem(item)
        }

        let presetItem = NSMenuItem(title: "Load Starter Set", action: nil, keyEquivalent: "")
        presetItem.submenu = presetMenu
        menu.addItem(presetItem)

        menu.addItem(.separator())

        if let latest = history.latest {
            let undoItem = NSMenuItem(
                title: "Undo Change from \(latest.source)",
                action: #selector(undoLastChange(_:)),
                keyEquivalent: ""
            )
            undoItem.target = self
            undoItem.image = statusImage(named: "arrow.uturn.backward", accessibilityDescription: "Undo")
            undoItem.toolTip = latest.changes.joined(separator: "\n")
            menu.addItem(undoItem)
        }

        let openConfigFolderItem = NSMenuItem(
            title: "Open Configuration Folder",
            action: #selector(openConfigurationFolder(_:)),
            keyEquivalent: ""
        )
        openConfigFolderItem.target = self
        openConfigFolderItem.image = statusImage(named: "folder", accessibilityDescription: "Open Configuration Folder")
        menu.addItem(openConfigFolderItem)

        let importItem = NSMenuItem(
            title: "Load Configuration...",
            action: #selector(importConfiguration(_:)),
            keyEquivalent: ""
        )
        importItem.target = self
        importItem.image = statusImage(named: "square.and.arrow.down", accessibilityDescription: "Load")
        menu.addItem(importItem)

        let exportItem = NSMenuItem(
            title: "Save Configuration...",
            action: #selector(exportConfiguration(_:)),
            keyEquivalent: ""
        )
        exportItem.target = self
        exportItem.image = statusImage(named: "square.and.arrow.up", accessibilityDescription: "Save")
        menu.addItem(exportItem)

        menu.addItem(.separator())

        let preferencesItem = NSMenuItem(
            title: "Customize Wheel...",
            action: #selector(openPreferences(_:)),
            keyEquivalent: ","
        )
        preferencesItem.target = self
        preferencesItem.image = statusImage(named: "slider.horizontal.3", accessibilityDescription: "Customize")
        menu.addItem(preferencesItem)

        let permissionItem = NSMenuItem(
            title: "Check Accessibility Permission",
            action: #selector(checkAccessibilityFromMenu(_:)),
            keyEquivalent: ""
        )
        permissionItem.target = self
        permissionItem.image = statusImage(named: "hand.raised", accessibilityDescription: "Accessibility")
        menu.addItem(permissionItem)

        let updatesItem = NSMenuItem(
            title: "Check for Updates...",
            action: #selector(checkForUpdates(_:)),
            keyEquivalent: ""
        )
        updatesItem.target = self
        updatesItem.image = statusImage(named: "arrow.down.circle", accessibilityDescription: "Check for Updates")
        menu.addItem(updatesItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Quickwheel",
            action: #selector(quit(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func updateStatusItemIcon() {
        guard let button = statusItem?.button else { return }

        button.image = statusImage(
            named: settingsStore.settings.menuBarSymbolName,
            accessibilityDescription: "Quickwheel"
        )
        button.image?.isTemplate = true
        button.toolTip = settingsStore.settings.isEnabled ? "Quickwheel" : "Quickwheel Disabled"
    }

    private func checkAccessibilityAndStartInput(prompt: Bool) {
        guard AccessibilityPermission.isTrusted(prompt: prompt) else {
            inputController?.stop()
            inputController = nil
            onboardingController.showPermissionRequired()
            return
        }

        onboardingController.close()

        if inputController == nil {
            let controller = InputController(
                overlayController: overlayController,
                settingsStore: settingsStore,
                actionRunner: actionRunner
            )
            inputController = controller
        }

        guard inputController?.isRunning != true else { return }

        if inputController?.start() != true {
            onboardingController.showEventTapUnavailable()
        }
    }

    /// App, file and custom-image actions show their picture; others a symbol.
    private func menuImage(for action: QuickwheelAction, direction: WheelDirection) -> NSImage? {
        if let image = QuickwheelActionIconResolver.image(for: action)?.copy() as? NSImage {
            image.size = NSSize(width: 16, height: 16)
            return image
        }
        return statusImage(
            named: QuickwheelActionIconResolver.symbolName(for: action, fallback: direction),
            accessibilityDescription: action.resolvedTitle(fallback: direction)
        )
    }

    private func statusImage(named symbolName: String, accessibilityDescription: String) -> NSImage? {
        let image = NSImage(
            systemSymbolName: symbolName.trimmedForQuickwheel,
            accessibilityDescription: accessibilityDescription
        ) ?? NSImage(
            systemSymbolName: "command.circle",
            accessibilityDescription: accessibilityDescription
        )
        image?.isTemplate = true
        return image
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
