import BetterShortcuts

// The Super Tab spec (ops repo docs/product/concept.md) in one place: the
// BetterCmdTab features Super Tab drops are forced off here, whatever an older
// build or an imported settings file stored. Applied after every load of the
// preferences, so a dropped feature can never leak back from old defaults.

extension Preferences {
    func applySuperTabPolicy() {
        // Apps only: one tile per app, never a window, tab or preview row (SWI-001).
        if !applicationsOnly { applicationsOnly = true }
        if windowDrillEnabled { windowDrillEnabled = false }          // ↓ changes scope, never opens windows (SWI-002)
        if tabDrillEnabled { tabDrillEnabled = false }
        if windowShelf != .off { windowShelf = .off }
        if handoffPlacement != .off { handoffPlacement = .off }
        if expandTabsAsWindows { expandTabsAsWindows = false }
        if expandBrowserTabsAsWindows { expandBrowserTabsAsWindows = false }
        if searchExpandsBrowserTabs { searchExpandsBrowserTabs = false }
        if browserTabMRU { browserTabMRU = false }
        if browserTabPreviews { browserTabPreviews = false }
        if livePreviews { livePreviews = false }
        if showRecentlyClosed { showRecentlyClosed = false }
        if showUnreadBadges { showUnreadBadges = false }
        if !showWindowlessApps { showWindowlessApps = true }
        if !showHiddenApps { showHiddenApps = true }
        if !appExceptions.isEmpty { appExceptions = [] }              // Finder always shows, like ⌘Tab
        if !pinnedBundleIDs.isEmpty { pinnedBundleIDs = [] }
        if !windowTitleExclusions.isEmpty { windowTitleExclusions = [:] }
        if switcherLayoutMode != .gridView { switcherLayoutMode = .gridView }
        if !gridSingleRow { gridSingleRow = true }
        if showWindowTitleLabel { showWindowTitleLabel = false }      // the app name only, never a window title
        if !showApplicationNames { showApplicationNames = true }
        if showWindowStatusIcons { showWindowStatusIcons = false }
        if spaceScope != .allSpaces { spaceScope = .allSpaces }      // the panel's own scopes do the filtering
        if sortOrder != .mru { sortOrder = .mru }
        if initialSelection != .nextApp { initialSelection = .nextApp }

        // Keys: Tab forward, ⇧Tab back, nothing on a bare Shift; typing searches (SWI-003, SWI-005).
        if shiftTapStepsBackward { shiftTapStepsBackward = false }
        if backtickReversesAppSwitching { backtickReversesAppSwitching = false }
        if letterHintsEnabled { letterHintsEnabled = false }
        if vimNavigationEnabled { vimNavigationEnabled = false }
        if oneHandLetterHints { oneHandLetterHints = false }
        if homeRowLetterHints { homeRowLetterHints = false }
        if !fuzzySearchEnabled { fuzzySearchEnabled = true }
        if !searchIncludesLaunchableApps { searchIncludesLaunchableApps = true }
        if !fuzzySearchRankBestMatchFirst { fuzzySearchRankBestMatchFirst = true }
        if searchDismissMode != .holdModifier { searchDismissMode = .holdModifier }
        if stayOpenOnRelease { stayOpenOnRelease = false }
        if stayOpenOnQuickTap { stayOpenOnQuickTap = false }

        // No other input paths.
        if experimentalSwipeTrigger { experimentalSwipeTrigger = false }
        if scrollToSwitch { scrollToSwitch = false }
        if hoverActionsEnabled { hoverActionsEnabled = false }
        if !directActivationBindings.isEmpty { directActivationBindings = [] }
        if !scopedShortcuts.isEmpty { scopedShortcuts = [] }
        if !shortcutOverrides.isEmpty { shortcutOverrides = [:] }    // no per-shortcut overrides re-enabling any of the above
        if hapticOnCommit { hapticOnCommit = false }
        if soundOnCommit { soundOnCommit = false }
    }
}

enum SuperTabShortcutPolicy {
    /// Every recorded shortcut except the switcher's own trigger: ⌥`, window
    /// tiling, direct activation, scoped switchers, Spaces, hide/show all, and
    /// the in-panel action keys (⌘W ⌘M ⌘H ⌘Q ⌘F ⌘/ ⌘\) (SWI-004, SWI-005).
    static var droppedNames: [BetterShortcuts.Name] {
        let profileKeys = [SwitchTarget.switchApps.storageKey, SwitchTarget.switchWindows.storageKey]
        return BetterShortcuts.Name.allCases.filter { $0 != .switchApps }
            + BetterShortcuts.Name.panelActionKeys.map(\.name)
            + profileKeys.flatMap { BetterShortcuts.Name.profilePanelKeys(for: $0).map(\.name) }
            + [.spaceSwitcher, .windowOverview, .hideAllWindows, .showAllWindows]
    }

    /// Clears the dropped shortcuts (a stored "disabled" marker wins over a
    /// name's default), so no global hotkey and no in-panel command is left.
    static func apply() {
        for name in droppedNames where BetterShortcuts.getShortcut(for: name) != nil {
            BetterShortcuts.setShortcut(nil, for: name)
        }
    }
}
