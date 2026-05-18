import AppKit
import CoreGraphics

final class SwitcherController: NSObject {
    private let registry: WindowRegistry
    private let hotKeys: HotKeyManager
    private let preferencesStore: PreferencesStore
    private lazy var panel = SwitcherPanel(delegate: self)
    private var currentGroups: [AppGroup] = []
    private var selectedIndex = 0
    private var savedMousePosition: CGPoint?
    private var nativeDockSessionActive = false
    private var nativeDockDismissWorkItem: DispatchWorkItem?
    private var recentVisibilityIntents: [String: VisibilityWheelIntent] = [:]
    private let visibilityIntentRepeatInterval: TimeInterval = 0.8
    private var contextMenuTracking = false

    init(registry: WindowRegistry, hotKeys: HotKeyManager, preferencesStore: PreferencesStore) {
        self.registry = registry
        self.hotKeys = hotKeys
        self.preferencesStore = preferencesStore
        super.init()
    }

    var isVisible: Bool {
        panel.isVisible || nativeDockSessionActive
    }

    func show(step: SwitcherStep) {
        if preferencesStore.preferences.switcherMode == .macOSDock {
            showNativeDock(step: step)
            return
        }
        endNativeDockSession(restoreMouse: false)

        if panel.isVisible {
            moveSelection(step)
            return
        }

        currentGroups = registry.groupsForDisplay()
        guard !currentGroups.isEmpty else {
            NSSound.beep()
            return
        }

        selectedIndex = initialSelection(step: step)
        if preferencesStore.preferences.mouseWarp {
            savedMousePosition = NSEvent.mouseLocation
        }
        render()
        warpMouseIfNeeded()
    }

    func moveSelection(_ step: SwitcherStep) {
        guard !currentGroups.isEmpty else { return }
        let delta = step == .next ? 1 : -1
        selectedIndex = (selectedIndex + delta + currentGroups.count) % currentGroups.count
        render()
        warpMouseIfNeeded()
    }

    func confirm() {
        guard currentGroups.indices.contains(selectedIndex),
              let window = currentGroups[selectedIndex].selectedWindow else {
            DebugLog.write("confirm failed selectedIndex=\(selectedIndex) groups=\(currentGroups.count)")
            cancel()
            return
        }
        DebugLog.write("confirm app=\(currentGroups[selectedIndex].displayName) window=\(window.displayTitle)")
        let shouldRestoreMouse = !nativeDockSessionActive
        endNativeDockSession(restoreMouse: false)
        if shouldRestoreMouse {
            restoreMouseIfNeeded()
        }
        panel.orderOut(nil)
        registry.markSelected(currentGroups[selectedIndex])
        registry.focus(window)
    }

    func cancel(restoreMouse: Bool = true) {
        endNativeDockSession(restoreMouse: restoreMouse)
        if restoreMouse {
            restoreMouseIfNeeded()
        }
        panel.orderOut(nil)
    }

    func dismissForLongPress(pointerMode: LongPressPointerMode, originalMousePosition: CGPoint?) {
        let beforeWarp = savedMousePosition ?? originalMousePosition
        let centerScreen = screen(containing: beforeWarp ?? NSEvent.mouseLocation) ?? targetScreen()
        endNativeDockSession(restoreMouse: false)
        panel.orderOut(nil)

        switch pointerMode {
        case .restoreBeforeWarp:
            if let beforeWarp {
                MouseCoordinates.warpToCocoaPoint(beforeWarp)
            }
        case .keepCurrent:
            break
        case .screenCenter:
            if let centerScreen {
                MouseCoordinates.warpToCocoaPoint(CGPoint(x: centerScreen.frame.midX, y: centerScreen.frame.midY))
            }
        }
        savedMousePosition = nil
    }

    func optionReleased() {
        if preferencesStore.preferences.holdMode && isVisible {
            confirm()
        }
    }

    func cycleWindowInSelectedGroup(forward: Bool) {
        guard currentGroups.indices.contains(selectedIndex) else { return }
        currentGroups[selectedIndex].rotateSelectedWindow(forward: forward)
        registry.markSelected(currentGroups[selectedIndex])
        if nativeDockSessionActive, !panel.isVisible {
            renderNativeDock()
        } else {
            render()
        }
    }

