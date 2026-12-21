import AppKit

/// A not-yet-running application discovered on disk. Carries only Sendable
/// fields so the index can be built off the main actor; the icon is fetched
/// lazily on access (main thread, at render time).
struct InstalledApp: Sendable, Hashable {
    let name: String
    let bundleID: String
    let url: URL
    /// `name` pre-folded for fuzzy matching, computed once at scan time (off
    /// main) so the per-keystroke launcher search never re-folds every name.
    let foldedName: String

    init(name: String, bundleID: String, url: URL) {
        self.name = name
        self.bundleID = bundleID
        self.url = url
        foldedName = FuzzyMatch.fold(name)
    }

    var icon: NSImage? { NSWorkspace.shared.icon(forFile: url.path) }
}

/// Catalog of installed apps, used by the switcher's search mode to offer
/// not-yet-running apps for launching. Built off-main and refreshed lazily so
/// it never blocks a reveal; matches exclude apps that are already running.
/// Also resolves the Dock's Handoff app by display name (`urlsByName`).
@MainActor
final class InstalledAppsIndex {
    static let shared = InstalledAppsIndex()

    private var apps: [InstalledApp] = []
    /// Display name → bundle URL. Resolves the Dock's Handoff item, which names its
    /// app only by display name.
    private(set) var urlsByName: [String: URL] = [:]
    /// Display name → every installed app with that name, outside `~` first. A
    /// stand-in process (PWA) picks its own app among same-named ones.
    private(set) var appsByName: [String: [InstalledApp]] = [:]
    private var building = false
    private var lastBuilt: Date?
    /// Rebuild if the cache is older than this — picks up newly installed apps
    /// without rescanning on every search keystroke.
    private let staleness: TimeInterval = 120

    private init() {}

    /// Called on the main actor after each rebuild, so an open search can pick up the new list.
    var onRebuilt: (() -> Void)?

    /// Super Tab: build at launch so the first search already has every app (SEA-003).
    func warmUp() { ensureFresh() }

