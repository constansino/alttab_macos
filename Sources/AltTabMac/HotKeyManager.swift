import AppKit
import CoreGraphics

protocol HotKeyManagerDelegate: AnyObject {
    func hotKeyManagerShowSwitcher(step: SwitcherStep)
    func hotKeyManagerOptionReleased()
    func hotKeyManagerCancelSwitcher()
    func hotKeyManagerConfirmSwitcher()
    func hotKeyManagerCycleWindowInSelectedGroup(forward: Bool)
    func hotKeyManagerCycleCurrentAppWindow(forward: Bool)
    func hotKeyManagerActivateShortcut(appID: String)
    func hotKeyManagerDockWheel(appName: String, forward: Bool)
    func hotKeyManagerSwitcherWheel(at screenPoint: CGPoint, deltaY: Int64)
    func hotKeyManagerPointerDown(at screenPoint: CGPoint, button: PointerButton) -> Bool
    func hotKeyManagerIsSwitcherVisible() -> Bool
}

enum PointerButton {
    case left
    case right
}

final class HotKeyManager {
    weak var delegate: HotKeyManagerDelegate?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var recordingAppID: String?
    private var recordingCompletion: ((KeyCombo?) -> Void)?
    private var suppressedMouseButtons = Set<Int>()

    var isActive: Bool {
        eventTap != nil
    }

