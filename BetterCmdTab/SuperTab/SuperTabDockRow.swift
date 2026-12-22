import AppKit

/// One app in the Dock row under the switcher (REQ-SW-17): the Dock's own order,
/// running or not. Built from the Dock's preferences, so a renamed or custom-iconed
/// app (a PWA, a second ChatGPT) is the exact bundle the Dock points at.
struct DockRowEntry: Equatable {
    let url: URL
    let bundleID: String?
    let name: String
}

enum SuperTabDockRow {
    /// The Dock row shows in the app switcher only, never in the Dock scope (it would repeat
    /// the big row) and never while a query is typed (one big row of results then).
    static func shows(enabled: Bool, appSwitcher: Bool, scope: PanelScope, query: String) -> Bool {
        enabled && appSwitcher && scope != .dock && query.isEmpty
    }

    /// Finder, then the Dock's `persistent-apps` tiles in order, each by the path the Dock
    /// stores (bundle ID as a fallback). Missing apps and duplicates are skipped.
    static func entries(tiles: [[String: Any]], resolve: (String) -> URL? = {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
    }) -> [DockRowEntry] {
        var out: [DockRowEntry] = []
        var seen = Set<String>()
        func add(_ url: URL, _ id: String?) {
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted else { return }
            let name = (url.lastPathComponent as NSString).deletingPathExtension
            out.append(DockRowEntry(url: url, bundleID: id, name: name))
        }
        if let finder = resolve("com.apple.finder") { add(finder, "com.apple.finder") }
        for tile in tiles {
            guard let data = tile["tile-data"] as? [String: Any] else { continue }
            let id = data["bundle-identifier"] as? String
            let file = (data["file-data"] as? [String: Any])?["_CFURLString"] as? String
            let fileURL = file.flatMap { $0.hasPrefix("file://") ? URL(string: $0) : URL(fileURLWithPath: $0) }
            if let fileURL, fileURL.pathExtension == "app" {
                add(fileURL, id)
            } else if let id, let url = resolve(id) {
                add(url, id)
            }
        }
        return out
    }

    /// The live Dock, with apps that are no longer on disk left out.
    static func currentEntries() -> [DockRowEntry] {
        let tiles = UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
        return entries(tiles: tiles).filter { FileManager.default.fileExists(atPath: $0.url.path) }
    }

    /// Open apps the Dock shows after its divider: regular apps that are not kept in it,
    /// in launch order, Super Tab itself left out.
    static func openNotKept(kept: [DockRowEntry], running: [NSRunningApplication], ownPid: pid_t) -> [DockRowEntry] {
        let keptPaths = Set(kept.map { $0.url.standardizedFileURL.path })
        let keptIDs = Set(kept.compactMap(\.bundleID))
        var seen = Set<String>()
        return running.compactMap { app in
            guard app.activationPolicy == .regular, app.processIdentifier != ownPid,
                  let url = app.bundleURL else { return nil }
            let path = url.standardizedFileURL.path
            if keptPaths.contains(path) || app.bundleIdentifier.map(keptIDs.contains) == true { return nil }
            guard seen.insert(path).inserted else { return nil }
            let name = app.localizedName ?? (url.lastPathComponent as NSString).deletingPathExtension
            return DockRowEntry(url: url, bundleID: app.bundleIdentifier, name: name)
        }
    }

    /// Whether an entry's app is running: its bundle path, else its bundle ID.
    static func isRunning(_ entry: DockRowEntry, runningPaths: Set<String>, runningIDs: Set<String>) -> Bool {
        runningPaths.contains(entry.url.standardizedFileURL.path) || entry.bundleID.map(runningIDs.contains) == true
    }

    @MainActor private static var iconCache: [String: NSImage] = [:]

