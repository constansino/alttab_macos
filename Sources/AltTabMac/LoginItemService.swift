import AppKit
import ServiceManagement

enum LoginItemService {
    static var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    static func toggle() {
        if #available(macOS 13.0, *) {
            do {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                } else {
                    try SMAppService.mainApp.register()
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = "Failed to change login item"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        } else {
            let alert = NSAlert()
            alert.messageText = "Start at Login requires macOS 13 or newer"
            alert.runModal()
        }
    }
}
