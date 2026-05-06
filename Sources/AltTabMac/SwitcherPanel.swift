import AppKit

protocol SwitcherViewDelegate: AnyObject {
    func switcherViewSelectionChanged(_ index: Int)
    func switcherViewConfirm(_ index: Int)
    func switcherViewShowContextMenu(_ index: Int, at point: NSPoint)
    func switcherViewCancelFromPointer()
}

final class SwitcherPanel: NSPanel {
    let switcherView = SwitcherView(frame: .zero)

    init(delegate: SwitcherViewDelegate) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 136),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        switcherView.delegate = delegate
        contentView = switcherView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(groups: [AppGroup], selectedIndex: Int, layoutMode: SwitcherLayoutMode, on screen: NSScreen) {
        let maxWidth = max(420, screen.visibleFrame.width - 180)
        let desiredWidth = CGFloat(groups.count) * SwitcherView.itemStride + SwitcherView.horizontalPadding * 2
        let width = min(maxWidth, max(420, desiredWidth))
        let height: CGFloat = 156
        var frame = NSRect(x: 0, y: 0, width: width, height: height)
        frame.origin.x = screen.visibleFrame.midX - width / 2
        frame.origin.y = screen.visibleFrame.midY - height / 2
        setFrame(frame.integral, display: true)
        switcherView.frame = NSRect(origin: .zero, size: frame.size)
        switcherView.update(groups: groups, selectedIndex: selectedIndex, layoutMode: layoutMode)
        orderFrontRegardless()
    }
}

final class SwitcherView: NSView {
    static let itemStride: CGFloat = 92
    static let iconSize: CGFloat = 58
    static let horizontalPadding: CGFloat = 26

    weak var delegate: SwitcherViewDelegate?
    private var groups: [AppGroup] = []
    private var selectedIndex = 0
    private var layoutMode = SwitcherLayoutMode.focusOrder
    private var tracking: NSTrackingArea?
    private var visibleIndices: [Int] = []

    override var acceptsFirstResponder: Bool { true }

    func update(groups: [AppGroup], selectedIndex: Int, layoutMode: SwitcherLayoutMode) {
        self.groups = groups
        self.selectedIndex = max(0, min(selectedIndex, max(0, groups.count - 1)))
        self.layoutMode = layoutMode
        needsDisplay = true
        refreshTrackingArea()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        refreshTrackingArea()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()

        let background = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        NSColor(calibratedWhite: 0.08, alpha: 0.86).setFill()
        background.fill()
        NSColor(calibratedWhite: 1, alpha: 0.10).setStroke()
        background.lineWidth = 1
        background.stroke()

        visibleIndices = computeVisibleIndices()
        for actualIndex in visibleIndices {
            drawItem(index: actualIndex, rect: itemRect(forVisiblePosition: visibleIndices.firstIndex(of: actualIndex) ?? 0))
        }
        drawSelectedLabel()
    }

    override func mouseMoved(with event: NSEvent) {
        guard let index = index(at: convert(event.locationInWindow, from: nil)) else { return }
        selectedIndex = index
        delegate?.switcherViewSelectionChanged(index)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard let index = iconIndex(at: convert(event.locationInWindow, from: nil)) else {
            DebugLog.write("switcherView mouseDown nonIcon local=\(convert(event.locationInWindow, from: nil))")
            delegate?.switcherViewCancelFromPointer()
            return
        }
        DebugLog.write("switcherView mouseDown icon index=\(index)")
        delegate?.switcherViewConfirm(index)
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = iconIndex(at: point) else {
            delegate?.switcherViewCancelFromPointer()
            return
        }
        selectedIndex = index
        needsDisplay = true
        delegate?.switcherViewShowContextMenu(index, at: point)
    }

    func selectedItemCenterInScreen() -> CGPoint? {
        let indices = computeVisibleIndices()
        visibleIndices = indices
        guard let visiblePosition = indices.firstIndex(of: selectedIndex),
              let window else { return nil }
        let local = NSPoint(x: iconRect(for: itemRect(forVisiblePosition: visiblePosition)).midX,
                            y: iconRect(for: itemRect(forVisiblePosition: visiblePosition)).midY)
        return window.convertPoint(toScreen: convert(local, to: nil))
    }

    func index(atScreenPoint point: CGPoint) -> Int? {
        guard let window else { return nil }
        visibleIndices = computeVisibleIndices()
        let windowPoint = window.convertPoint(fromScreen: point)
        return index(at: convert(windowPoint, from: nil))
    }

    func iconIndex(atScreenPoint point: CGPoint) -> Int? {
        guard let window else { return nil }
        visibleIndices = computeVisibleIndices()
        let windowPoint = window.convertPoint(fromScreen: point)
        return iconIndex(at: convert(windowPoint, from: nil))
    }

    func containsScreenPoint(_ point: CGPoint) -> Bool {
        guard let window else { return false }
        return window.frame.contains(point)
    }

