# Super Tab

An ⌥Tab app switcher for macOS: hold Option, tap Tab, type to find any app — running or not — and let go.
Native ⌘Tab is left alone.

Super Tab is a fork of [BetterCmdTab](https://github.com/rokartur/BetterCmdTab) by [@rokartur](https://github.com/rokartur), GPL-3.0.
What changed from upstream so far:

- Default trigger is ⌥Tab (apps) and ⌥` (windows) instead of ⌘Tab / ⌘`.
- Letter hints are off by default, so typing starts a search right away.
- App name, bundle ID (`com.letscodetothebeach.supertab`) and update source.

Internal names (target, folders, Swift types) still say BetterCmdTab, so upstream changes merge cleanly.

## Build

Requires Xcode 26 and macOS 13 or later.

```bash
xcodebuild -project BetterCmdTab.xcodeproj -scheme BetterCmdTab -configuration Release \
  -derivedDataPath build CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
open "build/Build/Products/Release/Super Tab.app"
```

On first launch grant **Accessibility** in System Settings → Privacy & Security → Accessibility.
An ad-hoc signed build gets a new signature each time, so macOS may ask again after a rebuild.

Merge upstream: `git fetch upstream && git merge upstream/main`.

## Features

**Switching**

- Tap ⌘Tab to switch instantly, hold to open the switcher. Shift steps backwards.
- Type a letter to jump, or press `/` to fuzzy-search windows and launch any installed app.
- `` ⌘` `` cycles the front app's windows. The scroll wheel moves the selection.
- Opens on the display you're working on. Can stay open after you release ⌘.
- Three- or four-finger swipe opens the switcher or switches Spaces, with optional haptics.

**Windows and tabs**

- Press `\` to pick a tab: Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera, Dia, Finder, Terminal, iTerm. Or list every tab as its own row.
- Close, minimize, zoom, hide, quit, or force-quit (`⌘⌥Q`) right from the switcher.
- Tile with `⌃⌘` arrows (press again for ½ → ⅔ → ⅓), maximize, center, or send a window to the next display.

**Filtering**

- Sort by recent apps, recent windows, name, launch order, or Dock order.
- Show all Spaces, the current one, or only what's visible on your displays.
- Pin favorites, hide apps, or let an app skip ⌘Tab (always or in fullscreen).
- Scoped hotkeys open a pre-filtered switcher with its own layout and rules.
- Nine app hotkeys focus or launch a chosen app directly.

**Everything else**

- Dock unread badges and a playing-audio indicator in the switcher.
- Reopen recently quit apps. Instant Space switching with no animation.
- Keeps working while a password field holds Secure Event Input.
- Hidden from screen sharing and recordings (macOS 14.6+).
- Opacity, corner radius, material, size, and grid columns. Optional accent or custom selection color. Follows Reduce Motion.
- Export settings as JSON, or sync them live with `~/.config/bettercmdtab/config.json` (a generated `schema.json` gives editors autocomplete).

Every option is documented in the [docs](https://bettercmdtab.app/docs).

## Privacy

No telemetry, analytics, crash reporting, or account. The only network requests go to GitHub, and only when checking for updates.

## Contributing

Issues and pull requests welcome. Build and test instructions are in [CONTRIBUTING.md](CONTRIBUTING.md#building).

## License

[GPL v3](LICENSE), same as upstream. See [NOTICE](NOTICE). Original work by [@rokartur](https://github.com/rokartur), inspired by [AltTab](https://alt-tab.app/), [Witch](https://manytricks.com/witch/), and [Contexts](https://contexts.co/).
