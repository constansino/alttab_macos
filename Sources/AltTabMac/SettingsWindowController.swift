import AppKit

final class SettingsWindowController: NSWindowController {
    private let preferencesStore: PreferencesStore
    private let registry: WindowRegistry
    private let hotKeys: HotKeyManager
    private let rootStack = NSStackView()
    private let switcherRowsStack = NSStackView()
    private let optionsStack = NSStackView()
    private let rowsStack = NSStackView()

    init(preferencesStore: PreferencesStore, registry: WindowRegistry, hotKeys: HotKeyManager) {
        self.preferencesStore = preferencesStore
        self.registry = registry
        self.hotKeys = hotKeys
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "AltTabMac Settings"
        window.minSize = NSSize(width: 640, height: 560)
        super.init(window: window)
        build()
        reload()
        NotificationCenter.default.addObserver(forName: .preferencesChanged, object: nil, queue: .main) { [weak self] _ in
            self?.reload()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        registry.refreshNow()
        reload()
        window?.center()
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func build() {
        guard let content = window?.contentView else { return }

        rootStack.orientation = .vertical
        rootStack.spacing = 14
        rootStack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(rootStack)
        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            rootStack.topAnchor.constraint(equalTo: content.topAnchor),
            rootStack.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])

        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 10

        let title = NSTextField(labelWithString: "Switcher Shortcuts")
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        let subtitle = NSTextField(labelWithString: "Record the keyboard shortcut or mouse side button used to show this dock.")
        subtitle.textColor = .secondaryLabelColor
        subtitle.font = .systemFont(ofSize: 12)

        let titleStack = NSStackView(views: [title, subtitle])
        titleStack.orientation = .vertical
        titleStack.spacing = 2

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let refresh = NSButton(title: "Refresh", target: self, action: #selector(refreshApps))
        let config = NSButton(title: "Open JSON", target: self, action: #selector(openConfig))

        header.addArrangedSubview(titleStack)
        header.addArrangedSubview(spacer)
        header.addArrangedSubview(refresh)
        header.addArrangedSubview(config)
        rootStack.addArrangedSubview(header)

        switcherRowsStack.orientation = .vertical
        switcherRowsStack.spacing = 6
        rootStack.addArrangedSubview(switcherRowsStack)

        let behaviorTitle = NSTextField(labelWithString: "Dock Behavior")
        behaviorTitle.font = .systemFont(ofSize: 15, weight: .semibold)
        rootStack.addArrangedSubview(behaviorTitle)

        optionsStack.orientation = .vertical
        optionsStack.spacing = 6
        rootStack.addArrangedSubview(optionsStack)

        let appTitle = NSTextField(labelWithString: "Application Shortcuts")
        appTitle.font = .systemFont(ofSize: 15, weight: .semibold)
        rootStack.addArrangedSubview(appTitle)

        let column = NSStackView()
        column.orientation = .horizontal
        column.spacing = 10
        column.edgeInsets = NSEdgeInsets(top: 0, left: 44, bottom: 0, right: 0)
        column.addArrangedSubview(makeHeaderLabel("App", width: 220))
        column.addArrangedSubview(makeHeaderLabel("Shortcut", width: 190))
        column.addArrangedSubview(makeHeaderLabel("Global", width: 70))
        column.addArrangedSubview(NSView())
        rootStack.addArrangedSubview(column)

        rowsStack.orientation = .vertical
        rowsStack.spacing = 6
        rowsStack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.documentView = rowsStack
        rootStack.addArrangedSubview(scroll)
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true

        NSLayoutConstraint.activate([
            rowsStack.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            rowsStack.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            rowsStack.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            rowsStack.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
    }

    private func reload() {
        clear(stack: switcherRowsStack)
        clear(stack: optionsStack)
        clear(stack: rowsStack)

        let preferences = preferencesStore.preferences
        let nextRow = SwitcherShortcutRow(
            title: "Show / Next",
            subtitle: "Press again to move forward in the dock.",
            shortcut: preferences.switcherShortcut?.displayString ?? "Option+Tab"
        )
        nextRow.onRecord = { [weak self] in self?.recordSwitcherShortcut(.next) }
        nextRow.onReset = { [weak self] in
            self?.preferencesStore.update {
                $0.switcherShortcut = KeyCombo(kind: .keyboard, keyCode: 48, modifiers: CGEventFlags.maskAlternate.rawValue)
            }
        }
        switcherRowsStack.addArrangedSubview(nextRow)

        let previousRow = SwitcherShortcutRow(
            title: "Show / Previous",
            subtitle: "Use Shift or another side button if you want reverse cycling.",
            shortcut: preferences.switcherPreviousShortcut?.displayString ?? "Option+Shift+Tab"
        )
        previousRow.onRecord = { [weak self] in self?.recordSwitcherShortcut(.previous) }
        previousRow.onReset = { [weak self] in
            self?.preferencesStore.update {
                $0.switcherPreviousShortcut = KeyCombo(kind: .keyboard, keyCode: 48, modifiers: CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskShift.rawValue)
            }
        }
        switcherRowsStack.addArrangedSubview(previousRow)

        let behaviorRow = NSStackView()
        behaviorRow.orientation = .horizontal
        behaviorRow.alignment = .centerY
        behaviorRow.spacing = 12
        behaviorRow.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 10)

        let modeLabel = NSTextField(labelWithString: "Switcher UI")
        modeLabel.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let modePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        modePopup.addItems(withTitles: ["AltTabMac Dock", "macOS Dock UI (Experimental)"])
        modePopup.selectItem(at: preferences.switcherMode == .macOSDock ? 1 : 0)
        modePopup.target = self
        modePopup.action = #selector(switcherModeChanged(_:))
        modePopup.widthAnchor.constraint(equalToConstant: 230).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let hideDock = NSButton(checkboxWithTitle: "Hide macOS Dock", target: self, action: #selector(hideSystemDockChanged(_:)))
        hideDock.state = preferences.hideSystemDock ? .on : .off

        behaviorRow.addArrangedSubview(modeLabel)
        behaviorRow.addArrangedSubview(modePopup)
        behaviorRow.addArrangedSubview(spacer)
        behaviorRow.addArrangedSubview(hideDock)
        optionsStack.addArrangedSubview(behaviorRow)

        let wheelRow = NSStackView()
        wheelRow.orientation = .horizontal
        wheelRow.alignment = .centerY
        wheelRow.spacing = 12
        wheelRow.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 10)

        let wheelLabel = NSTextField(labelWithString: "Wheel Action")
        wheelLabel.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let wheelPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        wheelPopup.addItems(withTitles: ["Up Shows / Down Hides", "Wheel Toggles Show/Hide"])
        wheelPopup.selectItem(at: preferences.dockWheelVisibilityMode == .toggle ? 1 : 0)
        wheelPopup.target = self
        wheelPopup.action = #selector(wheelVisibilityModeChanged(_:))
        wheelPopup.widthAnchor.constraint(equalToConstant: 230).isActive = true
        wheelRow.addArrangedSubview(wheelLabel)
        wheelRow.addArrangedSubview(wheelPopup)
        wheelRow.addArrangedSubview(NSView())
        optionsStack.addArrangedSubview(wheelRow)

        let layoutRow = NSStackView()
        layoutRow.orientation = .horizontal
        layoutRow.alignment = .centerY
        layoutRow.spacing = 12
        layoutRow.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 10)

        let layoutLabel = NSTextField(labelWithString: "Icon Layout")
        layoutLabel.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let layoutPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        layoutPopup.addItems(withTitles: ["Focus Order (1 2 3 4 5 6)", "Center First (5 3 1 2 4 6)"])
        layoutPopup.selectItem(at: preferences.switcherLayoutMode == .centerFirst ? 1 : 0)
        layoutPopup.target = self
        layoutPopup.action = #selector(layoutModeChanged(_:))
        layoutPopup.widthAnchor.constraint(equalToConstant: 230).isActive = true
        layoutRow.addArrangedSubview(layoutLabel)
        layoutRow.addArrangedSubview(layoutPopup)
        layoutRow.addArrangedSubview(NSView())
        optionsStack.addArrangedSubview(layoutRow)

        let groups = registry.groupsForDisplay()
        for group in groups {
            let appID = group.id
            let appName = group.displayName
            let row = ShortcutSettingsRow(group: group, preferences: preferences)
            row.onRecord = { [weak self] in
                self?.recordShortcut(appID: appID, appName: appName)
            }
            row.onClear = { [weak self] in
                guard let self else { return }
                self.preferencesStore.update {
                    $0.appShortcuts.removeValue(forKey: appID)
                    $0.globalShortcutApps.remove(appID)
                }
                self.reload()
            }
            row.onGlobalChanged = { [weak self] enabled in
                guard let self else { return }
                self.preferencesStore.update {
                    if enabled { $0.globalShortcutApps.insert(appID) }
                    else { $0.globalShortcutApps.remove(appID) }
                }
                self.reload()
            }
            rowsStack.addArrangedSubview(row)
        }

        if groups.isEmpty {
            let empty = NSTextField(labelWithString: "No switchable application windows are currently available.")
            empty.textColor = .secondaryLabelColor
            empty.alignment = .center
            empty.frame.size.height = 80
            rowsStack.addArrangedSubview(empty)
        }
    }

    private func recordSwitcherShortcut(_ role: SwitcherShortcutRole) {
        Notice.show("Press a shortcut", subtitle: "Keyboard or mouse side button")
        hotKeys.recordShortcut(for: role.noticeLabel) { [weak self] combo in
            guard let self else { return }
            self.preferencesStore.update { prefs in
                guard let combo else { return }
                switch role {
                case .next:
                    prefs.switcherShortcut = combo
                case .previous:
                    prefs.switcherPreviousShortcut = combo
                }
            }
            self.reload()
        }
    }

    private func recordShortcut(appID: String, appName: String) {
        Notice.show("Press a shortcut", subtitle: "Keyboard or mouse side button")
        hotKeys.recordShortcut(for: appName) { [weak self] combo in
            guard let self else { return }
            guard let combo else {
                self.reload()
                return
            }
            self.preferencesStore.update { prefs in
                prefs.appShortcuts[appID] = combo
                prefs.globalShortcutApps.insert(appID)
            }
            self.reload()
        }
    }

    private func makeHeaderLabel(_ text: String, width: CGFloat) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.widthAnchor.constraint(equalToConstant: width).isActive = true
        return label
    }

    @objc private func refreshApps() {
        registry.refreshNow()
        reload()
    }

    @objc private func openConfig() {
        preferencesStore.openConfigFile()
    }

    @objc private func switcherModeChanged(_ sender: NSPopUpButton) {
        let mode: SwitcherMode = sender.indexOfSelectedItem == 1 ? .macOSDock : .customDock
        preferencesStore.update { $0.switcherMode = mode }
        if mode == .macOSDock {
            Notice.show("macOS Dock mode", subtitle: "Uses the system Dock when macOS allows it")
        }
    }

    @objc private func hideSystemDockChanged(_ sender: NSButton) {
        SystemDockController.setHiddenPreference(sender.state == .on, preferencesStore: preferencesStore)
    }

    @objc private func wheelVisibilityModeChanged(_ sender: NSPopUpButton) {
        let mode: DockWheelVisibilityMode = sender.indexOfSelectedItem == 1 ? .toggle : .directional
        preferencesStore.update { $0.dockWheelVisibilityMode = mode }
    }

    @objc private func layoutModeChanged(_ sender: NSPopUpButton) {
        let mode: SwitcherLayoutMode = sender.indexOfSelectedItem == 1 ? .centerFirst : .focusOrder
        preferencesStore.update { $0.switcherLayoutMode = mode }
    }

    private func clear(stack: NSStackView) {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }
}

private enum SwitcherShortcutRole {
    case next
    case previous