    /// The app's icon as Finder shows it (custom icons included), cached for the process.
    @MainActor static func icon(for entry: DockRowEntry) -> NSImage {
        let path = entry.url.path
        if let cached = iconCache[path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        iconCache[path] = image
        return image
    }
}

/// What the Dock row draws for one app.
struct DockRowItem {
    let name: String
    let icon: NSImage
    let running: Bool
}

/// The small Dock row under the switcher's big row: icons in Dock order, a dot under the
/// running ones, the name over the icon under the pointer. Clicked through `SwitcherView`
/// (its hitTest routes every click), so this view only draws and hit-tests.
final class SwitcherDockRowView: NSView {
    private var items: [DockRowItem] = []
    private var icons: [NSImageView] = []
    private var dots: [NSView] = []
    private let plate = NSView()
    private let caption = NSTextField(labelWithString: "")
    private let rule = NSView()
    /// The Dock's divider: kept apps before it, other open apps after it.
    private let divider = NSView()
    private var dividerIndex: Int?
    private(set) var hovered: Int?
    var scale: CGFloat = 1 { didSet { if scale != oldValue { needsLayout = true } } }

    private var iconSide: CGFloat { round(34 * scale) }
    private var gap: CGFloat { round(10 * scale) }
    private var captionHeight: CGFloat { round(20 * scale) }
    private var dotBand: CGFloat { round(9 * scale) }

    /// Height of the row: a hairline and the caption band above the icons, the dot band below.
    static func height(scale: CGFloat) -> CGFloat { round(20 * scale) + round(34 * scale) + round(9 * scale) + 1 }

    /// Width the row wants at full icon size; it shrinks the icons to fit a narrower panel.
    var preferredWidth: CGFloat {
        guard !items.isEmpty else { return 0 }
        return CGFloat(items.count) * iconSide + CGFloat(items.count - 1) * gap + (hasDivider ? gap * 2 : 0)
    }

    private var hasDivider: Bool { dividerIndex.map { $0 > 0 && $0 < items.count } ?? false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        plate.wantsLayer = true
        plate.layer?.cornerCurve = .continuous
        plate.isHidden = true
        addSubview(plate)
        rule.wantsLayer = true
        addSubview(rule)
        divider.wantsLayer = true
        divider.isHidden = true
        addSubview(divider)
        caption.font = .systemFont(ofSize: 11, weight: .medium)
        caption.textColor = .secondaryLabelColor
        caption.alignment = .center
        caption.lineBreakMode = .byTruncatingTail
        caption.isHidden = true
        addSubview(caption)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Dock"))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    func update(items new: [DockRowItem], dividerAt newDivider: Int? = nil) {
        let sameShape = new.count == items.count && newDivider == dividerIndex
            && zip(new, items).allSatisfy { $0.name == $1.name && $0.running == $1.running && $0.icon === $1.icon }
        guard !sameShape else { return }
        items = new
        dividerIndex = newDivider
        while icons.count < items.count {
            let v = NSImageView()
            v.imageScaling = .scaleProportionallyUpOrDown
            v.setAccessibilityElement(true)
            v.setAccessibilityRole(.button)
            addSubview(v)
            icons.append(v)
            let d = NSView()
            d.wantsLayer = true
            addSubview(d)
            dots.append(d)
        }
        for (i, v) in icons.enumerated() {
            let on = i < items.count
            v.isHidden = !on
            dots[i].isHidden = !on || !items[i].running
            if on {
                v.image = items[i].icon
                v.setAccessibilityLabel(items[i].name)
            }
        }
        hovered = nil
        needsLayout = true
    }

    /// Icon size and gap that fit `width`: full size when it fits, else shrunk evenly.
    private func fitted() -> (side: CGFloat, gap: CGFloat) {
        let n = CGFloat(items.count)
        guard n > 0, preferredWidth > bounds.width else { return (iconSide, gap) }
        let k = bounds.width / preferredWidth
        return (floor(iconSide * k), floor(gap * k))
    }

