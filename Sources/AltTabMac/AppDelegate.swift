import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferencesStore = PreferencesStore.shared
    private let registry = WindowRegistry.shared
    private let hotKeys = HotKeyManager()
    private let updateChecker = UpdateChecker()
    private var menuController: MenuController?
    private var permissionRetryTimer: Timer?
    private lazy var switcher = SwitcherController(registry: registry, hotKeys: hotKeys, preferencesStore: preferencesStore)

    func applicationDidFinishLaunching(_ notification: Notification) {
        PermissionService.shared.showStartupPermissionReminderIfNeeded()
        if preferencesStore.preferences.hideSystemDock {
            SystemDockController.applyHidden()
        }
        registry.start()
        hotKeys.delegate = self
        hotKeys.start()
        startPermissionRetryIfNeeded()
        menuController = MenuController(preferencesStore: preferencesStore, registry: registry, hotKeys: hotKeys, updateChecker: updateChecker)
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionRetryTimer?.invalidate()
        hotKeys.stop()
    }

    private func startPermissionRetryIfNeeded() {
        guard !hotKeys.isActive else { return }
        permissionRetryTimer?.invalidate()
        permissionRetryTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self else { return }
            if PermissionService.shared.accessibilityGranted {
                self.hotKeys.start()
                self.registry.refreshNow()
                if self.hotKeys.isActive {
                    timer.invalidate()
                    self.permissionRetryTimer = nil
                    let shortcut = self.preferencesStore.preferences.switcherShortcut?.displayString ?? "configured shortcut"
                    Notice.show("AltTabMac is ready", subtitle: "\(shortcut) is active")
                }
            }
        }
    }
}

extension AppDelegate: HotKeyManagerDelegate {
    func hotKeyManagerShowSwitcher(step: SwitcherStep) {
        switcher.show(step: step)
    }

    func hotKeyManagerOptionReleased() {
        switcher.optionReleased()
    }

    func hotKeyManagerCancelSwitcher() {
        switcher.cancel()
    }

    func hotKeyManagerConfirmSwitcher() {
        switcher.confirm()
    }

    func hotKeyManagerCycleWindowInSelectedGroup(forward: Bool) {
        switcher.cycleWindowInSelectedGroup(forward: forward)
    }

    func hotKeyManagerCycleCurrentAppWindow(forward: Bool) {
        switcher.cycleCurrentAppWindow(forward: forward)
    }

    func hotKeyManagerActivateShortcut(appID: String) {
        switcher.activateShortcut(appID: appID)
    }

    func hotKeyManagerDockWheel(appName: String, forward: Bool) {
        switcher.dockWheel(appName: appName, forward: forward)
    }

    func hotKeyManagerSwitcherWheel(at screenPoint: CGPoint, deltaY: Int64) {
        switcher.switcherWheel(at: screenPoint, deltaY: deltaY)
    }

    func hotKeyManagerPointerDown(at screenPoint: CGPoint, button: PointerButton) -> Bool {
        switcher.pointerDown(at: screenPoint, button: button)
    }

    func hotKeyManagerIsSwitcherVisible() -> Bool {
        switcher.isVisible
    }

    func hotKeyManagerLongPressSwitcherShortcut(originalMousePosition: CGPoint?) {
        let preferences = preferencesStore.preferences
        switcher.dismissForLongPress(pointerMode: preferences.longPressPointerMode, originalMousePosition: originalMousePosition)
        LongPressActionRunner.run(preferences: preferences)
    }
}
