import AppKit
import ApplicationServices

final class WindowRegistry {
    static let shared = WindowRegistry()

    private(set) var groups: [AppGroup] = []
    private var appObservers: [pid_t: AXObserver] = [:]
    private var appElements: [pid_t: AXUIElement] = [:]
    private var refreshScheduled = false
    private var focusCounter = 1
    private var windowFocusOrder: [String: Int] = [:]
    private var appFocusOrder: [String: Int] = [:]
    private var lastSelectedWindowIDByApp: [String: String] = [:]
    private var cachedWindowsByAppID: [String: [WindowRecord]] = [:]

    var frontmostPID: pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    func start() {
        AXUIElement.configureFastTimeout()
        observeWorkspace()
        refreshNow()
    }

    func refreshNow() {
        let preferences = PreferencesStore.shared.preferences
        let snapshots = CGWindowSnapshot.all()
        let snapshotsByPID = Dictionary(grouping: snapshots.filter { $0.layer == 0 }, by: \.pid)
        var groupMap = [String: [WindowRecord]]()
        var apps = [String: NSRunningApplication]()
        var names = [String: String]()

        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  app.activationPolicy == .regular,
                  !app.isTerminated else { continue }

            observe(app)
            let appID = Self.appID(app)
            let appName = app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? app.executableURL?.deletingPathExtension().lastPathComponent ?? appID
            apps[appID] = app
            names[appID] = appName

            let appElement = appElements[app.processIdentifier] ?? AXUIElementCreateApplication(app.processIdentifier)
            appElements[app.processIdentifier] = appElement
            let axWindows: [AXUIElement] = appElement.value(kAXWindowsAttribute) ?? []

            var windowsForApp = [WindowRecord]()
            for axWindow in axWindows {
                guard let window = makeWindowRecord(
                    axWindow,
                    app: app,
                    appID: appID,
                    appName: appName,
                    snapshots: snapshotsByPID[app.processIdentifier] ?? []
                ) else { continue }
                windowsForApp.append(window)
            }

            if windowsForApp.isEmpty {
                let cached = cachedWindowsByAppID[appID, default: []].filter { $0.pid == app.processIdentifier }
                if !cached.isEmpty {
                    groupMap[appID] = cached
                } else if let appRecord = makeAppRecord(app: app, appID: appID, appName: appName, appElement: appElement) {
                    groupMap[appID] = [appRecord]
                }
            } else {
                cachedWindowsByAppID[appID] = windowsForApp
                groupMap[appID] = windowsForApp
            }
        }

        let runningAppIDs = Set(apps.keys)
        cachedWindowsByAppID = cachedWindowsByAppID.filter { runningAppIDs.contains($0.key) }

        let newGroups = groupMap.compactMap { appID, windows -> AppGroup? in
            guard let app = apps[appID] else { return nil }
            let sortedWindows = windows.sorted {
                if $0.lastFocusOrder != $1.lastFocusOrder { return $0.lastFocusOrder > $1.lastFocusOrder }
                if $0.zOrder != $1.zOrder { return $0.zOrder < $1.zOrder }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            guard !sortedWindows.isEmpty else { return nil }
            let pinned = preferences.pinnedApps[appID]
            let bestZ = sortedWindows.map(\.zOrder).min() ?? Int.max
            let group = AppGroup(
                id: appID,
                appName: names[appID] ?? appID,
                app: app,
                icon: app.icon,
                windows: sortedWindows,
                pinnedIndex: pinned,
                lastFocusOrder: appFocusOrder[appID] ?? 0,
                bestZOrder: bestZ
            )
            if let previousID = lastSelectedWindowIDByApp[appID],
               let index = sortedWindows.firstIndex(where: { $0.id == previousID }) {
                group.selectedWindowIndex = index
            }
            return group
        }

        groups = sort(newGroups, preferences: preferences)
        markFrontmostIfPossible(snapshotsByPID: snapshotsByPID)
    }

    func groupsForDisplay() -> [AppGroup] {
        refreshNow()
        return groups
    }

    func markSelected(_ group: AppGroup) {
        if let window = group.selectedWindow {
            lastSelectedWindowIDByApp[group.id] = window.id
        }
    }

    func focus(_ window: WindowRecord) {
        DebugLog.write("focus app=\(window.appName) title=\(window.displayTitle) minimized=\(window.isMinimized) hidden=\(window.app.isHidden)")
        focusCounter += 1
        windowFocusOrder[window.id] = focusCounter
        appFocusOrder[window.appID] = focusCounter
        let wasHidden = window.app.isHidden
        let wasMinimized = window.isMinimized
        if window.isMinimized {
            window.axElement.setBool(kAXMinimizedAttribute, false)
        }
        window.app.unhide()
        focusAXWindow(window)
        window.app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        DispatchQueue.main.async { [weak self] in
            self?.focusAXWindow(window)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.focusAXWindow(window)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            self?.focusAXWindow(window)
            self?.reopenIfNeeded(window, wasHidden: wasHidden, wasMinimized: wasMinimized)
        }
    }

