import AppKit
import CoreGraphics
import Foundation

enum LongPressActionRunner {
    static func run(preferences: Preferences) {
        switch preferences.longPressActionType {
        case .disabled:
            return
        case .missionControl:
            openMissionControl()
        case .keyboardShortcut:
            guard let combo = preferences.longPressKeyboardShortcut,
                  combo.kind == .keyboard else {
                Notice.show("Long press action skipped", subtitle: "Record a keyboard shortcut")
                return
            }
            postKeyboardShortcut(combo)
        case .openApplication:
            openApplication(path: preferences.longPressApplicationPath)
        case .shellCommand:
            runShellCommand(preferences.longPressShellCommand)
        }
    }

    private static func openMissionControl() {
        let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        if FileManager.default.fileExists(atPath: url.path) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                if error != nil {
                    postF3Fallback()
                }
            }
        } else {
            postF3Fallback()
        }
    }

    private static func postF3Fallback() {
        postKeyboardShortcut(KeyCombo(kind: .keyboard, keyCode: 99, modifiers: 0))
    }

    private static func postKeyboardShortcut(_ combo: KeyCombo) {
        let source = CGEventSource(stateID: .hidSystemState)
        let flags = CGEventFlags(rawValue: combo.normalizedModifiers)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: false)
        keyDown?.flags = flags
        keyUp?.flags = flags
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private static func openApplication(path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            Notice.show("Long press action skipped", subtitle: "Choose an application")
            return
        }
        let url = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if error != nil {
                Notice.show("Cannot open application", subtitle: url.lastPathComponent)
            }
        }
    }

    private static func runShellCommand(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            Notice.show("Long press action skipped", subtitle: "Enter a shell command")
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", trimmed]
        process.standardInput = nil
        process.standardOutput = nil
        process.standardError = nil
        do {
            try process.run()
        } catch {
            Notice.show("Cannot run command", subtitle: error.localizedDescription)
        }
    }
}