    func start() {
        guard eventTap == nil else { return }
        let events: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .scrollWheel, .leftMouseDown, .rightMouseDown, .otherMouseDown, .otherMouseUp, .tapDisabledByTimeout, .tapDisabledByUserInput]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: HotKeyManager.callback,
            userInfo: pointer
        )
        guard let eventTap else { return }
        runLoopSource = CFMachPortCreateRunLoopSource(nil, eventTap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CGEvent.tapEnable(tap: eventTap, enable: true)
    }

    func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
    }

    func recordShortcut(for appID: String, completion: @escaping (KeyCombo?) -> Void) {
        recordingAppID = appID
        recordingCompletion = completion
    }

    private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let manager = Unmanaged<HotKeyManager>.fromOpaque(userInfo).takeUnretainedValue()
        return manager.handle(type: type, event: event)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        if type == .flagsChanged {
            if !event.flags.contains(.maskAlternate) {
                DispatchQueue.main.async { [weak self] in self?.delegate?.hotKeyManagerOptionReleased() }
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .scrollWheel {
            return handleScroll(event)
        }

        if type == .leftMouseDown {
            return handlePointerDown(event, button: .left)
        }

        if type == .rightMouseDown {
            return handlePointerDown(event, button: .right)
        }

        if type == .otherMouseDown {
            return handleOtherMouseDown(event)
        }

        if type == .otherMouseUp {
            return handleOtherMouseUp(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        if let recordingAppID {
            let combo = KeyCombo.from(event: event)
            let cancelled = combo.keyCode == 53
            self.recordingAppID = nil
            let completion = recordingCompletion
            recordingCompletion = nil
            DispatchQueue.main.async {
                completion?(cancelled ? nil : combo)
                if cancelled {
                    Notice.show("Shortcut recording cancelled", subtitle: recordingAppID)
                } else {
                    NSSound(named: "Glass")?.play()
                    Notice.show("Shortcut recorded", subtitle: recordingAppID)
                }
            }
            return nil
        }

        let flags = event.flags
        let option = flags.contains(.maskAlternate)
        let shift = flags.contains(.maskShift)
        let switcherVisible = delegate?.hotKeyManagerIsSwitcherVisible() ?? false
        let combo = KeyCombo.from(event: event)
        let preferences = PreferencesStore.shared.preferences

        if preferences.switcherShortcut == combo {
            DispatchQueue.main.async { [weak self] in
                self?.delegate?.hotKeyManagerShowSwitcher(step: .next)
            }
            return nil
        }

        if preferences.switcherPreviousShortcut == combo {
            DispatchQueue.main.async { [weak self] in
                self?.delegate?.hotKeyManagerShowSwitcher(step: .previous)
            }
            return nil
        }

        if option && keyCode == 50 {
            DispatchQueue.main.async { [weak self] in
                self?.delegate?.hotKeyManagerCycleCurrentAppWindow(forward: !shift)
            }
            return nil
        }

        if switcherVisible {
            switch keyCode {
            case 36, 49:
                DispatchQueue.main.async { [weak self] in self?.delegate?.hotKeyManagerConfirmSwitcher() }
                return nil
            case 53:
                DispatchQueue.main.async { [weak self] in self?.delegate?.hotKeyManagerCancelSwitcher() }
                return nil
            case 123, 126:
                DispatchQueue.main.async { [weak self] in self?.delegate?.hotKeyManagerCycleWindowInSelectedGroup(forward: false) }
                return nil
            case 124, 125:
                DispatchQueue.main.async { [weak self] in self?.delegate?.hotKeyManagerCycleWindowInSelectedGroup(forward: true) }
                return nil
            default:
                break
            }
        }

        if let appID = preferences.appShortcuts.first(where: { $0.value == combo })?.key,
           preferences.globalShortcutApps.contains(appID) {
            DispatchQueue.main.async { [weak self] in self?.delegate?.hotKeyManagerActivateShortcut(appID: appID) }
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    private func handleScroll(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        if delegate?.hotKeyManagerIsSwitcherVisible() == true {
            let delta = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            if delta != 0 {
                let screenPoint = MouseCoordinates.cocoaPoint(fromQuartzPoint: event.location)
                DispatchQueue.main.async { [weak self] in
                    self?.delegate?.hotKeyManagerSwitcherWheel(
                        at: screenPoint,
                        deltaY: delta
                    )
                }
                return nil
            }
        }

        guard PreferencesStore.shared.preferences.dockWheelEnabled else {
            return Unmanaged.passUnretained(event)
        }
        guard let appName = DockElementResolver.appNameUnderCursor(at: event.location) else {
            return Unmanaged.passUnretained(event)
        }
        let delta = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        if delta != 0 {
            DispatchQueue.main.async { [weak self] in
                self?.delegate?.hotKeyManagerDockWheel(appName: appName, forward: delta > 0)
            }
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    private func handlePointerDown(_ event: CGEvent, button: PointerButton) -> Unmanaged<CGEvent>? {
        guard delegate?.hotKeyManagerIsSwitcherVisible() == true else {
            return Unmanaged.passUnretained(event)
        }
        let screenPoint = MouseCoordinates.cocoaPoint(fromQuartzPoint: event.location)
        DebugLog.write("pointerDown event button=\(button) quartz=\(event.location) cocoa=\(screenPoint)")
        if delegate?.hotKeyManagerPointerDown(at: screenPoint, button: button) == true {
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    private func handleOtherMouseDown(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let combo = KeyCombo.fromMouse(event: event)
        let preferences = PreferencesStore.shared.preferences

        if recordingAppID != nil {
            self.recordingAppID = nil
            let completion = recordingCompletion
            recordingCompletion = nil
            suppressedMouseButtons.insert(combo.mouseButton)
            DispatchQueue.main.async {
                completion?(combo)
                NSSound(named: "Glass")?.play()
                Notice.show("Shortcut recorded", subtitle: combo.displayString)
            }
            return nil
        }

        if preferences.switcherShortcut == combo {
            suppressedMouseButtons.insert(combo.mouseButton)
            DispatchQueue.main.async { [weak self] in
                self?.delegate?.hotKeyManagerShowSwitcher(step: .next)
            }
            return nil
        }

        if preferences.switcherPreviousShortcut == combo {
            suppressedMouseButtons.insert(combo.mouseButton)
            DispatchQueue.main.async { [weak self] in
                self?.delegate?.hotKeyManagerShowSwitcher(step: .previous)
            }
            return nil
        }

        if let appID = preferences.appShortcuts.first(where: { $0.value == combo })?.key,
           preferences.globalShortcutApps.contains(appID) {
            suppressedMouseButtons.insert(combo.mouseButton)
            DispatchQueue.main.async { [weak self] in self?.delegate?.hotKeyManagerActivateShortcut(appID: appID) }
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    private func handleOtherMouseUp(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        if suppressedMouseButtons.remove(button) != nil {
            return nil
        }
        return Unmanaged.passUnretained(event)
    }
}

enum DockElementResolver {
    static func appNameUnderCursor(at location: CGPoint) -> String? {
        let system = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(location.x), Float(location.y), &element) == .success,
              let element else { return nil }
        guard let pid = element.pid(),
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock" else {
            return nil
        }
        let title: String? = element.value(kAXTitleAttribute)
        let description: String? = element.value(kAXDescriptionAttribute)
        let label = title?.isEmpty == false ? title : description
        return label?.components(separatedBy: "\n").first
    }
}