    var noticeLabel: String {
        switch self {
        case .next: return "Show / Next"
        case .previous: return "Show / Previous"
        }
    }
}

final class SwitcherShortcutRow: NSView {
    var onRecord: (() -> Void)?
    var onReset: (() -> Void)?

    init(title: String, subtitle: String, shortcut: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 700, height: 62))
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.45).cgColor

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 62)
        ])

        let symbol = NSImageView(image: NSImage(systemSymbolName: "rectangle.2.swap", accessibilityDescription: nil) ?? NSImage())
        symbol.symbolConfiguration = .init(pointSize: 22, weight: .medium)
        symbol.contentTintColor = .controlAccentColor
        symbol.widthAnchor.constraint(equalToConstant: 32).isActive = true
        symbol.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        let subtitleLabel = NSTextField(labelWithString: subtitle)
        subtitleLabel.font = .systemFont(ofSize: 11)
        subtitleLabel.textColor = .secondaryLabelColor
        let textStack = NSStackView(views: [titleLabel, subtitleLabel])
        textStack.orientation = .vertical
        textStack.spacing = 2
        textStack.widthAnchor.constraint(equalToConstant: 270).isActive = true

        let shortcutLabel = NSTextField(labelWithString: shortcut)
        shortcutLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        shortcutLabel.lineBreakMode = .byTruncatingTail
        shortcutLabel.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let record = NSButton(title: "Record", target: self, action: #selector(recordPressed))
        let reset = NSButton(title: "Reset", target: self, action: #selector(resetPressed))

        stack.addArrangedSubview(symbol)
        stack.addArrangedSubview(textStack)
        stack.addArrangedSubview(shortcutLabel)
        stack.addArrangedSubview(spacer)
        stack.addArrangedSubview(record)
        stack.addArrangedSubview(reset)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func recordPressed() {
        onRecord?()
    }

    @objc private func resetPressed() {
        onReset?()
    }
}

final class ShortcutSettingsRow: NSView {
    var onRecord: (() -> Void)?
    var onClear: (() -> Void)?
    var onGlobalChanged: ((Bool) -> Void)?

    private let globalCheck: NSButton

    init(group: AppGroup, preferences: Preferences) {
        globalCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 700, height: 54))
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.45).cgColor

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 54)
        ])

        let icon = NSImageView()
        icon.image = group.icon
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 32).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let appLabel = NSTextField(labelWithString: group.displayName)
        appLabel.lineBreakMode = .byTruncatingTail
        appLabel.widthAnchor.constraint(equalToConstant: 220).isActive = true

        let shortcutText = preferences.appShortcuts[group.id]?.displayString ?? "Not set"
        let shortcutLabel = NSTextField(labelWithString: shortcutText)
        shortcutLabel.textColor = preferences.appShortcuts[group.id] == nil ? .secondaryLabelColor : .labelColor
        shortcutLabel.lineBreakMode = .byTruncatingTail
        shortcutLabel.widthAnchor.constraint(equalToConstant: 190).isActive = true

        globalCheck.state = preferences.globalShortcutApps.contains(group.id) ? .on : .off
        globalCheck.target = self
        globalCheck.action = #selector(globalChanged)
        globalCheck.widthAnchor.constraint(equalToConstant: 70).isActive = true

        let record = NSButton(title: "Record", target: self, action: #selector(recordPressed))
        let clear = NSButton(title: "Clear", target: self, action: #selector(clearPressed))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(appLabel)
        stack.addArrangedSubview(shortcutLabel)
        stack.addArrangedSubview(globalCheck)
        stack.addArrangedSubview(spacer)
        stack.addArrangedSubview(record)
        stack.addArrangedSubview(clear)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func recordPressed() {
        onRecord?()
    }

    @objc private func clearPressed() {
        onClear?()
    }

    @objc private func globalChanged() {
        onGlobalChanged?(globalCheck.state == .on)
    }
}
