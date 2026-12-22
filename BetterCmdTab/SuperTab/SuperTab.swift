import AppKit

// Super Tab additions to the BetterCmdTab base. Kept in their own folder so
// upstream merges touch as few upstream files as possible.

/// What the open switcher lists. ↑ narrows, ↓ widens:
/// This Space → All Apps → Dock.
enum PanelScope: String, CaseIterable, Sendable {
    /// Apps with at least one open window (not minimized, not hidden) on the Space you
    /// are looking at; an app whose windows are all closed is left out (REQ-SC-08, 0.2.4).
    case currentSpace
    /// Every running app, on every Space. Same as the classic ⌘Tab list.
    case allApps
    /// The apps kept in the Dock, in Dock order, running or not. A Dock app that
    /// is not running shows as a launch tile.
    case dock

    var displayName: String {
        switch self {
        case .currentSpace: return String(localized: "This Space")
        case .allApps: return String(localized: "All Apps")
        case .dock: return String(localized: "Dock")
        }
    }

    /// The Space filter this scope asks of the catalog.
    var spaceScope: SpaceScope {
        self == .currentSpace ? .visibleSpaces : .allSpaces
    }

    /// A saved scope name; 0.2.1–0.2.3's "openWindows" became This Space.
    static func saved(_ raw: String) -> PanelScope? {
        raw == "openWindows" ? .currentSpace : PanelScope(rawValue: raw)
    }

    /// The next scope in the cycle; wraps at both ends (Space → All → Dock → Space).
    func stepped(by delta: Int) -> PanelScope {
        let all = Self.allCases
        let i = all.firstIndex(of: self) ?? 0
        let n = all.count
        return all[((i + delta) % n + n) % n]
    }
}

/// Super Tab preferences. Plain `UserDefaults` reads, so they are cheap and
/// safe from any thread; the settings pane writes them directly.
/// How the switcher panel's glass is dressed on macOS 26.
enum PanelGlassStyle: String, CaseIterable {
    /// The system ⌘Tab panel's material, measured from captures of it: a light blur under
    /// a thin grey veil, no shadow (see `SwitcherView.applyGlassStyle`).
    case apple
    /// Upstream BetterCmdTab: clear glass under a HUD frost and a dim, darker and calmer on busy wallpapers.
    case clearHaze

    var displayName: String {
        switch self {
        case .apple: return String(localized: "Like ⌘Tab")
        case .clearHaze: return String(localized: "Clear glass + frost")
        }
    }
}

/// "Open on" setting: remember the last scope (default) or always one scope.
enum OpenScopeMode: Equatable, Sendable {
    case remember
    case fixed(PanelScope)

    init?(rawValue: String) {
        if rawValue == "remember" { self = .remember; return }
        guard let scope = PanelScope.saved(rawValue) else { return nil }
        self = .fixed(scope)
    }

    var rawValue: String {
        switch self {
        case .remember: return "remember"
        case .fixed(let scope): return scope.rawValue
        }
    }

    static let allCases: [OpenScopeMode] = [.remember] + PanelScope.allCases.map { .fixed($0) }

    var displayName: String {
        switch self {
        case .remember: return String(localized: "Last used")
        case .fixed(let scope): return scope.displayName
        }
    }
}

enum SuperTabPrefs {
    enum Keys {
        static let arrowKeysCycleScope = "SuperTab.arrowKeysCycleScope"
        static let defaultPanelScope = "SuperTab.defaultPanelScope"
        static let openScopeMode = "SuperTab.openScopeMode"
        static let lastPanelScope = "SuperTab.lastPanelScope"
        static let motionDurationMs = "SuperTab.motionDurationMs"
        static let glassStyle = "SuperTab.glassStyle"
        static let pinnedShortcut = "SuperTab.pinnedShortcut"
        static let dockRow = "SuperTab.dockRow"
    }

