import AppKit

final class MenuController {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let preferencesStore: PreferencesStore
    private let registry: WindowRegistry
    private let hotKeys: HotKeyManager
    private let updateChecker: UpdateChecker
    private lazy var settingsWindow = SettingsWindowController(preferencesStore: preferencesStore, registry: registry, hotKeys: hotKeys)

    init(preferencesStore: PreferencesStore, registry: WindowRegistry, hotKeys: HotKeyManager, updateChecker: UpdateChecker) {
        self.preferencesStore = preferencesStore
        self.registry = registry
        self.hotKeys = hotKeys
        self.updateChecker = updateChecker
        configure()
    }

    private func configure() {
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.2.swap", accessibilityDescription: "AltTabMac")
        statusItem.button?.imagePosition = .imageOnly
        rebuildMenu()
        NotificationCenter.default.addObserver(forName: .preferencesChanged, object: nil, queue: .main) { [weak self] _ in
            self?.rebuildMenu()
        }
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        add(menu, "Check for Updates") { [weak self] in self?.updateChecker.check() }
        add(menu, "Settings") { [weak self] in self?.settingsWindow.show() }
        add(menu, "Open Config JSON") { [weak self] in self?.preferencesStore.openConfigFile() }
        menu.addItem(.separator())

        let hold = NSMenuItem(title: "Hold Mode", action: #selector(toggleHoldMode), keyEquivalent: "")
        hold.target = self
        hold.state = preferencesStore.preferences.holdMode ? .on : .off
        menu.addItem(hold)

        let warp = NSMenuItem(title: "Auto Mouse Warp", action: #selector(toggleMouseWarp), keyEquivalent: "")
        warp.target = self
        warp.state = preferencesStore.preferences.mouseWarp ? .on : .off
        menu.addItem(warp)

        let dockWheel = NSMenuItem(title: "Dock Wheel", action: #selector(toggleDockWheel), keyEquivalent: "")
        dockWheel.target = self
        dockWheel.state = preferencesStore.preferences.dockWheelEnabled ? .on : .off
        menu.addItem(dockWheel)

        let systemDock = NSMenuItem(title: "Hide macOS Dock", action: #selector(toggleSystemDockHidden), keyEquivalent: "")
        systemDock.target = self
        systemDock.state = preferencesStore.preferences.hideSystemDock ? .on : .off
        menu.addItem(systemDock)

        let monitorMenu = NSMenu()
        let monitorRoot = NSMenuItem(title: "Display Monitor", action: nil, keyEquivalent: "")
        monitorRoot.submenu = monitorMenu
        add(monitorMenu, "Primary Monitor") { [weak self] in
            self?.preferencesStore.update { $0.displayMonitor = .primary }
        }.state = preferencesStore.preferences.displayMonitor == .primary ? .on : .off
        add(monitorMenu, "Mouse Monitor") { [weak self] in
            self?.preferencesStore.update { $0.displayMonitor = .mouse }
        }.state = preferencesStore.preferences.displayMonitor == .mouse ? .on : .off
        menu.addItem(monitorRoot)

        let modeMenu = NSMenu()
        let modeRoot = NSMenuItem(title: "Switcher UI", action: nil, keyEquivalent: "")
        modeRoot.submenu = modeMenu
        add(modeMenu, "AltTabMac Dock") { [weak self] in
            self?.preferencesStore.update { $0.switcherMode = .customDock }
        }.state = preferencesStore.preferences.switcherMode == .customDock ? .on : .off
        add(modeMenu, "macOS Dock UI (Experimental)") { [weak self] in
            self?.preferencesStore.update { $0.switcherMode = .macOSDock }
            Notice.show("macOS Dock mode", subtitle: "Uses the system Dock when macOS allows it")
        }.state = preferencesStore.preferences.switcherMode == .macOSDock ? .on : .off
        menu.addItem(modeRoot)

        menu.addItem(.separator())
        add(menu, LoginItemService.isEnabled ? "Start at Login: On" : "Start at Login: Off") {
            LoginItemService.toggle()
        }
        add(menu, "Open Accessibility Settings") {
            PermissionService.shared.requestAccessibility()
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        add(menu, "Open Screen Recording Settings") {
            PermissionService.shared.requestScreenRecording()
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        menu.addItem(.separator())
        add(menu, "Quit") { NSApp.terminate(nil) }

        statusItem.menu = menu
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, handler: @escaping () -> Void) -> NSMenuItem {
        let target = MenuAction(handler)
        let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
        item.target = target
        item.representedObject = target
        menu.addItem(item)
        return item
    }

    @objc private func toggleHoldMode() {
        preferencesStore.update { $0.holdMode.toggle() }
    }

    @objc private func toggleMouseWarp() {
        preferencesStore.update { $0.mouseWarp.toggle() }
    }

    @objc private func toggleDockWheel() {
        preferencesStore.update { $0.dockWheelEnabled.toggle() }
    }

    @objc private func toggleSystemDockHidden() {
        SystemDockController.setHiddenPreference(!preferencesStore.preferences.hideSystemDock, preferencesStore: preferencesStore)
    }
}