    func cycleCurrentAppWindow(forward: Bool) {
        registry.refreshNow()
        guard let frontID = registry.frontmostGroupID(),
              let group = registry.groups.first(where: { $0.id == frontID }),
              !group.windows.isEmpty else {
            return
        }
        if let currentID = group.windows.firstIndex(where: { $0.pid == registry.frontmostPID }) {
            group.selectedWindowIndex = currentID
        }
        group.rotateSelectedWindow(forward: forward)
        if let window = group.selectedWindow {
            registry.markSelected(group)
            registry.focus(window)
        }
    }

    func activateShortcut(appID: String) {
        guard let group = registry.groupForShortcut(appID: appID),
              let window = group.selectedWindow else { return }

        if registry.frontmostGroupID() == group.id {
            group.app.hide()
        } else {
            registry.markSelected(group)
            registry.focus(window)
        }
    }

    func dockWheel(appName: String, forward: Bool) {
        guard let group = groupForDockWheel(appName: appName) else { return }
        handleWheel(for: group, forward: forward)
    }

    func switcherWheel(at screenPoint: CGPoint, deltaY: Int64) {
        if nativeDockSessionActive, !panel.isVisible {
            nativeDockWheel(at: screenPoint, deltaY: deltaY)
            return
        }
        guard panel.isVisible else { return }
        var shouldRender = false
        if let index = panel.switcherView.iconIndex(atScreenPoint: screenPoint),
           currentGroups.indices.contains(index) {
            shouldRender = selectedIndex != index
            selectedIndex = index
        }
        guard currentGroups.indices.contains(selectedIndex) else { return }
        let group = currentGroups[selectedIndex]
        if handleWheel(for: group, forward: deltaY > 0) {
            shouldRender = true
        }
        if shouldRender {
            render()
            warpMouseIfNeeded()
        }
    }

    func pointerDown(at screenPoint: CGPoint, button: PointerButton) -> Bool {
        if contextMenuTracking {
            return false
        }
        guard panel.isVisible else {
            if nativeDockSessionActive {
                endNativeDockSession(restoreMouse: false)
            }
            return false
        }
        let hitIndex = button == .left
            ? panel.switcherView.index(atScreenPoint: screenPoint)
            : panel.switcherView.iconIndex(atScreenPoint: screenPoint)
        if let index = hitIndex,
           currentGroups.indices.contains(index) {
            DebugLog.write("switcher pointerDown item index=\(index) button=\(button) app=\(currentGroups[index].displayName)")
            if button == .left {
                selectedIndex = index
                confirm()
                return true
            }
            return false
        }
        let clickedInsidePanel = panel.switcherView.containsScreenPoint(screenPoint)
        DebugLog.write("switcher pointerDown nonIcon button=\(button) insidePanel=\(clickedInsidePanel) point=\(screenPoint)")
        cancel(restoreMouse: false)
        return clickedInsidePanel
    }

    private func render() {
        guard let screen = targetScreen() else { return }
        panel.show(
            groups: currentGroups,
            selectedIndex: selectedIndex,
            layoutMode: preferencesStore.preferences.switcherLayoutMode,
            on: screen
        )
    }

    private func initialSelection(step: SwitcherStep) -> Int {
        if step == .previous { return max(0, currentGroups.count - 1) }
        guard let frontmost = registry.frontmostPID else { return 0 }
        return currentGroups.firstIndex(where: { $0.app.processIdentifier != frontmost }) ?? 0
    }

    private func targetScreen() -> NSScreen? {
        switch preferencesStore.preferences.displayMonitor {
        case .primary:
            return NSScreen.screens.first
        case .mouse:
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.screens.first
        }
    }