    /// A small row of the Dock's apps under the big row (REQ-SW-17). On by default.
    static var dockRowEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Keys.dockRow) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.dockRow) }
    }

    /// ⌥Space opens the switcher on All Apps, already pinned (REQ-SW-16). On by default.
    /// Read on the event tap's thread: a plain `UserDefaults` read.
    nonisolated static var pinnedShortcutEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Keys.pinnedShortcut) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.pinnedShortcut) }
    }

    /// The panel's Liquid Glass look on macOS 26 (earlier systems keep the HUD blur).
    static var glassStyle: PanelGlassStyle {
        get { UserDefaults.standard.string(forKey: Keys.glassStyle).flatMap(PanelGlassStyle.init(rawValue:)) ?? .apple }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Keys.glassStyle) }
    }

    static let defaultMotionDurationMs = 160
    static let motionDurationRange: ClosedRange<Int> = 0...600

    /// ↑/↓ change the scope instead of moving the selection (grid and preview layouts).
    static var arrowKeysCycleScope: Bool {
        // Always on: ↑/↓ change the scope, there is no other use for them (REQ-SC-02).
        get { true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.arrowKeysCycleScope) }
    }

    /// Which scope the switcher opens on: the last one used, or a fixed one.
    static var openScopeMode: OpenScopeMode {
        get {
            let d = UserDefaults.standard
            if let mode = d.string(forKey: Keys.openScopeMode).flatMap(OpenScopeMode.init(rawValue:)) { return mode }
            // 0.1.x "Open on" chose a fixed scope; keep a non-default choice.
            if let old = d.string(forKey: Keys.defaultPanelScope).flatMap(PanelScope.init(rawValue:)), old != .allApps {
                return .fixed(old)
            }
            return .remember
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Keys.openScopeMode) }
    }

    /// The scope the switcher was last left on (saved on every change, so Esc keeps it too).
    static var lastPanelScope: PanelScope {
        get { UserDefaults.standard.string(forKey: Keys.lastPanelScope).flatMap(PanelScope.saved) ?? .allApps }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Keys.lastPanelScope) }
    }

    /// The scope the next opening uses.
    static var openingScope: PanelScope {
        switch openScopeMode {
        case .remember: return lastPanelScope
        case .fixed(let scope): return scope
        }
    }

    /// The fixed scope of 0.1.x (kept for the old settings row until it is replaced).
    static var defaultPanelScope: PanelScope {
        get { UserDefaults.standard.string(forKey: Keys.defaultPanelScope).flatMap(PanelScope.init(rawValue:)) ?? .allApps }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Keys.defaultPanelScope) }
    }

    /// Duration of the switcher's glides (selection, resize, tab strip), in ms.
    static var motionDurationMs: Int {
        get {
            let v = UserDefaults.standard.object(forKey: Keys.motionDurationMs) as? Int ?? defaultMotionDurationMs
            return v.clamped(to: motionDurationRange)
        }
        set { UserDefaults.standard.set(newValue.clamped(to: motionDurationRange), forKey: Keys.motionDurationMs) }
    }
}

enum DockApps {
    /// Launch tiles for the Dock apps that are not running, keyed by bundle ID.
    /// Resolves each through Launch Services; apps that are no longer installed are skipped.
    static func launchableRows(dockBundleIDs: [String], runningBundleIDs: Set<String>) -> [SwitcherRow] {
        dockBundleIDs.compactMap { id in
            guard !runningBundleIDs.contains(id),
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "", options: [.anchored, .backwards])
            return SwitcherRow(launchable: InstalledApp(name: name, bundleID: id, url: url))
        }
    }
}

/// Super Tab search: app names only (never window titles), best match first,
/// ties in the incoming (most recently used) order. Pure, so it is unit tested.
enum SuperTabSearch {
    static func rankedMatches(preparedQuery: FuzzyMatch.PreparedQuery, foldedAppNames: [String]) -> [Int] {
        var scored: [(idx: Int, score: Int)] = []
        scored.reserveCapacity(foldedAppNames.count)
        for (i, name) in foldedAppNames.enumerated() {
            if let s = FuzzyMatch.scoreFolded(preparedQuery: preparedQuery, foldedAppName: name, foldedWindowTitle: "") {
                scored.append((i, s))
            }
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.idx < $1.idx }
        return scored.map(\.idx)
    }

    static func rankedMatches(query: String, appNames: [String]) -> [Int] {
        rankedMatches(preparedQuery: FuzzyMatch.prepareQuery(FuzzyMatch.fold(query)), foldedAppNames: appNames.map(FuzzyMatch.fold))
    }
}

/// Super Tab key rules for the open switcher.
enum SuperTabKeys {
    /// ⌥ alone among ⌘⌃⌥⇧ (Caps Lock and Fn ignored): the chord for the pinned panel.
    nonisolated static func isPinnedChord(_ flags: CGEventFlags) -> Bool {
        flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]) == .maskAlternate
    }

    /// Space pins the panel while nothing is typed yet; inside a query it is a space,
    /// so "Visual Studio" can be found. With ⌥ held, Space types a no-break space (REQ-SW-15).
    static func spacePins(_ ch: Character, query: String) -> Bool {
        query.isEmpty && (ch == " " || ch == "\u{00A0}")
    }

    /// Any key other than the trigger (⌥, ⇧, Tab) parks the panel: releasing ⌥
    /// no longer switches; Return, a click or Esc ends it.
    static func parksOnRelease(_ event: HotkeyTap.Event) -> Bool {
        switch event {
        case .nextRow, .prevRow, .spatialLeft, .spatialRight,
             .searchInput, .searchInputKey, .searchBackspace, .letterInput, .letterInputKey, .toggleSearch,
             .pinPanel, .openPinned:
            return true
        default:
            return false
        }
    }
}
