import AppKit
import Foundation
import Testing
import BetterShortcuts
@testable import BetterCmdTab

/// Super Tab 0.2 spec cases (ops repo docs/product/modules/*/test-cases.md).
@MainActor
@Suite("Super Tab simplify", .serialized)
struct SuperTabSimplifyTests {
    // MARK: Dock row (0.2.8)

    @Test("The Dock row shows in the app switcher unless typing, in the Dock scope or turned off (CASE-SW-18)")
    func dockRowShows() {
        #expect(SuperTabDockRow.shows(enabled: true, appSwitcher: true, scope: .allApps, query: ""))
        #expect(SuperTabDockRow.shows(enabled: true, appSwitcher: true, scope: .currentSpace, query: ""))
        #expect(!SuperTabDockRow.shows(enabled: true, appSwitcher: true, scope: .allApps, query: "sa"))
        #expect(!SuperTabDockRow.shows(enabled: true, appSwitcher: true, scope: .dock, query: ""))
        #expect(!SuperTabDockRow.shows(enabled: false, appSwitcher: true, scope: .allApps, query: ""))
        #expect(!SuperTabDockRow.shows(enabled: true, appSwitcher: false, scope: .allApps, query: ""))
    }

    @Test("The panel's material layers follow its size, with no autoresizing mask (CASE-SW-23)")
    @MainActor func backdropsFollowSize() {
        let view = SwitcherView(frame: .zero)
        for size in [NSSize(width: 1712, height: 213), .zero, NSSize(width: 445, height: 292)] {
            view.setFrameSize(size)
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
            for layer in view.backdrops {
                #expect(layer.autoresizingMask == [])
                #expect(layer.frame.size == size)
            }
        }
    }

    @Test("A Dock row PWA finds the runtime that holds its window (CASE-SW-22)")
    func dockRowPWA() {
        let pwa = "/Users/q/Applications/ChatGPT.app"
        let running: [(pid: pid_t, bundlePath: String?, ownPath: String?)] = [
            (10, pwa, nil),                                                   // windowless launcher
            (11, "/Users/q/Library/Application Support/firefoxpwa/runtime/Firefox.app", pwa),
            (12, "/Applications/ChatGPT.app", nil),                           // OpenAI's app, not the PWA
        ]
        #expect(SuperTabDockRow.pids(forAppAt: pwa, running: running) == [10, 11])
        #expect(SuperTabDockRow.pids(forAppAt: "/Applications/ChatGPT.app", running: running) == [12])
    }

    @Test("Dock row icons are dim at rest, brighter on the row, full under the pointer (CASE-SW-21)")
    func dockRowDim() {
        #expect(SwitcherDockRowView.iconAlpha(isHovered: false, rowHovered: false) == 0.50)
        #expect(SwitcherDockRowView.iconAlpha(isHovered: false, rowHovered: true) == 0.68)
        #expect(SwitcherDockRowView.iconAlpha(isHovered: true, rowHovered: true) == 1.0)
    }

