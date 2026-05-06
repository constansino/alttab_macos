import AppKit
import ApplicationServices
import CoreGraphics

final class PermissionService {
    static let shared = PermissionService()

    var accessibilityGranted: Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeRetainedValue(): false] as CFDictionary)
    }

    var screenRecordingGranted: Bool {
        if #available(macOS 10.15, *) {
            return CGPreflightScreenCaptureAccess()
        }
        return true
    }

    func requestAccessibility() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeRetainedValue(): true] as CFDictionary)
    }

    func requestScreenRecording() {
        if #available(macOS 10.15, *) {
            _ = CGRequestScreenCaptureAccess()
        }
    }

    func showStartupPermissionReminderIfNeeded() {
        guard !accessibilityGranted else { return }
        let alert = NSAlert()
        alert.messageText = "AltTabMac needs Accessibility permission"
        alert.informativeText = "Grant Accessibility so it can read windows, intercept your configured shortcuts, and focus or close other app windows."
        alert.addButton(withTitle: "Open Permission Prompt")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            requestAccessibility()
        }
    }
}
