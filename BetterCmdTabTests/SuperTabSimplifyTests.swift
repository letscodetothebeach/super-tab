import Foundation
import Testing
import BetterShortcuts
@testable import BetterCmdTab

/// Super Tab 0.2 spec cases (ops repo docs/product/modules/*/test-cases.md).
@MainActor
@Suite("Super Tab simplify", .serialized)
struct SuperTabSimplifyTests {
    // MARK: Keys and identity (0.2.1)

    @Test("Any key but the trigger parks the panel; Tab and ⇧Tab do not (CASE-SW-11)")
    func parking() {
        #expect(SuperTabKeys.parksOnRelease(.searchInput("f")))
        #expect(SuperTabKeys.parksOnRelease(.searchBackspace))
        #expect(SuperTabKeys.parksOnRelease(.nextRow))
        #expect(SuperTabKeys.parksOnRelease(.spatialLeft))
        #expect(!SuperTabKeys.parksOnRelease(.nextApp))
        #expect(!SuperTabKeys.parksOnRelease(.prevApp))
        #expect(!SuperTabKeys.parksOnRelease(.releaseCmd))
    }

    @Test("A PWA running from the firefoxpwa runtime resolves to its own app (CASE-LO-06)")
    func pwaIdentity() {
        let runtime = URL(fileURLWithPath: "/Users/x/Library/Application Support/firefoxpwa/runtime/Firefox.app")
        let chatgpt = URL(fileURLWithPath: "/Users/x/Applications/ChatGPT.app")
        let installed = ["ChatGPT": chatgpt, "Firefox": URL(fileURLWithPath: "/Applications/Firefox.app")]
        #expect(SuperTabAppIdentity.ownAppURL(processName: "ChatGPT", bundleURL: runtime, installed: installed) == chatgpt)
        // An app in /Applications whose process name differs (Xcode-beta runs as "Xcode") is itself.
        #expect(SuperTabAppIdentity.ownAppURL(processName: "Xcode", bundleURL: URL(fileURLWithPath: "/Applications/Xcode-beta.app"),
                                              installed: ["Xcode": URL(fileURLWithPath: "/Applications/Xcode.app")]) == nil)
        // A normal app keeps its own bundle.
        #expect(SuperTabAppIdentity.ownAppURL(processName: "Firefox", bundleURL: URL(fileURLWithPath: "/Applications/Firefox.app"), installed: installed) == nil)
        // No installed app by that name: keep the bundle.
        #expect(SuperTabAppIdentity.ownAppURL(processName: "Kaku GUI", bundleURL: URL(fileURLWithPath: "/Applications/Kaku.app"), installed: installed) == nil)
    }

    @Test("A windowless launcher next to the same-named app with a window is dropped (CASE-SW-12)")
    func twins() {
        struct R { let name: String; let window: Bool; let running: Bool }
        let rows = [R(name: "ChatGPT", window: true, running: true), R(name: "ChatGPT", window: false, running: true),
                    R(name: "Finder", window: false, running: true), R(name: "Calculator", window: false, running: false)]
        let kept = SuperTabAppIdentity.droppingWindowlessTwins(rows, name: \.name, hasWindow: \.window, isRunning: \.running)
        #expect(kept.map(\.name) == ["ChatGPT", "Finder", "Calculator"])
    }

    // MARK: Search (SEA)

    @Test("Search matches app names only, never window titles (CASE-SE-05)")
    func nameOnly() {
        // Zen's window is titled "Firefox release notes"; only the names are searched.
        #expect(SuperTabSearch.rankedMatches(query: "firefox", appNames: ["Zen", "Safari"]).isEmpty)
        #expect(SuperTabSearch.rankedMatches(query: "firefox", appNames: ["Zen", "Firefox"]) == [1])
    }

    @Test("Diacritics and case are folded (CASE-SE-06)")
    func folding() {
        #expect(SuperTabSearch.rankedMatches(query: "ghi chu", appNames: ["Ghi chú"]) == [0])
        #expect(SuperTabSearch.rankedMatches(query: "SAF", appNames: ["Safari"]) == [0])
    }

    @Test("A name that starts with the query ranks before a scattered match (CASE-SE-07)")
    func ranking() {
        let names = ["Pages", "Numbers", "Notes"]
        let ranked = SuperTabSearch.rankedMatches(query: "no", appNames: names)
        #expect(ranked.first == 2)
    }

    @Test("The installed-app scan sees one level of /Applications subfolders and extra Dock URLs (CASE-SE-03)")
    func scanExtras() throws {
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        let apps = InstalledAppsIndex.scan(extraAppURLs: [calculator])
        #expect(apps.contains { $0.bundleID == "com.apple.calculator" })
        #expect(Set(apps.map(\.bundleID)).count == apps.count)
    }

    // MARK: Scope (SCO)

    @Test("Opening scope remembers the last one by default and a fixed choice wins (CASE-SC-07, CASE-SC-10)")
    func openingScope() {
        let d = UserDefaults.standard
        let keys = [SuperTabPrefs.Keys.openScopeMode, SuperTabPrefs.Keys.lastPanelScope]
        let saved = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, saved) { d.set(v, forKey: k) } }

        d.removeObject(forKey: SuperTabPrefs.Keys.openScopeMode)
        SuperTabPrefs.lastPanelScope = .dock
        #expect(SuperTabPrefs.openScopeMode == .remember)
        #expect(SuperTabPrefs.openingScope == .dock)

        SuperTabPrefs.openScopeMode = .fixed(.allApps)
        #expect(SuperTabPrefs.openingScope == .allApps)
        #expect(OpenScopeMode(rawValue: OpenScopeMode.fixed(.currentSpace).rawValue) == .fixed(.currentSpace))
        #expect(OpenScopeMode.allCases.count == PanelScope.allCases.count + 1)
    }

    @Test("A fixed 0.1.x opening scope survives the upgrade; ↑/↓ always change scope (review findings 3, 6)")
    func upgradeScope() {
        let d = UserDefaults.standard
        let keys = [SuperTabPrefs.Keys.openScopeMode, SuperTabPrefs.Keys.defaultPanelScope, SuperTabPrefs.Keys.arrowKeysCycleScope]
        let saved = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, saved) { d.set(v, forKey: k) } }
        d.removeObject(forKey: SuperTabPrefs.Keys.openScopeMode)
        d.set(PanelScope.dock.rawValue, forKey: SuperTabPrefs.Keys.defaultPanelScope)
        #expect(SuperTabPrefs.openScopeMode == .fixed(.dock))
        d.set(PanelScope.allApps.rawValue, forKey: SuperTabPrefs.Keys.defaultPanelScope)
        #expect(SuperTabPrefs.openScopeMode == .remember)
        d.set(false, forKey: SuperTabPrefs.Keys.arrowKeysCycleScope)
        #expect(SuperTabPrefs.arrowKeysCycleScope)
    }

    // MARK: Switching (SWI) and upgrade (SET)

    @Test("Old 0.1.2 settings are forced back to apps only (CASE-SW-07, CASE-SW-08, CASE-SW-03, CASE-ST-04)")
    func policyForcesAppsOnly() {
        let p = Preferences.shared
        p.applicationsOnly = false
        p.windowDrillEnabled = true
        p.tabDrillEnabled = true
        p.shiftTapStepsBackward = true
        p.letterHintsEnabled = true
        p.showWindowTitleLabel = true
        p.appExceptions = [AppException(bundleID: "com.apple.finder", hide: .whenNoWindows, ignore: .never)]
        p.applySuperTabPolicy()
        #expect(p.applicationsOnly)
        #expect(!p.windowDrillEnabled)
        #expect(!p.tabDrillEnabled)
        #expect(!p.shiftTapStepsBackward)
        #expect(!p.letterHintsEnabled)
        #expect(!p.showWindowTitleLabel)
        #expect(p.appExceptions.isEmpty)
        #expect(p.fuzzySearchEnabled && p.searchIncludesLaunchableApps)
    }

    @Test("Only the switcher shortcut survives: no ⌥`, no tiling, no panel commands (CASE-SW-10)")
    func shortcutPolicy() {
        let names = SuperTabShortcutPolicy.droppedNames
        #expect(!names.contains(.switchApps))
        #expect(names.contains(.switchWindows))
        #expect(names.contains(.windowTileLeft))
        #expect(names.contains(.panelClose(for: "switchApps")))
        #expect(names.contains(.panelSearch(for: "switchApps")))
    }
}