    private func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first(where: { $0.frame.contains(point) })
    }

    private func warpMouseIfNeeded() {
        guard preferencesStore.preferences.mouseWarp,
              panel.isVisible,
              let center = panel.switcherView.selectedItemCenterInScreen() else { return }
        MouseCoordinates.warpToCocoaPoint(center)
    }

    private func restoreMouseIfNeeded() {
        guard preferencesStore.preferences.mouseWarp,
              let savedMousePosition else { return }
        MouseCoordinates.warpToCocoaPoint(savedMousePosition)
        self.savedMousePosition = nil
    }

    private func showNativeDock(step: SwitcherStep) {
        if nativeDockSessionActive, !currentGroups.isEmpty {
            let delta = step == .next ? 1 : -1
            selectedIndex = (selectedIndex + delta + currentGroups.count) % currentGroups.count
            renderNativeDock()
            return
        }

        currentGroups = registry.groupsForDisplay()
        guard !currentGroups.isEmpty else {
            NSSound.beep()
            return
        }

        selectedIndex = initialSelection(step: step)
        if preferencesStore.preferences.mouseWarp {
            savedMousePosition = NSEvent.mouseLocation
        }
        nativeDockSessionActive = true
        panel.orderOut(nil)
        renderNativeDock()
    }

    private func nativeDockWheel(at screenPoint: CGPoint, deltaY: Int64) {
        guard !currentGroups.isEmpty else { return }
        let quartzPoint = MouseCoordinates.quartzPoint(fromCocoaPoint: screenPoint)
        if let appName = DockElementResolver.appNameUnderCursor(at: quartzPoint),
           let index = currentGroups.firstIndex(where: { $0.displayName.localizedCaseInsensitiveCompare(appName) == .orderedSame }) {
            selectedIndex = index
        }
        guard currentGroups.indices.contains(selectedIndex) else { return }
        if handleWheel(for: currentGroups[selectedIndex], forward: deltaY > 0) {
            renderNativeDock()
        }
    }

    private func renderNativeDock() {
        guard currentGroups.indices.contains(selectedIndex),
              let screen = targetScreen() else { return }
        nativeDockSessionActive = true
        if !NativeDockBridge.show(groups: currentGroups, selectedIndex: selectedIndex, on: screen) {
            nativeDockSessionActive = false
            render()
            warpMouseIfNeeded()
            return
        }
        scheduleNativeDockDismiss()
    }

    private func scheduleNativeDockDismiss() {
        nativeDockDismissWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.endNativeDockSession(restoreMouse: false)
        }
        nativeDockDismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: item)
    }

    private func endNativeDockSession(restoreMouse: Bool) {
        nativeDockDismissWorkItem?.cancel()
        nativeDockDismissWorkItem = nil
        if nativeDockSessionActive, restoreMouse {
            restoreMouseIfNeeded()
        }
        nativeDockSessionActive = false
    }

    private func groupForDockWheel(appName: String) -> AppGroup? {
        if let group = registry.groups.first(where: { $0.displayName.localizedCaseInsensitiveCompare(appName) == .orderedSame }) {
            return group
        }
        registry.refreshNow()
        return registry.groups.first { $0.displayName.localizedCaseInsensitiveCompare(appName) == .orderedSame }
    }

    @discardableResult
    private func handleWheel(for group: AppGroup, forward: Bool) -> Bool {
        if forward && group.windows.count > 1 {
            group.rotateSelectedWindow(forward: true)
            registry.markSelected(group)
            if let window = group.selectedWindow {
                registry.focus(window)
            }
            return true
        }

        switch preferencesStore.preferences.dockWheelVisibilityMode {
        case .directional:
            return setVisibility(for: group, hidden: !forward, directionForward: forward)
        case .toggle:
            return toggleVisibility(for: group, directionForward: forward)
        }
    }

    private func toggleVisibility(for group: AppGroup, directionForward: Bool) -> Bool {
        let now = Date.timeIntervalSinceReferenceDate
        if let recent = recentVisibilityIntents[group.id],
           recent.directionForward == directionForward,
           now - recent.timestamp < visibilityIntentRepeatInterval {
            return false
        }
        let hidden = effectiveHiddenState(for: group, now: now)
        return setVisibility(for: group, hidden: !hidden, directionForward: directionForward, now: now)
    }

    private func setVisibility(for group: AppGroup, hidden: Bool, directionForward: Bool, now: TimeInterval = Date.timeIntervalSinceReferenceDate) -> Bool {
        if let recent = recentVisibilityIntents[group.id],
           recent.targetHidden == hidden,
           now - recent.timestamp < visibilityIntentRepeatInterval {
            return false
        }

        let isHidden = effectiveHiddenState(for: group, now: now)
        if hidden {
            guard !isHidden else { return false }
            recentVisibilityIntents[group.id] = VisibilityWheelIntent(targetHidden: true, directionForward: directionForward, timestamp: now)
            group.app.hide()
            return true
        }

        guard isHidden || !group.app.isActive else { return false }
        recentVisibilityIntents[group.id] = VisibilityWheelIntent(targetHidden: false, directionForward: directionForward, timestamp: now)
        registry.markSelected(group)
        if let window = group.selectedWindow {
            registry.focus(window)
        } else {
            group.app.unhide()
            group.app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        }
        return true
    }

    private func effectiveHiddenState(for group: AppGroup, now: TimeInterval) -> Bool {
        if let recent = recentVisibilityIntents[group.id],
           now - recent.timestamp < visibilityIntentRepeatInterval {
            return recent.targetHidden
        }
        return group.app.isHidden
    }
}

