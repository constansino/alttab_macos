import AppKit
import CoreGraphics

enum DisplayMonitor: String, Codable, CaseIterable {
    case primary
    case mouse
}

enum SwitcherMode: String, Codable, CaseIterable {
    case customDock
    case macOSDock
}

enum DockWheelVisibilityMode: String, Codable, CaseIterable {
    case directional
    case toggle
}

enum SwitcherLayoutMode: String, Codable, CaseIterable {
    case focusOrder
    case centerFirst
}

enum LongPressActionType: String, Codable, CaseIterable {
    case disabled
    case missionControl
    case keyboardShortcut
    case openApplication
    case shellCommand
}

enum LongPressPointerMode: String, Codable, CaseIterable {
    case restoreBeforeWarp
    case keepCurrent
    case screenCenter
}

enum ShortcutKind: String, Codable {
    case keyboard
    case mouseButton
}

struct KeyCombo: Codable, Hashable {
    var kind: ShortcutKind
    var keyCode: UInt16
    var mouseButton: Int
    var modifiers: UInt64

    init(kind: ShortcutKind = .keyboard, keyCode: UInt16 = 0, mouseButton: Int = 0, modifiers: UInt64 = 0) {
        self.kind = kind
        self.keyCode = keyCode
        self.mouseButton = mouseButton
        self.modifiers = modifiers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decodeIfPresent(ShortcutKind.self, forKey: .kind) ?? .keyboard
        keyCode = try container.decodeIfPresent(UInt16.self, forKey: .keyCode) ?? 0
        mouseButton = try container.decodeIfPresent(Int.self, forKey: .mouseButton) ?? 0
        modifiers = try container.decodeIfPresent(UInt64.self, forKey: .modifiers) ?? 0
    }

    var normalizedModifiers: UInt64 {
        modifiers & KeyCombo.relevantModifierMask
    }

    var displayString: String {
        var parts = [String]()
        let flags = CGEventFlags(rawValue: normalizedModifiers)
        if flags.contains(.maskCommand) { parts.append("Command") }
        if flags.contains(.maskControl) { parts.append("Control") }
        if flags.contains(.maskAlternate) { parts.append("Option") }
        if flags.contains(.maskShift) { parts.append("Shift") }
        switch kind {
        case .keyboard:
            parts.append(Self.keyName(keyCode))
        case .mouseButton:
            parts.append(Self.mouseButtonName(mouseButton))
        }
        return parts.joined(separator: "+")
    }

    static let relevantModifierMask =
        CGEventFlags.maskCommand.rawValue |
        CGEventFlags.maskControl.rawValue |
        CGEventFlags.maskAlternate.rawValue |
        CGEventFlags.maskShift.rawValue

    static func from(event: CGEvent) -> KeyCombo {
        KeyCombo(kind: .keyboard,
                 keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode)),
                 modifiers: event.flags.rawValue & relevantModifierMask)
    }

    static func fromMouse(event: CGEvent) -> KeyCombo {
        KeyCombo(kind: .mouseButton,
                 mouseButton: Int(event.getIntegerValueField(.mouseEventButtonNumber)),
                 modifiers: event.flags.rawValue & relevantModifierMask)
    }

    static func mouseButtonName(_ button: Int) -> String {
        switch button {
        case 3: return "Mouse Back"
        case 4: return "Mouse Forward"
        default: return "Mouse Button \(button)"
        }
    }

    static func keyName(_ keyCode: UInt16) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "Return"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "Tab"
        case 49: return "Space"
        case 50: return "`"
        case 53: return "Esc"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default: return "Key\(keyCode)"
        }
    }
}

