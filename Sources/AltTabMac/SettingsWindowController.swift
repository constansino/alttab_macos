import AppKit
import UniformTypeIdentifiers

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
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "AltTabMac Settings"
        window.minSize = NSSize(width: 720, height: 740)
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

        let longPressRow = NSStackView()
        longPressRow.orientation = .horizontal
        longPressRow.alignment = .centerY
        longPressRow.spacing = 12
        longPressRow.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 10)

        let longPressLabel = NSTextField(labelWithString: "Long Press")
        longPressLabel.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let longPressEnabled = NSButton(checkboxWithTitle: "Enabled", target: self, action: #selector(longPressEnabledChanged(_:)))
        longPressEnabled.state = preferences.longPressEnabled ? .on : .off

        let durationLabel = NSTextField(labelWithString: "Hold")
        let durationField = NSTextField(string: String(format: "%.2f", preferences.longPressDuration))
        durationField.target = self
        durationField.action = #selector(longPressDurationFieldChanged(_:))
        durationField.widthAnchor.constraint(equalToConstant: 58).isActive = true

        let durationStepper = NSStepper()
        durationStepper.minValue = 0.15
        durationStepper.maxValue = 10.0
        durationStepper.increment = 0.05
        durationStepper.doubleValue = clampLongPressDuration(preferences.longPressDuration)
        durationStepper.target = self
        durationStepper.action = #selector(longPressDurationStepperChanged(_:))

        let secondsLabel = NSTextField(labelWithString: "sec")
        longPressRow.addArrangedSubview(longPressLabel)
        longPressRow.addArrangedSubview(longPressEnabled)
        longPressRow.addArrangedSubview(durationLabel)
        longPressRow.addArrangedSubview(durationField)
        longPressRow.addArrangedSubview(durationStepper)
        longPressRow.addArrangedSubview(secondsLabel)
        longPressRow.addArrangedSubview(NSView())
        optionsStack.addArrangedSubview(longPressRow)

        let longPressActionRow = NSStackView()
        longPressActionRow.orientation = .horizontal
        longPressActionRow.alignment = .centerY
        longPressActionRow.spacing = 12
        longPressActionRow.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 10)

        let actionLabel = NSTextField(labelWithString: "Hold Action")
        actionLabel.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let actionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        actionPopup.addItems(withTitles: ["Mission Control (F3)", "Press Keyboard Shortcut", "Open Application", "Run Shell Command", "Disabled"])
        actionPopup.selectItem(at: index(for: preferences.longPressActionType))
        actionPopup.target = self
        actionPopup.action = #selector(longPressActionTypeChanged(_:))
        actionPopup.widthAnchor.constraint(equalToConstant: 230).isActive = true

        longPressActionRow.addArrangedSubview(actionLabel)
        longPressActionRow.addArrangedSubview(actionPopup)
        addLongPressActionDetail(to: longPressActionRow, preferences: preferences)
        optionsStack.addArrangedSubview(longPressActionRow)

        let pointerRow = NSStackView()
        pointerRow.orientation = .horizontal
        pointerRow.alignment = .centerY
        pointerRow.spacing = 12
        pointerRow.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 10)

        let pointerLabel = NSTextField(labelWithString: "Hold Pointer")
        pointerLabel.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let pointerPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        pointerPopup.addItems(withTitles: ["Restore Before Warp", "Keep Current Position", "Warp to Screen Center"])
        pointerPopup.selectItem(at: index(for: preferences.longPressPointerMode))
        pointerPopup.target = self
        pointerPopup.action = #selector(longPressPointerModeChanged(_:))
        pointerPopup.widthAnchor.constraint(equalToConstant: 230).isActive = true

        pointerRow.addArrangedSubview(pointerLabel)
        pointerRow.addArrangedSubview(pointerPopup)
        pointerRow.addArrangedSubview(NSView())
        optionsStack.addArrangedSubview(pointerRow)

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

    private func addLongPressActionDetail(to row: NSStackView, preferences: Preferences) {
        switch preferences.longPressActionType {
        case .disabled, .missionControl:
            row.addArrangedSubview(NSView())
        case .keyboardShortcut:
            let shortcut = preferences.longPressKeyboardShortcut?.displayString ?? "Not set"
            let label = NSTextField(labelWithString: shortcut)
            label.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
            label.lineBreakMode = .byTruncatingTail
            label.widthAnchor.constraint(equalToConstant: 140).isActive = true
            let record = NSButton(title: "Record", target: self, action: #selector(recordLongPressShortcut))
            row.addArrangedSubview(label)
            row.addArrangedSubview(record)
            row.addArrangedSubview(NSView())
        case .openApplication:
            let path = preferences.longPressApplicationPath
            let title = path.isEmpty ? "No app selected" : URL(fileURLWithPath: path).lastPathComponent
            let label = NSTextField(labelWithString: title)
            label.lineBreakMode = .byTruncatingMiddle
            label.widthAnchor.constraint(equalToConstant: 170).isActive = true
            let choose = NSButton(title: "Choose", target: self, action: #selector(chooseLongPressApplication))
            row.addArrangedSubview(label)
            row.addArrangedSubview(choose)
            row.addArrangedSubview(NSView())
        case .shellCommand:
            let command = NSTextField(string: preferences.longPressShellCommand)
            command.placeholderString = "zsh command"
            command.target = self
            command.action = #selector(longPressCommandChanged(_:))
            command.widthAnchor.constraint(equalToConstant: 260).isActive = true
            let save = NSButton(title: "Save", target: self, action: #selector(saveLongPressCommand(_:)))
            row.addArrangedSubview(command)
            row.addArrangedSubview(save)
            row.addArrangedSubview(NSView())
        }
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

    @objc private func longPressEnabledChanged(_ sender: NSButton) {
        preferencesStore.update { $0.longPressEnabled = sender.state == .on }
    }

    @objc private func longPressDurationFieldChanged(_ sender: NSTextField) {
        preferencesStore.update { $0.longPressDuration = clampLongPressDuration(sender.doubleValue) }
        reload()
    }

    @objc private func longPressDurationStepperChanged(_ sender: NSStepper) {
        preferencesStore.update { $0.longPressDuration = clampLongPressDuration(sender.doubleValue) }
        reload()
    }

    @objc private func longPressActionTypeChanged(_ sender: NSPopUpButton) {
        preferencesStore.update { $0.longPressActionType = actionType(for: sender.indexOfSelectedItem) }
        reload()
    }

    @objc private func longPressPointerModeChanged(_ sender: NSPopUpButton) {
        preferencesStore.update { $0.longPressPointerMode = pointerMode(for: sender.indexOfSelectedItem) }
    }

    @objc private func recordLongPressShortcut() {
        Notice.show("Press long press action", subtitle: "Keyboard shortcut only")
        hotKeys.recordShortcut(for: "Long Press Action") { [weak self] combo in
            guard let self else { return }
            guard let combo else {
                self.reload()
                return
            }
            guard combo.kind == .keyboard else {
                Notice.show("Shortcut not saved", subtitle: "Long press action replays keyboard shortcuts only")
                self.reload()
                return
            }
            self.preferencesStore.update { prefs in
                prefs.longPressKeyboardShortcut = combo
                prefs.longPressActionType = .keyboardShortcut
            }
            self.reload()
        }
    }

    @objc private func chooseLongPressApplication() {
        let panel = NSOpenPanel()
        panel.title = "Choose Long Press Application"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        if panel.runModal() == .OK, let url = panel.url {
            preferencesStore.update { prefs in
                prefs.longPressApplicationPath = url.path
                prefs.longPressActionType = .openApplication
            }
            reload()
        }
    }

    @objc private func longPressCommandChanged(_ sender: NSTextField) {
        preferencesStore.update { $0.longPressShellCommand = sender.stringValue }
    }

    @objc private func saveLongPressCommand(_ sender: NSButton) {
        guard let row = sender.superview as? NSStackView,
              let field = row.arrangedSubviews.compactMap({ $0 as? NSTextField }).last else { return }
        preferencesStore.update { prefs in
            prefs.longPressShellCommand = field.stringValue
            prefs.longPressActionType = .shellCommand
        }
        reload()
    }

    private func clampLongPressDuration(_ value: Double) -> Double {
        max(0.15, min(10.0, value.isFinite ? value : 1.0))
    }

    private func index(for type: LongPressActionType) -> Int {
        switch type {
        case .missionControl: return 0
        case .keyboardShortcut: return 1
        case .openApplication: return 2
        case .shellCommand: return 3
        case .disabled: return 4
        }
    }

    private func actionType(for index: Int) -> LongPressActionType {
        switch index {
        case 1: return .keyboardShortcut
        case 2: return .openApplication
        case 3: return .shellCommand
        case 4: return .disabled
        default: return .missionControl
        }
    }

    private func index(for mode: LongPressPointerMode) -> Int {
        switch mode {
        case .restoreBeforeWarp: return 0
        case .keepCurrent: return 1
        case .screenCenter: return 2
        }
    }

    private func pointerMode(for index: Int) -> LongPressPointerMode {
        switch index {
        case 1: return .keepCurrent
        case 2: return .screenCenter
        default: return .restoreBeforeWarp
        }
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
