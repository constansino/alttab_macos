import AppKit
import Foundation

final class UpdateChecker {
    private let releasesURL = URL(string: "https://github.com/constansino/alttab_windows/releases")!
    private let latestAPI = URL(string: "https://api.github.com/repos/constansino/alttab_windows/releases/latest")!

    func check() {
        let task = URLSession.shared.dataTask(with: latestAPI) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.show(message: "Update check failed", info: error.localizedDescription, open: false)
                    return
                }
                guard let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    self.show(message: "Update check failed", info: "Could not parse GitHub release info.", open: false)
                    return
                }
                self.show(message: "Latest release: \(tag)", info: "Open GitHub Releases to download or publish the macOS build.", open: true)
            }
        }
        task.resume()
    }

    private func show(message: String, info: String, open: Bool) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.addButton(withTitle: open ? "Open Releases" : "OK")
        if open { alert.addButton(withTitle: "Cancel") }
        if alert.runModal() == .alertFirstButtonReturn && open {
            NSWorkspace.shared.open(releasesURL)
        }
    }
}
