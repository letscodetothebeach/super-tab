import AppKit
import BetterShortcuts

/// Super Tab settings: one page, seven sections, no tabs (SET-001,
/// ops repo docs/product/modules/settings/spec.md).
@MainActor
final class SuperTabSettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SuperTabSettingsWindowController()

    private let speedSlider = NSSlider(value: 160, minValue: 0, maxValue: 600, target: nil, action: nil)
    private let speedValue = NSTextField(labelWithString: "")
    private let scopePopup = NSPopUpButton()
    private let loginSwitch = NSSwitch()
    private let accessStatus = NSTextField(labelWithString: "")
    private let accessButton = NSButton(title: "", target: nil, action: nil)
    private let updatesSwitch = NSSwitch()
    private let pinnedSwitch = NSSwitch()
    private let dockRowSwitch = NSSwitch()
    var onClose: (() -> Void)?

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 400),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = String(localized: "Super Tab Settings")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.setAccessibilityIdentifier("superTabSettings")
        let content = makeContent()
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        window.setContentSize(content.fittingSize)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    func present() {
        refresh()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { onClose?() }

    func windowDidBecomeKey(_ notification: Notification) { refresh() }

    // MARK: Content

    private func makeContent() -> NSView {
        let recorder = BetterShortcuts.RecorderCocoa(for: .switchApps, policy: .reservedRejecting)
        recorder.setAccessibilityIdentifier("shortcutRecorder")
        let reset = NSButton(title: String(localized: "Default"), target: self, action: #selector(resetShortcut))
        reset.controlSize = .small
        reset.bezelStyle = .rounded

        speedSlider.target = self
        speedSlider.action = #selector(speedChanged)
        speedSlider.isContinuous = true
        speedSlider.setAccessibilityIdentifier("motionSpeed")
        speedValue.alignment = .right
        speedValue.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        speedValue.textColor = .secondaryLabelColor

        scopePopup.removeAllItems()
        for mode in OpenScopeMode.allCases {
            scopePopup.addItem(withTitle: mode.displayName)
            scopePopup.lastItem?.representedObject = mode.rawValue
        }
        scopePopup.target = self
        scopePopup.action = #selector(scopeChanged)
        scopePopup.setAccessibilityIdentifier("openScope")

        loginSwitch.target = self
        loginSwitch.action = #selector(loginChanged)
        loginSwitch.setAccessibilityIdentifier("launchAtLogin")

        pinnedSwitch.target = self
        pinnedSwitch.action = #selector(pinnedChanged)
        pinnedSwitch.setAccessibilityIdentifier("pinnedShortcut")
        let pinnedText = NSTextField(labelWithString: String(localized: "⌥Space opens All Apps, pinned"))
        dockRowSwitch.target = self
        dockRowSwitch.action = #selector(dockRowChanged)
        dockRowSwitch.setAccessibilityIdentifier("dockRow")
        let dockRowText = NSTextField(labelWithString: String(localized: "Your Dock's apps, small, under the switcher"))

        accessButton.title = String(localized: "Open System Settings")
        accessButton.target = self
        accessButton.action = #selector(openAccessibility)
        accessButton.controlSize = .small
        accessButton.bezelStyle = .rounded

        updatesSwitch.target = self
        updatesSwitch.action = #selector(updatesChanged)
        updatesSwitch.setAccessibilityIdentifier("automaticUpdates")
        let updatesText = NSTextField(labelWithString: String(localized: "Check for updates automatically"))
        let checkNow = NSButton(title: String(localized: "Check Now"), target: self, action: #selector(checkForUpdates))
        checkNow.controlSize = .small
        checkNow.bezelStyle = .rounded
        checkNow.setAccessibilityIdentifier("checkForUpdates")

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let about = NSTextField(wrappingLabelWithString: String(
            localized: "Super Tab \(version). Free software under the GPL-3 licence, based on BetterCmdTab by rokartur."))
        about.textColor = .secondaryLabelColor
        about.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let source = NSButton(title: String(localized: "Source code"), target: self, action: #selector(openSource))
        source.bezelStyle = .inline
        source.controlSize = .small

        speedSlider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        speedValue.widthAnchor.constraint(equalToConstant: 56).isActive = true
        about.preferredMaxLayoutWidth = 280
        about.widthAnchor.constraint(equalToConstant: 280).isActive = true

        let rows: [(String, NSView)] = [
            (String(localized: "Shortcut"), row(recorder, reset)),
            (String(localized: "Pinned panel"), row(pinnedSwitch, pinnedText)),
            (String(localized: "Dock row"), row(dockRowSwitch, dockRowText)),
            (String(localized: "Animation speed"), row(speedSlider, speedValue)),
            (String(localized: "Open on"), scopePopup),
            (String(localized: "Open at login"), loginSwitch),
            (String(localized: "Accessibility"), row(accessStatus, accessButton)),
            (String(localized: "Updates"), column(row(updatesSwitch, updatesText), checkNow)),
            (String(localized: "About"), column(about, source)),
        ]
        let form = NSStackView(views: rows.map { title, control in
            let l = label(title)
            l.alignment = .right
            l.widthAnchor.constraint(equalToConstant: 120).isActive = true
            let r = NSStackView(views: [l, control])
            r.orientation = .horizontal
            r.spacing = 14
            r.alignment = (control as? NSStackView)?.orientation == .vertical ? .top : .centerY
            return r
        })
        form.orientation = .vertical
        form.alignment = .leading
        form.spacing = 16

        let container = NSView()
        form.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(form)
        NSLayoutConstraint.activate([
            form.topAnchor.constraint(equalTo: container.topAnchor, constant: 24),
            form.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -24),
            form.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            container.widthAnchor.constraint(equalToConstant: 480),
        ])
        return container
    }

    private func label(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        return l
    }

    private func row(_ views: NSView...) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .horizontal
        s.spacing = 8
        s.alignment = .centerY
        return s
    }

    private func column(_ views: NSView...) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 4
        return s
    }

    // MARK: State

    private func refresh() {
        speedSlider.integerValue = SuperTabPrefs.motionDurationMs
        updateSpeedLabel()
        scopePopup.selectItem(at: OpenScopeMode.allCases.firstIndex(of: SuperTabPrefs.openScopeMode) ?? 0)
        LaunchAtLogin.shared.refresh()
        loginSwitch.state = LaunchAtLogin.shared.isEnabled ? .on : .off
        pinnedSwitch.state = SuperTabPrefs.pinnedShortcutEnabled ? .on : .off
        dockRowSwitch.state = SuperTabPrefs.dockRowEnabled ? .on : .off
        let trusted = AccessibilityCheck.isTrusted
        accessStatus.stringValue = trusted ? String(localized: "Granted") : String(localized: "Not granted")
        accessStatus.textColor = trusted ? .secondaryLabelColor : .systemRed
        accessButton.isHidden = trusted
        let updater = SuperTabUpdater.shared
        updatesSwitch.isEnabled = updater.canUpdate
        updatesSwitch.state = updater.automaticallyChecks ? .on : .off
    }

    private func updateSpeedLabel() {
        let ms = SuperTabPrefs.motionDurationMs
        speedValue.stringValue = ms == 0 ? String(localized: "Off") : "\(ms) ms"
    }

    // MARK: Actions

    @objc private func resetShortcut() {
        BetterShortcuts.reset(.switchApps)
    }

    @objc private func speedChanged() {
        let step = 10
        SuperTabPrefs.motionDurationMs = (speedSlider.integerValue + step / 2) / step * step
        updateSpeedLabel()
    }

    @objc private func scopeChanged() {
        if let raw = scopePopup.selectedItem?.representedObject as? String, let mode = OpenScopeMode(rawValue: raw) {
            SuperTabPrefs.openScopeMode = mode
        }
    }

    @objc private func dockRowChanged() {
        SuperTabPrefs.dockRowEnabled = dockRowSwitch.state == .on
    }

    @objc private func pinnedChanged() {
        SuperTabPrefs.pinnedShortcutEnabled = pinnedSwitch.state == .on
    }

    @objc private func loginChanged() {
        LaunchAtLogin.shared.setEnabled(loginSwitch.state == .on)
    }

    @objc private func updatesChanged() {
        SuperTabUpdater.shared.automaticallyChecks = updatesSwitch.state == .on
    }

    @objc private func checkForUpdates() {
        SuperTabUpdater.shared.checkForUpdates()
    }

    @objc private func openAccessibility() {
        AccessibilityCheck.openSystemSettings()
    }

    @objc private func openSource() {
        if let url = URL(string: "https://github.com/letscodetothebeach/super-tab") { NSWorkspace.shared.open(url) }
    }
}