struct Preferences: Codable {
    var holdMode = false
    var mouseWarp = true
    var displayMonitor = DisplayMonitor.mouse
    var switcherMode = SwitcherMode.customDock
    var hideSystemDock = false
    var systemDockBackup: DockDefaultsBackup?
    var dockWheelVisibilityMode = DockWheelVisibilityMode.directional
    var switcherLayoutMode = SwitcherLayoutMode.focusOrder
    var longPressEnabled = true
    var longPressDuration = 1.0
    var longPressActionType = LongPressActionType.missionControl
    var longPressPointerMode = LongPressPointerMode.restoreBeforeWarp
    var longPressKeyboardShortcut: KeyCombo? = KeyCombo(kind: .keyboard, keyCode: 99, modifiers: 0)
    var longPressApplicationPath = ""
    var longPressShellCommand = ""
    var switcherShortcut: KeyCombo? = KeyCombo(kind: .keyboard, keyCode: 48, modifiers: CGEventFlags.maskAlternate.rawValue)
    var switcherPreviousShortcut: KeyCombo? = KeyCombo(kind: .keyboard, keyCode: 48, modifiers: CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskShift.rawValue)
    var pinnedApps: [String: Int] = [:]
    var appShortcuts: [String: KeyCombo] = [:]
    var globalShortcutApps: Set<String> = []
    var dockWheelEnabled = true

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        holdMode = try container.decodeIfPresent(Bool.self, forKey: .holdMode) ?? false
        mouseWarp = try container.decodeIfPresent(Bool.self, forKey: .mouseWarp) ?? true
        displayMonitor = try container.decodeIfPresent(DisplayMonitor.self, forKey: .displayMonitor) ?? .mouse
        switcherMode = try container.decodeIfPresent(SwitcherMode.self, forKey: .switcherMode) ?? .customDock
        hideSystemDock = try container.decodeIfPresent(Bool.self, forKey: .hideSystemDock) ?? false
        systemDockBackup = try container.decodeIfPresent(DockDefaultsBackup.self, forKey: .systemDockBackup)
        dockWheelVisibilityMode = try container.decodeIfPresent(DockWheelVisibilityMode.self, forKey: .dockWheelVisibilityMode) ?? .directional
        switcherLayoutMode = try container.decodeIfPresent(SwitcherLayoutMode.self, forKey: .switcherLayoutMode) ?? .focusOrder
        longPressEnabled = try container.decodeIfPresent(Bool.self, forKey: .longPressEnabled) ?? true
        longPressDuration = try container.decodeIfPresent(Double.self, forKey: .longPressDuration) ?? 1.0
        longPressActionType = try container.decodeIfPresent(LongPressActionType.self, forKey: .longPressActionType) ?? .missionControl
        longPressPointerMode = try container.decodeIfPresent(LongPressPointerMode.self, forKey: .longPressPointerMode) ?? .restoreBeforeWarp
        longPressKeyboardShortcut = try container.decodeIfPresent(KeyCombo.self, forKey: .longPressKeyboardShortcut) ?? KeyCombo(kind: .keyboard, keyCode: 99, modifiers: 0)
        longPressApplicationPath = try container.decodeIfPresent(String.self, forKey: .longPressApplicationPath) ?? ""
        longPressShellCommand = try container.decodeIfPresent(String.self, forKey: .longPressShellCommand) ?? ""
        switcherShortcut = try container.decodeIfPresent(KeyCombo.self, forKey: .switcherShortcut) ?? KeyCombo(kind: .keyboard, keyCode: 48, modifiers: CGEventFlags.maskAlternate.rawValue)
        switcherPreviousShortcut = try container.decodeIfPresent(KeyCombo.self, forKey: .switcherPreviousShortcut) ?? KeyCombo(kind: .keyboard, keyCode: 48, modifiers: CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskShift.rawValue)
        pinnedApps = try container.decodeIfPresent([String: Int].self, forKey: .pinnedApps) ?? [:]
        appShortcuts = try container.decodeIfPresent([String: KeyCombo].self, forKey: .appShortcuts) ?? [:]
        globalShortcutApps = try container.decodeIfPresent(Set<String>.self, forKey: .globalShortcutApps) ?? []
        dockWheelEnabled = try container.decodeIfPresent(Bool.self, forKey: .dockWheelEnabled) ?? true
    }
}

struct DockDefaultsBackup: Codable, Equatable {
    var autohide: Bool?
    var autohideDelay: Double?
    var autohideTimeModifier: Double?
}

struct WindowRecord: Identifiable {
    let id: String
    let pid: pid_t
    let appID: String
    let appName: String
    let app: NSRunningApplication
    let axElement: AXUIElement
    let cgWindowID: CGWindowID?
    let title: String
    let role: String
    let subrole: String
    let position: CGPoint?
    let size: CGSize?
    let isMinimized: Bool
    let isFullscreen: Bool
    let zOrder: Int
    var lastFocusOrder: Int

    var displayTitle: String {
        title.isEmpty ? appName : title
    }
}

final class AppGroup: Identifiable {
    let id: String
    let appName: String
    let app: NSRunningApplication
    let icon: NSImage?
    var windows: [WindowRecord]
    var pinnedIndex: Int?
    var lastFocusOrder: Int
    var bestZOrder: Int
    var selectedWindowIndex = 0

    init(id: String, appName: String, app: NSRunningApplication, icon: NSImage?, windows: [WindowRecord], pinnedIndex: Int?, lastFocusOrder: Int, bestZOrder: Int) {
        self.id = id
        self.appName = appName
        self.app = app
        self.icon = icon
        self.windows = windows
        self.pinnedIndex = pinnedIndex
        self.lastFocusOrder = lastFocusOrder
        self.bestZOrder = bestZOrder
    }

    var selectedWindow: WindowRecord? {
        guard !windows.isEmpty else { return nil }
        selectedWindowIndex = max(0, min(selectedWindowIndex, windows.count - 1))
        return windows[selectedWindowIndex]
    }

    var displayName: String {
        appName.isEmpty ? id : appName
    }

    func rotateSelectedWindow(forward: Bool) {
        guard windows.count > 1 else { return }
        selectedWindowIndex = (selectedWindowIndex + (forward ? 1 : -1) + windows.count) % windows.count
    }
}

enum SwitcherStep {
    case next
    case previous
}

enum WindowAction {
    case focus
    case close
    case minimizeToggle
    case forceQuit
}