    private func drawItem(index: Int, rect: NSRect) {
        guard groups.indices.contains(index) else { return }
        let group = groups[index]
        if index == selectedIndex {
            let highlight = NSBezierPath(roundedRect: rect.insetBy(dx: 5, dy: 5), xRadius: 11, yRadius: 11)
            NSColor(calibratedWhite: 1, alpha: 0.16).setFill()
            highlight.fill()
            NSColor.systemBlue.withAlphaComponent(0.80).setStroke()
            highlight.lineWidth = 1.4
            highlight.stroke()
        }

        let iconRect = iconRect(for: rect)
        if let icon = group.icon {
            icon.draw(in: iconRect)
        } else {
            NSColor(calibratedWhite: 0.25, alpha: 1).setFill()
            NSBezierPath(roundedRect: iconRect, xRadius: 10, yRadius: 10).fill()
        }

        if group.windows.count > 1 {
            drawBadge("\(group.windows.count)", at: NSPoint(x: iconRect.maxX - 5, y: iconRect.maxY - 16))
        }

        if PreferencesStore.shared.preferences.appShortcuts[group.id] != nil {
            drawBadge("⌘", at: NSPoint(x: iconRect.minX - 5, y: iconRect.maxY - 16), color: .systemGreen)
        }
    }

    private func drawBadge(_ text: String, at origin: NSPoint, color: NSColor = .systemBlue) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = NSAttributedString(string: text, attributes: attrs).size()
        let badgeRect = NSRect(x: origin.x, y: origin.y, width: max(18, size.width + 8), height: 18)
        color.withAlphaComponent(0.95).setFill()
        NSBezierPath(roundedRect: badgeRect, xRadius: 9, yRadius: 9).fill()
        text.draw(in: badgeRect.offsetBy(dx: 0, dy: 2), withAttributes: attrs)
    }

    private func drawSelectedLabel() {
        guard groups.indices.contains(selectedIndex) else { return }
        let group = groups[selectedIndex]
        let title = group.selectedWindow?.displayTitle ?? group.displayName
        let subtitle = group.windows.count > 1 ? "\(group.displayName) · \(group.selectedWindowIndex + 1)/\(group.windows.count)" : group.displayName
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 0.96, alpha: 1),
            .paragraphStyle: paragraph
        ]
        let subtitleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor(calibratedWhite: 0.75, alpha: 1),
            .paragraphStyle: paragraph
        ]

        let titleRect = NSRect(x: 18, y: 34, width: bounds.width - 36, height: 19)
        let subtitleRect = NSRect(x: 18, y: 16, width: bounds.width - 36, height: 15)
        title.draw(in: titleRect, withAttributes: titleAttrs)
        subtitle.draw(in: subtitleRect, withAttributes: subtitleAttrs)
    }

    private func computeVisibleIndices() -> [Int] {
        guard !groups.isEmpty else { return [] }
        let capacity = max(1, Int((bounds.width - Self.horizontalPadding * 2) / Self.itemStride))
        let arranged = arrange(indices: Array(groups.indices))
        if groups.count <= capacity { return arranged }

        let selectedPosition = arranged.firstIndex(of: selectedIndex) ?? 0
        let half = capacity / 2
        var start = selectedPosition - half
        start = max(0, min(start, groups.count - capacity))
        return Array(arranged[start..<(start + capacity)])
    }

    private func arrange(indices: [Int]) -> [Int] {
        switch layoutMode {
        case .focusOrder:
            return indices
        case .centerFirst:
            return centerFirst(indices)
        }
    }

    private func centerFirst(_ indices: [Int]) -> [Int] {
        guard !indices.isEmpty else { return [] }
        var arranged = Array(repeating: indices[0], count: indices.count)
        let center = (indices.count - 1) / 2
        for (rank, index) in indices.enumerated() {
            let visualPosition: Int
            if rank == 0 {
                visualPosition = center
            } else if rank % 2 == 1 {
                visualPosition = center + (rank + 1) / 2
            } else {
                visualPosition = center - rank / 2
            }
            if arranged.indices.contains(visualPosition) {
                arranged[visualPosition] = index
            }
        }
        return arranged
    }

    private func itemRect(forVisiblePosition position: Int) -> NSRect {
        let totalWidth = CGFloat(visibleIndices.count) * Self.itemStride
        let startX = (bounds.width - totalWidth) / 2
        return NSRect(
            x: startX + CGFloat(position) * Self.itemStride,
            y: 64,
            width: Self.itemStride,
            height: 76
        )
    }

    private func iconRect(for itemRect: NSRect) -> NSRect {
        NSRect(
            x: itemRect.midX - Self.iconSize / 2,
            y: itemRect.midY - Self.iconSize / 2,
            width: Self.iconSize,
            height: Self.iconSize
        )
    }

    private func index(at point: NSPoint) -> Int? {
        visibleIndices = computeVisibleIndices()
        for (visiblePosition, actualIndex) in visibleIndices.enumerated() {
            if itemRect(forVisiblePosition: visiblePosition).contains(point) {
                return actualIndex
            }
        }
        return nil
    }

    private func iconIndex(at point: NSPoint) -> Int? {
        visibleIndices = computeVisibleIndices()
        for (visiblePosition, actualIndex) in visibleIndices.enumerated() {
            if iconRect(for: itemRect(forVisiblePosition: visiblePosition)).contains(point) {
                return actualIndex
            }
        }
        return nil
    }

    private func refreshTrackingArea() {
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseMoved, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }
}
