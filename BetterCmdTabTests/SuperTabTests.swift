import Foundation
import Testing
@testable import BetterCmdTab

@Suite("Super Tab")
struct SuperTabTests {
    @Test("↓ widens and ↑ narrows the scope, clamped at both ends")
    func scopeStepping() {
        #expect(PanelScope.allApps.stepped(by: 1) == .dock)
        #expect(PanelScope.allApps.stepped(by: -1) == .currentSpace)
        #expect(PanelScope.dock.stepped(by: 1) == .dock)
        #expect(PanelScope.currentSpace.stepped(by: -1) == .currentSpace)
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
