import AppKit
import ApplicationServices
import Foundation

enum SystemDockController {
    static func setHiddenPreference(_ hidden: Bool, preferencesStore: PreferencesStore) {
        if hidden {
            let backup = preferencesStore.preferences.systemDockBackup ?? captureBackup()
            applyHidden()
            preferencesStore.update {
                $0.hideSystemDock = true
                $0.systemDockBackup = backup
            }
        } else {
            let backup = preferencesStore.preferences.systemDockBackup
            restore(backup)
            preferencesStore.update {
                $0.hideSystemDock = false
                $0.systemDockBackup = nil
            }
        }
    }

    static func captureBackup() -> DockDefaultsBackup {
        DockDefaultsBackup(
            autohide: readBool("autohide"),
            autohideDelay: readDouble("autohide-delay"),
            autohideTimeModifier: readDouble("autohide-time-modifier")
        )
    }

    static func applyHidden() {
        guard readBool("autohide") != true ||
              readDouble("autohide-delay") != 0 ||
              readDouble("autohide-time-modifier") != 0 else { return }
        writeBool("autohide", true)
        writeDouble("autohide-delay", 0)
        writeDouble("autohide-time-modifier", 0)
        restartDock()
    }

    static func restore(_ backup: DockDefaultsBackup?) {
        guard let backup else {
            writeBool("autohide", false)
            restartDock()
            return
        }

        restoreBool("autohide", backup.autohide)
        restoreDouble("autohide-delay", backup.autohideDelay)
        restoreDouble("autohide-time-modifier", backup.autohideTimeModifier)
        restartDock()
    }

    static func reveal(on screen: NSScreen) {
        MouseCoordinates.warpToCocoaPoint(estimatedRevealPoint(on: screen))
    }

    static func estimatedRevealPoint(on screen: NSScreen) -> CGPoint {
        let frame = screen.frame
        switch readString("orientation") ?? "bottom" {
        case "left":
            return CGPoint(x: frame.minX + 2, y: frame.midY)
        case "right":
            return CGPoint(x: frame.maxX - 2, y: frame.midY)
        default:
            return CGPoint(x: frame.midX, y: frame.minY + 2)
        }
    }

    static func dockIconCenter(for group: AppGroup) -> CGPoint? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        let names = candidateNames(for: group)
        guard !names.isEmpty else { return nil }

        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var scanned = 0
        while !queue.isEmpty && scanned < 400 {
            let (element, depth) = queue.removeFirst()
            scanned += 1

            if matches(element, names: names),
               let position = element.point(kAXPositionAttribute),
               let size = element.size(kAXSizeAttribute) {
                let quartzCenter = CGPoint(x: position.x + size.width / 2, y: position.y + size.height / 2)
                return MouseCoordinates.cocoaPoint(fromQuartzPoint: quartzCenter)
            }

            guard depth < 5,
                  let children: [AXUIElement] = element.value(kAXChildrenAttribute) else {
                continue
            }
            for child in children {
                queue.append((child, depth + 1))
            }
        }
        return nil
    }

    private static func candidateNames(for group: AppGroup) -> Set<String> {
        var names = Set<String>()
        names.insert(group.displayName)
        if let localizedName = group.app.localizedName {
            names.insert(localizedName)
        }
        if let bundleName = group.app.bundleURL?.deletingPathExtension().lastPathComponent {
            names.insert(bundleName)
        }
        if let executableName = group.app.executableURL?.deletingPathExtension().lastPathComponent {
            names.insert(executableName)
        }
        if let bundleID = group.app.bundleIdentifier {
            names.insert(bundleID.components(separatedBy: ".").last ?? bundleID)
        }
        return Set(names.map(normalize).filter { !$0.isEmpty })
    }

    private static func matches(_ element: AXUIElement, names: Set<String>) -> Bool {
        let labels: [String?] = [
            element.value(kAXTitleAttribute),
            element.value(kAXDescriptionAttribute),
            element.value("AXRoleDescription")
        ]
        for label in labels.compactMap({ $0 }).map(normalize) {
            if names.contains(label) || names.contains(where: { label.contains($0) || $0.contains(label) }) {
                return true
            }
        }
        return false
    }

    private static func normalize(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: "\n")
            .first?
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) ?? ""
    }

    private static func restoreBool(_ key: String, _ value: Bool?) {
        if let value {
            writeBool(key, value)
        } else {
            delete(key)
        }
    }

    private static func restoreDouble(_ key: String, _ value: Double?) {
        if let value {
            writeDouble(key, value)
        } else {
            delete(key)
        }
    }

    private static func readString(_ key: String) -> String? {
        run("/usr/bin/defaults", ["read", "com.apple.dock", key])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func readBool(_ key: String) -> Bool? {
        guard let raw = readString(key)?.lowercased() else { return nil }
        if raw == "1" || raw == "true" || raw == "yes" { return true }
        if raw == "0" || raw == "false" || raw == "no" { return false }
        return nil
    }

    private static func readDouble(_ key: String) -> Double? {
        guard let raw = readString(key) else { return nil }
        return Double(raw)
    }

    private static func writeBool(_ key: String, _ value: Bool) {
        run("/usr/bin/defaults", ["write", "com.apple.dock", key, "-bool", value ? "true" : "false"])
    }

    private static func writeDouble(_ key: String, _ value: Double) {
        run("/usr/bin/defaults", ["write", "com.apple.dock", key, "-float", "\(value)"])
    }

    private static func delete(_ key: String) {
        run("/usr/bin/defaults", ["delete", "com.apple.dock", key])
    }

    private static func restartDock() {
        run("/usr/bin/killall", ["Dock"])
    }

    @discardableResult
    private static func run(_ executable: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return nil
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }
}
