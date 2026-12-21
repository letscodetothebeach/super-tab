import AppKit
import Sparkle

// Super Tab updates (Sparkle 2). Once a day Super Tab reads the update feed of
// the latest GitHub release of letscodetothebeach/super-tab; "Check for
// Updates…" (menu bar, Settings) asks at once. Sparkle checks the EdDSA
// signature of the feed and of the zip before it opens either. No system
// profile is sent.
//
// The facts live in BetterCmdTab/Info.plist: SUFeedURL (the one place the feed
// address is written), SUPublicEDKey, SUEnableAutomaticChecks,
// SUScheduledCheckInterval (one day), SURequireSignedFeed,
// SUVerifyUpdateBeforeExtraction, SUEnableSystemProfiling (off).
// A copy that cannot update never starts Sparkle (no request, nothing written
// to its preferences): the Debug build (bundle id ….debug), the unit tests,
// and a build whose key is the placeholder. A local test feed
// (http://127.0.0.1) is the one exception, for the release scripts' tests.

enum SuperTabUpdateFeed {
    /// The bundle id of the released app: the only one that checks on its own.
    static let releaseBundleIdentifier = "com.letscodetothebeach.supertab"
    /// 32 zero bytes: no signature can match it, so a build carrying it never updates.
    static let placeholderKey = String(repeating: "A", count: 43) + "="
}

/// What Info.plist and the bundle say about updates (pure, for the tests).
struct SuperTabUpdateSettings: Equatable {
    var feed: URL?
    var publicKey: String
    var bundleIdentifier: String?
    var isAppBundle: Bool

    init(info: [String: Any], bundleIdentifier: String?, isAppBundle: Bool) {
        feed = (info["SUFeedURL"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        publicKey = ((info["SUPublicEDKey"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self.bundleIdentifier = bundleIdentifier
        self.isAppBundle = isAppBundle
    }

    /// A feed on this Mac (the release scripts' update test).
    var feedIsLocal: Bool {
        guard let feed, feed.scheme == "http" else { return false }
        return feed.host == "127.0.0.1" || feed.host == "localhost"
    }

    /// Why this copy does not update itself; nil when it does.
    var reason: String? {
        guard isAppBundle, bundleIdentifier != nil else {
            return String(localized: "This copy of Super Tab does not update itself.")
        }
        guard let feed, feed.scheme == "https" || feedIsLocal,
              !publicKey.isEmpty, publicKey != SuperTabUpdateFeed.placeholderKey else {
            return String(localized: "This build has no update key, so it does not update itself.")
        }
        if bundleIdentifier != SuperTabUpdateFeed.releaseBundleIdentifier && !feedIsLocal {
            return String(localized: "This test copy does not update itself.")
        }
        return nil
    }

    var canRun: Bool { reason == nil }
}

@MainActor
final class SuperTabUpdater: NSObject, SPUStandardUserDriverDelegate {
    static let shared = SuperTabUpdater()

    private(set) var controller: SPUStandardUpdaterController?
    let settings = SuperTabUpdateSettings(
        info: Bundle.main.infoDictionary ?? [:],
        bundleIdentifier: Bundle.main.bundleIdentifier,
        isAppBundle: Bundle.main.bundleURL.pathExtension == "app")

    /// Starts Sparkle once; its scheduled checks run on its own timer. A copy
    /// that cannot update starts nothing.
    func start() {
        guard controller == nil, settings.canRun else { return }
        let c = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
        c.updater.sendsSystemProfile = false
        controller = c
        c.startUpdater()
    }

    var canUpdate: Bool { controller != nil }

    /// "Check for updates automatically" in Settings: Sparkle's own setting.
    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    /// Check for Updates…: Sparkle's window says "up to date", shows the
    /// update and its notes, or the error.
    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        guard let c = controller else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Updates are off")
            alert.informativeText = settings.reason ?? ""
            alert.addButton(withTitle: String(localized: "OK"))
            alert.runModal()
            return
        }
        c.checkForUpdates(nil)
    }

    // MARK: SPUStandardUserDriverDelegate

    /// Super Tab lives in the menu bar with no window: an update found by the
    /// daily check would open its window behind other apps, so bring it forward.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard handleShowingUpdate, !state.userInitiated else { return }
        MainActor.assumeIsolated { NSApp.activate(ignoringOtherApps: true) }
    }
}