    func close(_ window: WindowRecord) {
        if let closeButton: AXUIElement = window.axElement.value(kAXCloseButtonAttribute) {
            closeButton.perform(kAXPressAction)
        }
    }

    func toggleMinimized(_ window: WindowRecord) {
        window.axElement.setBool(kAXMinimizedAttribute, !window.isMinimized)
    }

    func forceQuit(_ group: AppGroup) {
        group.app.forceTerminate()
    }

    func groupForShortcut(appID: String) -> AppGroup? {
        refreshNow()
        return groups.first { $0.id == appID }
    }

    func frontmostGroupID() -> String? {
        guard let pid = frontmostPID else { return nil }
        return groups.first { $0.app.processIdentifier == pid }?.id
    }

    private func focusAXWindow(_ window: WindowRecord) {
        if window.role == kAXWindowRole {
            let appElement = appElements[window.pid] ?? AXUIElementCreateApplication(window.pid)
            appElements[window.pid] = appElement
            AXUIElementSetAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, window.axElement)
            window.axElement.setBool(kAXMainAttribute, true)
            window.axElement.setBool(kAXFocusedAttribute, true)
        }
        window.axElement.perform(kAXRaiseAction)
    }

    private func reopenIfNeeded(_ window: WindowRecord, wasHidden: Bool, wasMinimized: Bool) {
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let needsDockStyleReopen = frontmostPID != window.pid || (isDockReopenSensitive(window.app) && (wasHidden || wasMinimized))
        DebugLog.write("focus verify app=\(window.appName) frontmostPID=\(frontmostPID.map(String.init) ?? "nil") targetPID=\(window.pid) hiddenBefore=\(wasHidden) minimizedBefore=\(wasMinimized) reopen=\(needsDockStyleReopen)")
        guard needsDockStyleReopen,
              let bundleURL = window.app.bundleURL else { return }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration) { app, error in
            if let error {
                DebugLog.write("dockStyleReopen failed app=\(window.appName) error=\(error.localizedDescription)")
                return
            }
            DebugLog.write("dockStyleReopen ok app=\(window.appName) pid=\(app?.processIdentifier ?? -1)")
        }
    }

    private func isDockReopenSensitive(_ app: NSRunningApplication) -> Bool {
        let identifiers = [
            app.bundleIdentifier ?? "",
            app.localizedName ?? "",
            app.bundleURL?.lastPathComponent ?? ""
        ].map { $0.lowercased() }
        return identifiers.contains { value in
            value.contains("com.tencent.qq") || value == "qq" || value == "qq.app"
        }
    }

    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        let notifications: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]
        for name in notifications {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleRefresh()
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in self?.scheduleRefresh() }
    }

    private func observe(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard appObservers[pid] == nil else { return }
        let appElement = AXUIElementCreateApplication(pid)
        appElements[pid] = appElement
        var observer: AXObserver?
        guard AXObserverCreate(pid, WindowRegistry.axCallback, &observer) == .success,
              let observer else { return }

        let context = Unmanaged.passUnretained(self).toOpaque()
        let notifications = [
            kAXApplicationActivatedNotification,
            kAXFocusedWindowChangedNotification,
            kAXMainWindowChangedNotification,
            kAXWindowCreatedNotification,
            kAXUIElementDestroyedNotification,
            kAXWindowMiniaturizedNotification,
            kAXWindowDeminiaturizedNotification,
            kAXApplicationHiddenNotification,
            kAXApplicationShownNotification
        ]
        for notification in notifications {
            AXObserverAddNotification(observer, appElement, notification as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        appObservers[pid] = observer
    }

    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            self.refreshNow()
        }
    }

    private static let axCallback: AXObserverCallback = { _, _, _, context in
        guard let context else { return }
        let registry = Unmanaged<WindowRegistry>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async {
            registry.scheduleRefresh()
        }
    }

    private func makeWindowRecord(_ axWindow: AXUIElement, app: NSRunningApplication, appID: String, appName: String, snapshots: [CGWindowSnapshot]) -> WindowRecord? {
        let attrs = axWindow.values([
            kAXTitleAttribute,
            kAXRoleAttribute,
            kAXSubroleAttribute,
            kAXMinimizedAttribute,
            axFullscreenAttribute
        ])

        let role = attrs[kAXRoleAttribute] as? String ?? ""
        guard role == kAXWindowRole else { return nil }
        let subrole = attrs[kAXSubroleAttribute] as? String ?? ""
        if !subrole.isEmpty && subrole != kAXStandardWindowSubrole && subrole != kAXDialogSubrole {
            return nil
        }

        let title = attrs[kAXTitleAttribute] as? String ?? ""
        let position = axWindow.point(kAXPositionAttribute)
        let size = axWindow.size(kAXSizeAttribute)
        if let size, (size.width < 10 || size.height < 10) { return nil }
        if title.isEmpty && size == nil { return nil }

        let snapshot = matchSnapshot(title: title, position: position, size: size, snapshots: snapshots)
        let cgID = snapshot?.id
        let id: String
        if let cgID {
            id = "wid:\(cgID)"
        } else {
            let rect = CGRect(origin: position ?? .zero, size: size ?? .zero)
            id = "pid:\(app.processIdentifier):\(title):\(Int(rect.origin.x)):\(Int(rect.origin.y)):\(Int(rect.width)):\(Int(rect.height))"
        }

        return WindowRecord(
            id: id,
            pid: app.processIdentifier,
            appID: appID,
            appName: appName,
            app: app,
            axElement: axWindow,
            cgWindowID: cgID,
            title: title,
            role: role,
            subrole: subrole,
            position: position,
            size: size,
            isMinimized: attrs[kAXMinimizedAttribute] as? Bool ?? false,
            isFullscreen: attrs[axFullscreenAttribute] as? Bool ?? false,
            zOrder: snapshot?.zOrder ?? Int.max,
            lastFocusOrder: windowFocusOrder[id] ?? 0
        )
    }

    private func makeAppRecord(app: NSRunningApplication, appID: String, appName: String, appElement: AXUIElement) -> WindowRecord? {
        guard app.activationPolicy == .regular else { return nil }
        let id = "app:\(appID):\(app.processIdentifier)"
        return WindowRecord(
            id: id,
            pid: app.processIdentifier,
            appID: appID,
            appName: appName,
            app: app,
            axElement: appElement,
            cgWindowID: nil,
            title: appName,
            role: kAXApplicationRole,
            subrole: "",
            position: nil,
            size: nil,
            isMinimized: false,
            isFullscreen: false,
            zOrder: Int.max,
            lastFocusOrder: appFocusOrder[appID] ?? 0
        )
    }

    private func matchSnapshot(title: String, position: CGPoint?, size: CGSize?, snapshots: [CGWindowSnapshot]) -> CGWindowSnapshot? {
        if let exactTitle = snapshots.first(where: { !$0.title.isEmpty && $0.title == title }) {
            return exactTitle
        }
        guard let position, let size else { return snapshots.first }
        let axRect = CGRect(origin: position, size: size)
        return snapshots.min { lhs, rhs in
            distance(lhs.bounds, axRect) < distance(rhs.bounds, axRect)
        }
    }

    private func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        abs(a.origin.x - b.origin.x) +
        abs(a.origin.y - b.origin.y) +
        abs(a.width - b.width) +
        abs(a.height - b.height)
    }

    private func sort(_ groups: [AppGroup], preferences: Preferences) -> [AppGroup] {
        var normal = groups
        normal.sort {
            if $0.lastFocusOrder != $1.lastFocusOrder { return $0.lastFocusOrder > $1.lastFocusOrder }
            if $0.bestZOrder != $1.bestZOrder { return $0.bestZOrder < $1.bestZOrder }
            return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }

        guard !preferences.pinnedApps.isEmpty else { return normal }
        var pinned = [Int: AppGroup]()
        normal.removeAll { group in
            if let index = preferences.pinnedApps[group.id] {
                pinned[index] = group
                return true
            }
            return false
        }

        var result = [AppGroup]()
        var normalIndex = 0
        let total = normal.count + pinned.count
        for index in 0..<total {
            if let group = pinned[index] {
                result.append(group)
            } else if normalIndex < normal.count {
                result.append(normal[normalIndex])
                normalIndex += 1
            }
        }
        while normalIndex < normal.count {
            result.append(normal[normalIndex])
            normalIndex += 1
        }
        return result
    }

    private func markFrontmostIfPossible(snapshotsByPID: [pid_t: [CGWindowSnapshot]]? = nil) {
        guard let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        let appID = Self.appID(frontmost)
        focusCounter += 1
        appFocusOrder[appID] = focusCounter

        let appElement = appElements[frontmost.processIdentifier] ?? AXUIElementCreateApplication(frontmost.processIdentifier)
        appElements[frontmost.processIdentifier] = appElement
        if let focused: AXUIElement = appElement.value(kAXFocusedWindowAttribute),
           let record = makeWindowRecord(
                focused,
                app: frontmost,
                appID: appID,
                appName: frontmost.localizedName ?? appID,
                snapshots: snapshotsByPID?[frontmost.processIdentifier] ?? CGWindowSnapshot.all().filter { $0.pid == frontmost.processIdentifier }
           ) {
            windowFocusOrder[record.id] = focusCounter
            lastSelectedWindowIDByApp[appID] = record.id
        }
    }

    static func appID(_ app: NSRunningApplication) -> String {
        app.bundleIdentifier ??
        app.bundleURL?.path ??
        app.executableURL?.path ??
        "pid:\(app.processIdentifier)"
    }
}
