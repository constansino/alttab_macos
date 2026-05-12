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
    func hotKeyManagerLongPressSwitcherShortcut(originalMousePosition: CGPoint?)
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
    private var activeSwitcherPress: SwitcherShortcutPress?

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

        if type == .keyUp {
            return handleKeyUp(event)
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
            return handleSwitcherShortcut(combo: combo, step: .next, originalMousePosition: NSEvent.mouseLocation)
        }

        if preferences.switcherPreviousShortcut == combo {
            return handleSwitcherShortcut(combo: combo, step: .previous, originalMousePosition: NSEvent.mouseLocation)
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

    private func handleKeyUp(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        guard let activeSwitcherPress,
              activeSwitcherPress.combo.kind == .keyboard,
              activeSwitcherPress.combo.keyCode == UInt16(event.getIntegerValueField(.keyboardEventKeycode)) else {
            return Unmanaged.passUnretained(event)
        }
        finishSwitcherPress(activeSwitcherPress)
        return nil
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
            return handleSwitcherShortcut(combo: combo, step: .next, originalMousePosition: MouseCoordinates.cocoaPoint(fromQuartzPoint: event.location))
        }

        if preferences.switcherPreviousShortcut == combo {
            return handleSwitcherShortcut(combo: combo, step: .previous, originalMousePosition: MouseCoordinates.cocoaPoint(fromQuartzPoint: event.location))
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
        if let activeSwitcherPress,
           activeSwitcherPress.combo.kind == .mouseButton,
           activeSwitcherPress.combo.mouseButton == button {
            finishSwitcherPress(activeSwitcherPress)
            return nil
        }
        if suppressedMouseButtons.remove(button) != nil {
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    private func handleSwitcherShortcut(combo: KeyCombo, step: SwitcherStep, originalMousePosition: CGPoint?) -> Unmanaged<CGEvent>? {
        if let activeSwitcherPress, activeSwitcherPress.combo == combo {
            return nil
        }

        if combo.kind == .mouseButton {
            suppressedMouseButtons.insert(combo.mouseButton)
        }

        let preferences = PreferencesStore.shared.preferences
        if preferences.longPressEnabled,
           preferences.longPressActionType != .disabled {
            startSwitcherPress(combo: combo, originalMousePosition: originalMousePosition, preferences: preferences)
        }

        DispatchQueue.main.async { [weak self] in
            self?.delegate?.hotKeyManagerShowSwitcher(step: step)
        }
        return nil
    }

    private func startSwitcherPress(combo: KeyCombo, originalMousePosition: CGPoint?, preferences: Preferences) {
        if let activeSwitcherPress {
            finishSwitcherPress(activeSwitcherPress)
        }
        let press = SwitcherShortcutPress(combo: combo, originalMousePosition: originalMousePosition)
        activeSwitcherPress = press

        let delay = max(0.15, min(10.0, preferences.longPressDuration))
        let item = DispatchWorkItem { [weak self, weak press] in
            guard let self,
                  let press,
                  self.activeSwitcherPress === press,
                  !press.longPressTriggered else { return }
            press.longPressTriggered = true
            DebugLog.write("switcher longPress combo=\(press.combo.displayString) delay=\(delay)")
            self.delegate?.hotKeyManagerLongPressSwitcherShortcut(originalMousePosition: press.originalMousePosition)
        }
        press.workItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func finishSwitcherPress(_ press: SwitcherShortcutPress) {
        press.workItem?.cancel()
        if press.combo.kind == .mouseButton {
            suppressedMouseButtons.remove(press.combo.mouseButton)
        }
        if activeSwitcherPress === press {
            activeSwitcherPress = nil
        }
    }
}

private final class SwitcherShortcutPress {
    let combo: KeyCombo
    let originalMousePosition: CGPoint?
    var longPressTriggered = false
    var workItem: DispatchWorkItem?

    init(combo: KeyCombo, originalMousePosition: CGPoint?) {
        self.combo = combo
        self.originalMousePosition = originalMousePosition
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
