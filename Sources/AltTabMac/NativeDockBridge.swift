import AppKit

enum NativeDockBridge {
    static func show(groups: [AppGroup], selectedIndex: Int, on screen: NSScreen) -> Bool {
        guard groups.indices.contains(selectedIndex) else { return false }
        let group = groups[selectedIndex]

        SystemDockController.reveal(on: screen)
        DispatchQueue.main.async {
            warpToDockIconOrRevealPoint(group: group, on: screen)
        }
        return true
    }

    private static func warpToDockIconOrRevealPoint(group: AppGroup, on screen: NSScreen) {
        if let iconCenter = SystemDockController.dockIconCenter(for: group) {
            MouseCoordinates.warpToCocoaPoint(iconCenter)
        } else {
            MouseCoordinates.warpToCocoaPoint(SystemDockController.estimatedRevealPoint(on: screen))
        }
    }
}