    @Test("Dock row entries keep the Dock's order and its exact app paths (CASE-SW-19)")
    func dockRowEntries() {
        func tile(_ id: String?, _ path: String?) -> [String: Any] {
            var data: [String: Any] = [:]
            if let id { data["bundle-identifier"] = id }
            if let path { data["file-data"] = ["_CFURLString": "file://" + path, "_CFURLStringType": 15] }
            return ["tile-data": data]
        }
        let tiles = [
            tile("com.apple.Safari", "/Applications/Safari.app/"),
            tile("si.filips.firefoxpwa.site.01ABC", "/Users/x/Applications/ChatGPT.app/"),
            tile("com.openai.chat", "/Applications/ChatGPT.app/"),
            tile("com.apple.Safari", "/Applications/Safari.app/"),   // a duplicate tile
            tile("com.example.gone", nil),                           // not installed
            ["tile-type": "spacer-tile"],
        ]
        let resolve: (String) -> URL? = { $0 == "com.apple.finder" ? URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app") : nil }
        let entries = SuperTabDockRow.entries(tiles: tiles, resolve: resolve)
        #expect(entries.map(\.name) == ["Finder", "Safari", "ChatGPT", "ChatGPT"])
        #expect(entries[2].url.path == "/Users/x/Applications/ChatGPT.app")
    }

    // MARK: ⌥Space opens pinned (0.2.7)

    @Test("⌥Space is the pinned chord only with ⌥ alone; the setting is on by default (CASE-SW-17)")
    func pinnedChord() {
        #expect(SuperTabKeys.isPinnedChord(.maskAlternate))
        #expect(SuperTabKeys.isPinnedChord([.maskAlternate, .maskAlphaShift, .maskSecondaryFn]))
        #expect(!SuperTabKeys.isPinnedChord([.maskAlternate, .maskCommand]))
        #expect(!SuperTabKeys.isPinnedChord([.maskAlternate, .maskShift]))
        #expect(!SuperTabKeys.isPinnedChord([]))
        let key = SuperTabPrefs.Keys.pinnedShortcut
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        #expect(SuperTabPrefs.pinnedShortcutEnabled)
        SuperTabPrefs.pinnedShortcutEnabled = false
        #expect(!SuperTabPrefs.pinnedShortcutEnabled)
        #expect(SuperTabKeys.parksOnRelease(.openPinned))
    }

    // MARK: Space pins (0.2.6)

    @Test("Space pins while nothing is typed; inside a query it is a space (CASE-SW-16)")
    func spacePins() {
        #expect(SuperTabKeys.spacePins(" ", query: ""))
        #expect(SuperTabKeys.spacePins("\u{00A0}", query: ""))   // ⌥Space
        #expect(!SuperTabKeys.spacePins(" ", query: "visual"))
        #expect(!SuperTabKeys.spacePins("v", query: ""))
        #expect(SuperTabKeys.parksOnRelease(.pinPanel))
    }

    // MARK: Pinned key hints (0.2.5)

    @Test("A pinned panel shows esc in its corner; unpinned shows no key hints (CASE-SW-15)")
    func pinnedKeyCaps() {
        let view = SwitcherView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        #expect(view.pinnedKeyCaps == (false, false))
        view.setPinned(true)
        #expect(view.pinnedKeyCaps.esc)
        #expect(!view.pinnedKeyCaps.enter)   // no rows, so no chosen app to mark
        view.setPinned(false)
        #expect(view.pinnedKeyCaps == (false, false))
    }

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
        let chatgpt = InstalledApp(name: "ChatGPT", bundleID: "si.filips.firefoxpwa.site.01ABC",
                                   url: URL(fileURLWithPath: "/Users/x/Applications/ChatGPT.app"))
        func own(_ process: String, _ bundle: String, _ candidates: [InstalledApp], id: String? = nil) -> URL? {
            SuperTabAppIdentity.ownAppURL(processName: process, bundleURL: URL(fileURLWithPath: bundle), bundleID: id,
                                          candidates: candidates, runningPaths: [])
        }
        #expect(own("ChatGPT", runtime.path, [chatgpt], id: "si.filips.firefoxpwa.runtime") == chatgpt.url)
        // An app in /Applications whose process name differs (Xcode-beta runs as "Xcode") is itself.
        #expect(own("Xcode", "/Applications/Xcode-beta.app",
                    [InstalledApp(name: "Xcode", bundleID: "com.apple.dt.Xcode", url: URL(fileURLWithPath: "/Applications/Xcode.app"))]) == nil)
        // A normal app keeps its own bundle.
        let firefox = InstalledApp(name: "Firefox", bundleID: "org.mozilla.firefox", url: URL(fileURLWithPath: "/Applications/Firefox.app"))
        #expect(own("Firefox", "/Applications/Firefox.app", [firefox]) == nil)
        // No installed app by that name: keep the bundle.
        #expect(own("Kaku GUI", "/Applications/Kaku.app", []) == nil)
    }

    @Test("A PWA picks its own app over a same-named app elsewhere, so its custom icon shows (LOO-005)")
    func pwaIdentityNameClash() {
        let runtime = URL(fileURLWithPath: "/Users/x/Library/Application Support/firefoxpwa/runtime/Firefox.app")
        let openAI = InstalledApp(name: "ChatGPT", bundleID: "com.openai.codex", url: URL(fileURLWithPath: "/Applications/ChatGPT.app"))
        let pwa = InstalledApp(name: "ChatGPT", bundleID: "si.filips.firefoxpwa.site.01ABC",
                               url: URL(fileURLWithPath: "/Users/x/Applications/ChatGPT.app"))
        // The index lists the /Applications app first (outside home wins name clashes).
        let byName = InstalledAppsIndex.appsByName([pwa, openAI], home: "/Users/x")
        #expect(byName["ChatGPT"]?.map(\.url) == [openAI.url, pwa.url])
        // Same product prefix as the runtime wins, running or not.
        for running: Set<String> in [[], [openAI.url.path], [pwa.url.path]] {
            #expect(SuperTabAppIdentity.ownAppURL(processName: "ChatGPT", bundleURL: runtime, bundleID: "si.filips.firefoxpwa.runtime",
                                                  candidates: byName["ChatGPT"]!, runningPaths: running) == pwa.url)
        }
        // No bundle ID hint: an app already running as itself is not this process.
        let other = InstalledApp(name: "ChatGPT", bundleID: "com.example.wrapper", url: pwa.url)
        #expect(SuperTabAppIdentity.ownAppURL(processName: "ChatGPT", bundleURL: runtime, bundleID: "org.example.engine",
                                              candidates: [openAI, other], runningPaths: [openAI.url.path]) == other.url)
        // Nothing to tell them apart: index order.
        #expect(SuperTabAppIdentity.ownAppURL(processName: "ChatGPT", bundleURL: runtime, bundleID: nil,
                                              candidates: [openAI, other], runningPaths: []) == openAI.url)
        #expect(SuperTabAppIdentity.sharesProductPrefix("SI.Filips.FirefoxPWA.site.X", "si.filips.firefoxpwa.runtime"))
        #expect(!SuperTabAppIdentity.sharesProductPrefix("com.openai.codex", "com.openai"))
    }

    @Test("A windowless launcher next to the same-named app with a window is dropped (CASE-SW-12)")
    func twins() {
        struct R { let path: String; let target: String?; let window: Bool; let running: Bool }
        let pwa = "/u/Applications/ChatGPT.app"
        let rows = [R(path: "/u/Library/Application Support/firefoxpwa/runtime/Firefox.app", target: pwa, window: true, running: true),
                    R(path: pwa, target: nil, window: false, running: true),                     // the PWA launcher: dropped
                    R(path: "/Applications/ChatGPT.app", target: nil, window: false, running: true), // OpenAI's app: kept
                    R(path: "/System/Library/CoreServices/Finder.app", target: nil, window: false, running: true)]
        let kept = SuperTabAppIdentity.droppingWindowlessTwins(rows, bundlePath: \.path, standInTarget: \.target,
                                                               hasWindow: \.window, isRunning: \.running)
        #expect(kept.map(\.path) == [rows[0].path, "/Applications/ChatGPT.app", "/System/Library/CoreServices/Finder.app"])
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