    private func iconFrame(_ i: Int) -> NSRect {
        let (side, g) = fitted()
        let extra = hasDivider ? g * 2 : 0
        let total = CGFloat(items.count) * side + CGFloat(max(0, items.count - 1)) * g + extra
        let x0 = round((bounds.width - total) / 2)
        let y = dotBand + round((iconSide - side) / 2)
        let shift = hasDivider && i >= dividerIndex! ? extra : 0
        return NSRect(x: x0 + CGFloat(i) * (side + g) + shift, y: y, width: side, height: side)
    }

    /// The icons' span, for the hairline above them.
    private var iconsSpan: ClosedRange<CGFloat> {
        guard !items.isEmpty else { return 0...0 }
        return iconFrame(0).minX...iconFrame(items.count - 1).maxX
    }

    override func layout() {
        super.layout()
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let base = dark ? NSColor.white : NSColor.black
        let span = iconsSpan
        rule.frame = NSRect(x: span.lowerBound, y: bounds.height - 1, width: span.upperBound - span.lowerBound, height: 1)
        rule.layer?.backgroundColor = base.withAlphaComponent(dark ? 0.10 : 0.08).cgColor
        divider.isHidden = !hasDivider
        if hasDivider, let d = dividerIndex {
            let left = iconFrame(d - 1).maxX, right = iconFrame(d).minX
            divider.frame = NSRect(x: round((left + right) / 2), y: dotBand + round(iconSide * 0.15), width: 1, height: round(iconSide * 0.7))
            divider.layer?.backgroundColor = base.withAlphaComponent(dark ? 0.22 : 0.18).cgColor
        }
        let dotSide = max(3, round(4 * scale))
        for i in items.indices {
            let f = iconFrame(i)
            icons[i].frame = f
            dots[i].frame = NSRect(x: round(f.midX - dotSide / 2), y: round((dotBand - dotSide) / 2), width: dotSide, height: dotSide)
            dots[i].layer?.cornerRadius = dotSide / 2
            dots[i].layer?.backgroundColor = NSColor.secondaryLabelColor.cgColor
        }
        plate.layer?.backgroundColor = base.withAlphaComponent(dark ? 0.14 : 0.10).cgColor
        placeHover()
    }

    /// The app under a window point, if any (the icon plus half the gap on each side).
    func index(atWindowPoint point: NSPoint) -> Int? {
        guard !isHidden else { return nil }
        let p = convert(point, from: nil)
        guard bounds.contains(p) else { return nil }
        let half = fitted().gap / 2 + 1
        return items.indices.first { iconFrame($0).insetBy(dx: -half, dy: -dotBand).contains(p) }
    }

    /// Window point at the centre of an icon (demo mode).
    func windowPoint(of index: Int) -> NSPoint? {
        guard items.indices.contains(index) else { return nil }
        let f = iconFrame(index)
        return convert(NSPoint(x: f.midX, y: f.midY), to: nil)
    }

    func hover(atWindowPoint point: NSPoint?) {
        let i = point.flatMap { index(atWindowPoint: $0) }
        guard i != hovered else { return }
        hovered = i
        placeHover()
    }

    private func placeHover() {
        guard let i = hovered, items.indices.contains(i) else {
            plate.isHidden = true
            caption.isHidden = true
            return
        }
        let f = iconFrame(i)
        let pad = round(4 * scale)
        plate.frame = f.insetBy(dx: -pad, dy: -pad)
        plate.layer?.cornerRadius = round(8 * scale)
        plate.isHidden = false
        caption.stringValue = items[i].name
        let w = min(bounds.width, ceil(caption.intrinsicContentSize.width) + 8)
        let x = min(max(0, round(f.midX - w / 2)), bounds.width - w)
        let h = ceil(caption.intrinsicContentSize.height)
        caption.frame = NSRect(x: x, y: f.maxY + pad + 1, width: w, height: h)
        caption.isHidden = false
    }
}
