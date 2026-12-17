import AppKit
import SwiftUI

enum PreferencesTab: Int, CaseIterable {
    case general
    case wheel
    case agents

    var title: String {
        switch self {
        case .general: "General"
        case .wheel: "Wheel"
        case .agents: "Agents"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .wheel: "circle.grid.cross"
        case .agents: "curlybraces"
        }
    }
}

/// Settings window with General, Wheel, and Agents toolbar tabs. The window
/// resizes to each tab's content.
final class PreferencesWindowController: NSWindowController {
    private let tabController = PreferencesTabViewController()

    init(settingsStore: SettingsStore, actionRunner: ActionRunner, configurationService: ConfigurationService) {
        tabController.tabStyle = .toolbar

        for tab in PreferencesTab.allCases {
            let content: NSViewController = switch tab {
            case .general: Self.host(GeneralSettingsView(settingsStore: settingsStore))
            case .wheel: Self.host(WheelSettingsView(settingsStore: settingsStore, actionRunner: actionRunner, configurationService: configurationService))
            case .agents: Self.host(AgentsSettingsView(service: configurationService))
            }
            content.title = tab.title
            let item = NSTabViewItem(viewController: content)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)
            tabController.addTabViewItem(item)
        }

        let window = NSWindow(contentViewController: tabController)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        super.init(window: window)

        select(.wheel)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func select(_ tab: PreferencesTab) {
        tabController.selectedTabViewItemIndex = tab.rawValue
        tabController.fitWindowToSelectedTab(animated: false)
        window?.title = tab.title
    }

    /// Shows the window on a tab and brings the app forward.
    func show(_ tab: PreferencesTab) {
        select(tab)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func host(_ view: some View) -> NSViewController {
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = [.preferredContentSize]
        return controller
    }
}

private final class PreferencesTabViewController: NSTabViewController {
    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        fitWindowToSelectedTab(animated: true)
    }

    /// Resizes the window to the selected tab's preferred size, keeping the
    /// top edge in place.
    func fitWindowToSelectedTab(animated: Bool) {
        guard
            let window = view.window,
            tabViewItems.indices.contains(selectedTabViewItemIndex),
            let content = tabViewItems[selectedTabViewItemIndex].viewController
        else { return }

        var size = content.preferredContentSize
        if size == .zero { size = content.view.fittingSize }
        guard size.width > 0, size.height > 0 else { return }

        let currentFrame = window.frame
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: currentFrame.minX, y: currentFrame.maxY - frame.height)
        window.setFrame(frame, display: true, animate: animated && window.isVisible)
    }
}
