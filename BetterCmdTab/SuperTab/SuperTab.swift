import AppKit

// Super Tab additions to the BetterCmdTab base. Kept in their own folder so
// upstream merges touch as few upstream files as possible.

/// What the open switcher lists. ↑ narrows, ↓ widens:
/// This Space → All Apps → Dock.
enum PanelScope: String, CaseIterable, Sendable {
    /// Apps with a window on the Space you are looking at (every display's current Space).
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

    /// The next scope in the cycle, clamped at both ends (no wrap, so holding
    /// ↓ lands on Dock and stays there).
    func stepped(by delta: Int) -> PanelScope {
        let all = Self.allCases
        let i = all.firstIndex(of: self) ?? 0
        return all[max(0, min(all.count - 1, i + delta))]
    }
}

/// Super Tab preferences. Plain `UserDefaults` reads, so they are cheap and
/// safe from any thread; the settings pane writes them directly.
/// How the switcher panel's glass is dressed on macOS 26.
enum PanelGlassStyle: String, CaseIterable {
    /// Regular Liquid Glass with nothing over it, as the system ⌘Tab switcher draws it.
    case apple
    /// Upstream BetterCmdTab: clear glass under a HUD frost and a dim, darker and calmer on busy wallpapers.
    case clearHaze

    var displayName: String {
        switch self {
        case .apple: return String(localized: "Liquid Glass (like ⌘Tab)")
        case .clearHaze: return String(localized: "Clear glass + frost")
        }
    }
}

enum SuperTabPrefs {
    enum Keys {
        static let arrowKeysCycleScope = "SuperTab.arrowKeysCycleScope"
        static let defaultPanelScope = "SuperTab.defaultPanelScope"
        static let motionDurationMs = "SuperTab.motionDurationMs"
        static let glassStyle = "SuperTab.glassStyle"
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
        get { UserDefaults.standard.object(forKey: Keys.arrowKeysCycleScope) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.arrowKeysCycleScope) }
    }

    /// The scope the switcher opens on.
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