private struct VisibilityWheelIntent {
    let targetHidden: Bool
    let directionForward: Bool
    let timestamp: TimeInterval
}

extension SwitcherController: SwitcherViewDelegate {
    func switcherViewSelectionChanged(_ index: Int) {
        selectedIndex = index
        if currentGroups.indices.contains(index) {
            registry.markSelected(currentGroups[index])
        }
    }

    func switcherViewConfirm(_ index: Int) {
        selectedIndex = index
        confirm()
    }

    func switcherViewShowContextMenu(_ index: Int, at point: NSPoint) {
        guard currentGroups.indices.contains(index) else { return }
        selectedIndex = index
        let group = currentGroups[index]
        let menu = NSMenu()

        add(menu, "Focus Window") { [weak self] in self?.confirm() }
        add(menu, group.selectedWindow?.isMinimized == true ? "Restore Window" : "Minimize Window") { [weak self, weak group] in
            guard let group, let window = group.selectedWindow else { return }
            self?.registry.toggleMinimized(window)
            self?.panel.orderOut(nil)
        }
        add(menu, "Close Window") { [weak self, weak group] in
            guard let group, let window = group.selectedWindow else { return }
            self?.registry.close(window)
            self?.panel.orderOut(nil)
        }
        add(menu, "Quit App (Force)") { [weak self, weak group] in
            guard let group else { return }
            self?.registry.forceQuit(group)
            self?.panel.orderOut(nil)
        }

        menu.addItem(.separator())
        let pinMenu = NSMenu()
        let pinRoot = NSMenuItem(title: "Pin to Position", action: nil, keyEquivalent: "")
        pinRoot.submenu = pinMenu
        menu.addItem(pinRoot)
        for position in 0..<10 {
            add(pinMenu, "Position \(position + 1)") { [weak self, weak group] in
                guard let self, let group else { return }
                self.preferencesStore.update { prefs in
                    if prefs.pinnedApps[group.id] == position {
                        prefs.pinnedApps.removeValue(forKey: group.id)
                    } else {
                        prefs.pinnedApps[group.id] = position
                    }
                }
                self.currentGroups = self.registry.groupsForDisplay()
                self.render()
            }
        }

        menu.addItem(.separator())
        let currentShortcut = preferencesStore.preferences.appShortcuts[group.id]?.displayString
        add(menu, currentShortcut.map { "Shortcut: \($0)" } ?? "Record Shortcut...") { [weak self, weak group] in
            guard let self, let group else { return }
            let appID = group.id
            let appName = group.displayName
            self.panel.orderOut(nil)
            self.hotKeys.recordShortcut(for: appName) { combo in
                guard let combo else { return }
                self.preferencesStore.update { prefs in
                    prefs.appShortcuts[appID] = combo
                    prefs.globalShortcutApps.insert(appID)
                }
            }
            Notice.show("Press a shortcut", subtitle: appName)
        }

        let globalTitle = preferencesStore.preferences.globalShortcutApps.contains(group.id) ? "Global Shortcut: On" : "Global Shortcut: Off"
        add(menu, globalTitle) { [weak self, weak group] in
            guard let self, let group else { return }
            self.preferencesStore.update { prefs in
                if prefs.globalShortcutApps.contains(group.id) {
                    prefs.globalShortcutApps.remove(group.id)
                } else {
                    prefs.globalShortcutApps.insert(group.id)
                }
            }
        }

        contextMenuTracking = true
        NSMenu.popUpContextMenu(menu, with: NSApp.currentEvent!, for: panel.switcherView)
        contextMenuTracking = false
    }

    func switcherViewCancelFromPointer() {
        cancel(restoreMouse: false)
    }

    private func add(_ menu: NSMenu, _ title: String, handler: @escaping () -> Void) {
        let target = MenuAction(handler)
        let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
        item.target = target
        item.representedObject = target
        menu.addItem(item)
    }
}

final class MenuAction: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func run() {
        handler()
    }
}
