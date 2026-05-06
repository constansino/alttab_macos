import AppKit
import ApplicationServices

let axFullscreenAttribute = "AXFullScreen"

extension AXUIElement {
    static func configureFastTimeout() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
    }

    func pid() -> pid_t? {
        var pid = pid_t(0)
        guard AXUIElementGetPid(self, &pid) == .success else { return nil }
        return pid
    }

    func value<T>(_ attribute: String, as _: T.Type = T.self) -> T? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &raw) == .success,
              let value = raw else { return nil }
        return cast(value, as: T.self)
    }

    func values(_ attributes: [String]) -> [String: Any] {
        var rawValues: CFArray?
        let result = AXUIElementCopyMultipleAttributeValues(self, attributes as CFArray, [], &rawValues)
        guard result == .success,
              let values = rawValues as? [CFTypeRef] else {
            var fallback = [String: Any]()
            for attribute in attributes {
                var raw: CFTypeRef?
                if AXUIElementCopyAttributeValue(self, attribute as CFString, &raw) == .success,
                   let raw {
                    fallback[attribute] = raw
                }
            }
            return fallback
        }

        var output = [String: Any]()
        for (index, attribute) in attributes.enumerated() where index < values.count {
            let raw = values[index]
            if CFGetTypeID(raw) == AXValueGetTypeID(),
               AXValueGetType(raw as! AXValue) == .axError {
                continue
            }
            output[attribute] = raw
        }
        return output
    }

    func point(_ attribute: String) -> CGPoint? {
        guard let value: AXValue = value(attribute) else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value, .cgPoint, &point) ? point : nil
    }

    func size(_ attribute: String) -> CGSize? {
        guard let value: AXValue = value(attribute) else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value, .cgSize, &size) ? size : nil
    }

    func setBool(_ attribute: String, _ bool: Bool) {
        AXUIElementSetAttributeValue(self, attribute as CFString, bool as CFTypeRef)
    }

    func perform(_ action: String) {
        AXUIElementPerformAction(self, action as CFString)
    }

    private func cast<T>(_ value: CFTypeRef, as _: T.Type) -> T? {
        switch CFGetTypeID(value) {
        case AXUIElementGetTypeID():
            return value as? T
        case AXValueGetTypeID():
            return value as? T
        case CFStringGetTypeID():
            return value as? T
        case CFBooleanGetTypeID():
            return value as? T
        case CFArrayGetTypeID():
            return value as? T
        default:
            return value as? T
        }
    }
}

struct CGWindowSnapshot {
    let id: CGWindowID
    let pid: pid_t
    let title: String
    let bounds: CGRect
    let layer: Int
    let zOrder: Int

    static func all() -> [CGWindowSnapshot] {
        guard let info = CGWindowListCopyWindowInfo([.excludeDesktopElements, .optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        return info.enumerated().compactMap { index, dict in
            guard let number = dict[kCGWindowNumber as String] as? UInt32,
                  let ownerPID = dict[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = dict[kCGWindowLayer as String] as? Int,
                  let boundsDict = dict[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                return nil
            }
            let title = dict[kCGWindowName as String] as? String ?? ""
            return CGWindowSnapshot(id: CGWindowID(number), pid: ownerPID, title: title, bounds: bounds, layer: layer, zOrder: index)
        }
    }
}
