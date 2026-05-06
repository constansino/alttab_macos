import Foundation

enum DebugLog {
    private static var directory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("AltTabMac", isDirectory: true)
    }

    private static var markerURL: URL {
        directory.appendingPathComponent("debug.enabled")
    }

    private static var logURL: URL {
        directory.appendingPathComponent("debug.log")
    }

    static func write(_ message: String) {
        guard FileManager.default.fileExists(atPath: markerURL.path) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let line = "\(Self.timestamp()) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: data)
            return
        }

        guard let handle = try? FileHandle(forWritingTo: logURL) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        _ = try? handle.write(contentsOf: data)
    }

    private static func timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date())
    }
}
