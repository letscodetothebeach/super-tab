import Foundation
import Testing
@testable import BetterCmdTab

@Suite("Super Tab updates")
struct SuperTabUpdatesTests {
    private static let feed = "https://github.com/letscodetothebeach/super-tab/releases/latest/download/appcast.xml"
    private static let key = "GSB8J9es9X3QRr9OCa9BEwJtG26bDTz07N/aFFWQAJQ="

    /// The checkout's Info.plist (the test bundle's main bundle is the host app,
    /// whose plist is the same file merged with build settings).
    private static func repoInfoPlist() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("BetterCmdTab/Info.plist")
        let data = try Data(contentsOf: url)
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    private func settings(feed: String? = Self.feed, key: String = Self.key,
                          id: String? = SuperTabUpdateFeed.releaseBundleIdentifier, app: Bool = true) -> SuperTabUpdateSettings {
        var info: [String: Any] = ["SUPublicEDKey": key]
        if let feed { info["SUFeedURL"] = feed }
        return SuperTabUpdateSettings(info: info, bundleIdentifier: id, isAppBundle: app)
    }

    @Test("Info.plist: the feed is the latest GitHub release's appcast, daily checks on, a real 32-byte key")
    func infoPlistFacts() throws {
        let info = try Self.repoInfoPlist()
        #expect(info["SUFeedURL"] as? String == Self.feed)
        #expect(info["SUEnableAutomaticChecks"] as? Bool == true)
        #expect(info["SUScheduledCheckInterval"] as? Int == 86400)
        #expect(info["SURequireSignedFeed"] as? Bool == true)
        #expect(info["SUEnableSystemProfiling"] as? Bool == false)
        let key = try #require(info["SUPublicEDKey"] as? String)
        #expect(Data(base64Encoded: key)?.count == 32)
        #expect(key != SuperTabUpdateFeed.placeholderKey)
    }

    @Test("The released app updates itself")
    func releaseRuns() {
        #expect(settings().canRun)
        #expect(settings().reason == nil)
    }

    @Test("The Debug build never checks on its own")
    func debugNeverRuns() {
        let s = settings(id: "com.letscodetothebeach.supertab.debug")
        #expect(!s.canRun)
        #expect(s.reason != nil)
    }

    @Test("No feed, an http feed, no key or the placeholder key: no updates")
    func missingFactsStop() {
        #expect(!settings(feed: nil).canRun)
        #expect(!settings(feed: "http://example.com/appcast.xml").canRun)
        #expect(!settings(key: "").canRun)
        #expect(!settings(key: SuperTabUpdateFeed.placeholderKey).canRun)
    }

    @Test("Not an app bundle (the unit tests, a bare binary): no updates")
    func notAnAppStops() {
        #expect(!settings(app: false).canRun)
        #expect(!settings(id: nil).canRun)
    }

    @Test("A local test feed runs in any copy (the release scripts' update test)")
    func localFeedRuns() {
        let s = settings(feed: "http://127.0.0.1:8765/appcast.xml", id: "com.letscodetothebeach.supertab.debug")
        #expect(s.feedIsLocal)
        #expect(s.canRun)
    }
}