    /// Kick a background rebuild if the cache is empty or stale. Cheap to call
    /// repeatedly (e.g. each time search is entered).
    func ensureFresh() {
        if building { return }
        if let lastBuilt, Date().timeIntervalSince(lastBuilt) < staleness, !apps.isEmpty { return }
        building = true
        // Dock apps installed outside the scanned folders still count as installed (SEA-002).
        // Off the main thread: this runs on a ⌥Tab press, before the reveal.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let dockURLs = CatalogFilter.dockBundleIDs().compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            let scanned = Self.scan(extraAppURLs: dockURLs)
            let urlsByName = Self.urlsByName(scanned, home: NSHomeDirectory())
            let appsByName = Self.appsByName(scanned, home: NSHomeDirectory())
            DispatchQueue.main.async {
                guard let self else { return }
                let changed = self.urlsByName != urlsByName || self.appsByName != appsByName
                self.apps = scanned
                self.urlsByName = urlsByName
                self.appsByName = appsByName
                self.building = false
                self.lastBuilt = Date()
                // Icons of PWAs depend on this list (SuperTabAppIdentity); drop icons resolved before it existed.
                if changed { IconCache.clear() }
                self.onRebuilt?()
            }
        }
    }

    /// Display name → bundle URL. On a name clash an app outside `home` wins, since a
    /// bundle in the user-writable `~/Applications` could pose as a system app;
    /// otherwise the first app wins. Pure.
    nonisolated static func urlsByName(_ apps: [InstalledApp], home: String) -> [String: URL] {
        let homePrefix = home + "/"
        var result: [String: URL] = [:]
        for app in apps {
            if let kept = result[app.name] {
                guard kept.path.hasPrefix(homePrefix), !app.url.path.hasPrefix(homePrefix) else { continue }
            }
            result[app.name] = app.url
        }
        return result
    }

    /// Display name → all apps with that name, apps outside `home` first, scan
    /// order otherwise. Pure.
    nonisolated static func appsByName(_ apps: [InstalledApp], home: String) -> [String: [InstalledApp]] {
        let homePrefix = home + "/"
        var result: [String: [InstalledApp]] = [:]
        for app in apps { result[app.name, default: []].append(app) }
        return result.mapValues { group in
            group.filter { !$0.url.path.hasPrefix(homePrefix) } + group.filter { $0.url.path.hasPrefix(homePrefix) }
        }
    }

    /// Fuzzy-matched installed apps not already running, in scan order, capped
    /// at `limit`. Empty query returns nothing (launcher only augments an
    /// active search).
    func matches(query: String, excludingRunning runningBundleIDs: Set<String>, excludingPaths: Set<String> = [], limit: Int) -> [InstalledApp] {
        guard !query.isEmpty else { return [] }
        let foldedQuery = FuzzyMatch.fold(query)
        var result: [InstalledApp] = []
        // `scan()` already deduplicates by bundle ID, so this loop doesn't have to.
        for app in apps {
            if runningBundleIDs.contains(app.bundleID) || excludingPaths.contains(app.url.standardizedFileURL.path) { continue }
            if FuzzyMatch.matchesFolded(foldedQuery: foldedQuery, foldedAppName: app.foldedName, foldedWindowTitle: "") {
                result.append(app)
                if result.count >= limit { break }
            }
        }
        return result
    }

    // MARK: - Scanning

    /// Enumerate `.app` bundles in the standard locations. One level deep per
    /// directory (plus the Utilities subfolders listed) — enough to cover
    /// virtually every user-facing app without an expensive deep crawl.
    nonisolated static func scan(extraAppURLs: [URL] = []) -> [InstalledApp] {
        let searchDirectories = [
            "/Applications",
            "/Applications/Utilities",
            "/System/Applications",
            "/System/Applications/Utilities",
            NSHomeDirectory() + "/Applications",
        ]
        let fm = FileManager.default
        var result: [InstalledApp] = []
        var seenBundleIDs = Set<String>()

        // `Bundle(url:)` parses Info.plist into in-memory CFDictionaries and
        // caches them on the Bundle instance. Without an autoreleasepool the
        // ~150 transient bundles created during a scan stay resident until
        // the enclosing runloop drains — a >5MB hump while the index builds.
        // Drain per-directory so memory is reclaimed as we go.
        // Super Tab: one level of /Applications subfolders too (Adobe, Microsoft, …).
        var directories = searchDirectories
        for top in ["/Applications", NSHomeDirectory() + "/Applications"] {
            for entry in (try? fm.contentsOfDirectory(atPath: top)) ?? [] where !entry.hasSuffix(".app") && !entry.hasPrefix(".") {
                var isDir: ObjCBool = false
                let path = top + "/" + entry
                if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue, path != "/Applications/Utilities" {
                    directories.append(path)
                }
            }
        }
        var candidates: [[URL]] = directories.map { dir in
            ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".app") }
                .map { URL(fileURLWithPath: dir).appendingPathComponent($0) }
        }
        candidates.append(extraAppURLs)
        for urls in candidates {
            autoreleasepool {
                for url in urls {
                    guard let bundle = Bundle(url: url),
                          let bundleID = bundle.bundleIdentifier,
                          !seenBundleIDs.contains(bundleID) else { continue }
                    seenBundleIDs.insert(bundleID)
                    // `displayName(atPath:)` respects localization, but returns a
                    // trailing ".app" when the user enabled "show all filename
                    // extensions" in Finder — strip it so the switcher never shows it.
                    var name = fm.displayName(atPath: url.path)
                    if name.hasSuffix(".app") { name.removeLast(4) }
                    // /Applications/Safari.app symlinks into the Cryptex; the link's icon carries an alias arrow (#173).
                    result.append(InstalledApp(name: name, bundleID: bundleID, url: url.resolvingSymlinksInPath()))
                }
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
