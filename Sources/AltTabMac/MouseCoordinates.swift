import AppKit
import CoreGraphics

enum MouseCoordinates {
    static func warpToCocoaPoint(_ point: CGPoint) {
        CGWarpMouseCursorPosition(quartzPoint(fromCocoaPoint: point))
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
    }

    static func quartzPoint(fromCocoaPoint point: CGPoint) -> CGPoint {
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        return CGPoint(x: point.x, y: mainHeight - point.y)
    }

    static func cocoaPoint(fromQuartzPoint point: CGPoint) -> CGPoint {
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        return CGPoint(x: point.x, y: mainHeight - point.y)
    }
}
