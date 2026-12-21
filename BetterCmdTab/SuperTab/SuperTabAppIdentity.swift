import AppKit

/// Which app a running process really is. Progressive web apps (firefoxpwa) and
/// apps that embed a browser engine run from another bundle, so macOS reports
/// that bundle's ID, name and icon (Firefox). Super Tab shows the app the
/// person installed instead.
@MainActor
enum SuperTabAppIdentity {
    /// The installed app this process stands for, when its bundle is somebody
    /// else's: the process name differs from its bundle's name and an installed
    /// app carries the process name.
    static func ownAppURL(of app: NSRunningApplication) -> URL? {
        guard let name = app.localizedName, let bundleURL = app.bundleURL else { return nil }
        return ownAppURL(processName: name, bundleURL: bundleURL, bundleID: app.bundleIdentifier,
                         candidates: InstalledAppsIndex.shared.appsByName[name] ?? [],
                         runningPaths: runningBundlePaths())
    }

    /// `candidates` are the installed apps carrying the process name, in index
    /// order. When several share the name (the firefoxpwa "ChatGPT" in
    /// ~/Applications and OpenAI's ChatGPT in /Applications), the one this
    /// process stands for is the one whose bundle ID shares the stand-in's product
    /// prefix (si.filips.firefoxpwa.site.* for si.filips.firefoxpwa.runtime), then
    /// one that is not running as itself; ties keep index order. Pure.
    nonisolated static func ownAppURL(processName: String, bundleURL: URL, bundleID: String?,
                                      candidates: [InstalledApp],
                                      runningPaths: @autoclosure () -> Set<String>) -> URL? {
        // Only a bundle kept in an app's support folder stands in for another app
        // (firefoxpwa runtime, an embedded engine); Xcode-beta in /Applications does not.
        guard bundleURL.path.contains("/Library/Application Support/") else { return nil }
        let bundleName = bundleURL.deletingPathExtension().lastPathComponent
        guard bundleName.compare(processName, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame else { return nil }
        let ownPath = bundleURL.standardizedFileURL.path
        let others = candidates.filter { $0.url.standardizedFileURL.path != ownPath }
        guard let first = others.first else { return nil }
        if others.count == 1 { return first.url }
        let running = runningPaths()
        func score(_ app: InstalledApp) -> Int {
            (sharesProductPrefix(app.bundleID, bundleID) ? 2 : 0)
                + (running.contains(app.url.standardizedFileURL.path) ? 0 : 1)
        }
        var best = first
        for app in others.dropFirst() where score(app) > score(best) { best = app }
        return best.url
    }

    /// Whether two bundle IDs share their first three components (vendor and
    /// product), case folded. Pure.
    nonisolated static func sharesProductPrefix(_ a: String, _ b: String?) -> Bool {
        guard let b else { return false }
        let pa = a.lowercased().split(separator: ".").prefix(3), pb = b.lowercased().split(separator: ".").prefix(3)
        return pa.count == 3 && pa.elementsEqual(pb)
    }

    /// Bundle paths of every running regular app; an installed app at one of
    /// these paths is running, whatever its bundle ID.
    static func runningBundlePaths() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let url = app.bundleURL else { return nil }
            return url.standardizedFileURL.path
        })
    }

    /// Drops a running app with no window when a stand-in process of the same
    /// name has one: a PWA's launcher process next to the PWA itself.
    nonisolated static func droppingWindowlessTwins<Row>(_ rows: [Row], bundlePath: (Row) -> String?,
                                                       standInTarget: (Row) -> String?,
                                                       hasWindow: (Row) -> Bool, isRunning: (Row) -> Bool) -> [Row] {
        // Only the stand-in's own launcher is a twin (matched by bundle path, not by name):
        // OpenAI's ChatGPT.app stays when the ChatGPT PWA has a window.
        let launchers = Set(rows.filter { isRunning($0) && hasWindow($0) }.compactMap(standInTarget))
        return rows.filter { row in
            guard isRunning(row), !hasWindow(row), let path = bundlePath(row) else { return true }
            return !launchers.contains(path)
        }
    }
}

/// Row filters for the panel scopes, shared by every rebuild path.
enum SuperTabScopeRows {
    /// Window rows that are open here: a real window, not minimized, app not hidden.
    @MainActor static func openWindowRows(_ rows: [SwitcherRow]) -> [SwitcherRow] {
        rows.filter { $0.window != nil && !$0.isMinimized && !$0.isHidden && !$0.isPlaceholder }
    }
}
