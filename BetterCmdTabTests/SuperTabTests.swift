import Foundation
import Testing
@testable import BetterCmdTab

@Suite("Super Tab")
struct SuperTabTests {
    @Test("↓ and ↑ cycle the four scopes and wrap (CASE-SC-01, CASE-SC-03)")
    func scopeStepping() {
        #expect(PanelScope.allCases == [.openWindows, .currentSpace, .allApps, .dock])
        #expect(PanelScope.allApps.stepped(by: 1) == .dock)
        #expect(PanelScope.dock.stepped(by: 1) == .openWindows)
        #expect(PanelScope.openWindows.stepped(by: -1) == .dock)
        #expect(PanelScope.openWindows.spaceScope == .visibleSpaces)
    }

    @Test("Each scope asks the catalog for the right Space filter")
    func scopeSpaceFilter() {
        #expect(PanelScope.currentSpace.spaceScope == .visibleSpaces)
        #expect(PanelScope.allApps.spaceScope == .allSpaces)
        #expect(PanelScope.dock.spaceScope == .allSpaces)
    }

    @Test("Dock order puts kept apps first in Dock order")
    func dockOrder() {
        let items = ["c", "a", "x", "b"]
        let sorted = CatalogFilter.sortedByDock(items, dockBundleIDs: ["a", "b", "c"], bundleID: { $0 }, pid: { _ in nil })
        #expect(sorted.prefix(3) == ["a", "b", "c"])
    }
}
