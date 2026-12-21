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
        return ownAppURL(processName: name, bundleURL: bundleURL, installed: InstalledAppsIndex.shared.urlsByName)
    }

    nonisolated static func ownAppURL(processName: String, bundleURL: URL, installed: [String: URL]) -> URL? {
        // Only a bundle kept in an app's support folder stands in for another app
        // (firefoxpwa runtime, an embedded engine); Xcode-beta in /Applications does not.
        guard bundleURL.path.contains("/Library/Application Support/") else { return nil }
        let bundleName = bundleURL.deletingPathExtension().lastPathComponent
        guard bundleName.compare(processName, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame,
              let url = installed[processName],
              url.standardizedFileURL.path != bundleURL.standardizedFileURL.path else { return nil }
        return url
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
    nonisolated static func droppingWindowlessTwins<Row>(_ rows: [Row], name: (Row) -> String,
                                                       hasWindow: (Row) -> Bool, isRunning: (Row) -> Bool,
                                                       isStandIn: (Row) -> Bool = { _ in true }) -> [Row] {
        let withWindow = Set(rows.filter { isRunning($0) && hasWindow($0) && isStandIn($0) }.map(name))
        return rows.filter { !(isRunning($0) && !hasWindow($0) && withWindow.contains(name($0))) }
    }
}

/// Row filters for the panel scopes, shared by every rebuild path.
enum SuperTabScopeRows {
    /// Window rows that are open here: a real window, not minimized, app not hidden.
    @MainActor static func openWindowRows(_ rows: [SwitcherRow]) -> [SwitcherRow] {
        rows.filter { $0.window != nil && !$0.isMinimized && !$0.isHidden && !$0.isPlaceholder }
    }
}
