import AppKit
import Darwin
import Foundation

extension Notification.Name {
    static let preferencesChanged = Notification.Name("AltTabMac.preferencesChanged")
}

final class PreferencesStore {
    static let shared = PreferencesStore()

    private(set) var preferences = Preferences()
    let configURL: URL
    private var source: DispatchSourceFileSystemObject?
    private var descriptor: CInt = -1
    private var isWriting = false

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = appSupport.appendingPathComponent("AltTabMac", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        configURL = directory.appendingPathComponent("config.json")
        load()
        saveIfMissing()
        watch()
    }

    deinit {
        source?.cancel()
        if descriptor >= 0 { close(descriptor) }
    }

    func update(_ edit: (inout Preferences) -> Void) {
        edit(&preferences)
        save()
        NotificationCenter.default.post(name: .preferencesChanged, object: self)
    }

    func openConfigFile() {
        save()
        NSWorkspace.shared.open(configURL)
    }

    func reloadFromDisk() {
        load()
        NotificationCenter.default.post(name: .preferencesChanged, object: self)
    }

    private func load() {
        guard let data = try? Data(contentsOf: configURL) else {
            preferences = Preferences()
            return
        }
        do {
            preferences = try JSONDecoder().decode(Preferences.self, from: data)
        } catch {
            let backup = configURL.deletingPathExtension().appendingPathExtension("broken-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: configURL, to: backup)
            preferences = Preferences()
            save()
        }
    }

    private func saveIfMissing() {
        if !FileManager.default.fileExists(atPath: configURL.path) {
            save()
        }
    }

    private func save() {
        isWriting = true
        defer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.isWriting = false
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? data.write(to: configURL, options: .atomic)
    }

    private func watch() {
        if descriptor >= 0 { close(descriptor) }
        descriptor = open(configURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            if self.isWriting { return }
            self.load()
            NotificationCenter.default.post(name: .preferencesChanged, object: self)
            self.source?.cancel()
            self.source = nil
            if self.descriptor >= 0 {
                close(self.descriptor)
                self.descriptor = -1
            }
            self.watch()
        }
        source.resume()
        self.source = source
    }
}
