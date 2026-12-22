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
    /// The processes that run the app at `path`: its own bundle, or a stand-in whose
    /// own app (SuperTabAppIdentity) is that bundle, as the Firefox runtime of a
    /// firefoxpwa PWA. Pure.
    nonisolated static func pids(forAppAt path: String,
                                 running: [(pid: pid_t, bundlePath: String?, ownPath: String?)]) -> Set<pid_t> {
        Set(running.filter { $0.bundlePath == path || $0.ownPath == path }.map(\.pid))
    }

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
}

/// The small Dock row under the switcher's big row: just the icons, in Dock order, dimmed
/// so they stay quiet, full brightness and a faint plate on the one under the pointer
/// (R09: no names, no running dots; R10: dimmed like Super Space's stack bar). Never wider than the panel the
/// big row asks for: when the Dock has more apps than fit, the row scrolls sideways
/// (two-finger scroll over it) and fades the edge that hides more. Clicked through
/// `SwitcherView` (its hitTest routes every click), so this view only draws and hit-tests.
final class SwitcherDockRowView: NSView {
    private var items: [DockRowItem] = []
    private var icons: [NSImageView] = []
    /// Clips the icons to the row; scrolled by `offset`.
    private let strip = NSView()
    private let fade = CAGradientLayer()
    private let plate = NSView()
    private(set) var hovered: Int?
    /// The pointer is somewhere over the row.
    private var rowHovered = false

    /// Icon brightness, as Super Space's stack bar: dim at rest, a little brighter while the
    /// pointer is on the row, full on the icon under it (R10).
    static func iconAlpha(isHovered: Bool, rowHovered: Bool) -> CGFloat {
        if isHovered { return 1.0 }
        return rowHovered ? 0.68 : 0.50
    }
    private var offset: CGFloat = 0
    var scale: CGFloat = 1 { didSet { if scale != oldValue { needsLayout = true } } }

    static func iconSide(scale: CGFloat) -> CGFloat { round(24 * scale) }
    /// The row's height: the icons and a thin margin for the hover plate.
    static func rowHeight(scale: CGFloat) -> CGFloat { iconSide(scale: scale) + round(4 * scale) }

    private var iconSide: CGFloat { Self.iconSide(scale: scale) }
    private var gap: CGFloat { round(8 * scale) }
    private var inset: CGFloat { round(2 * scale) }
    private var contentWidth: CGFloat {
        items.isEmpty ? 0 : CGFloat(items.count) * iconSide + CGFloat(items.count - 1) * gap
    }
    private var maxOffset: CGFloat { max(0, contentWidth - strip.bounds.width) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        strip.wantsLayer = true
        strip.layer?.masksToBounds = true
        addSubview(strip)
        plate.wantsLayer = true
        plate.layer?.cornerCurve = .continuous
        plate.isHidden = true
        strip.addSubview(plate)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Dock"))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    func update(items new: [DockRowItem]) {
        let same = new.count == items.count
            && zip(new, items).allSatisfy { $0.name == $1.name && $0.icon === $1.icon }
        guard !same else { return }
        items = new
        while icons.count < items.count {
            let v = NSImageView()
            v.imageScaling = .scaleProportionallyUpOrDown
            v.setAccessibilityElement(true)
            v.setAccessibilityRole(.button)
            strip.addSubview(v)
            icons.append(v)
        }
        for (i, v) in icons.enumerated() {
            let on = i < items.count
            v.isHidden = !on
            v.alphaValue = Self.iconAlpha(isHovered: false, rowHovered: false)
            if on {
                v.image = items[i].icon
                v.setAccessibilityLabel(items[i].name)
            }
        }
        hovered = nil
        rowHovered = false
        offset = 0
        needsLayout = true
    }

    /// Fades each icon to its brightness in 0.14 s, as Super Space does.
    private func applyAlphas(animated: Bool) {
        let apply = {
            for (i, v) in self.icons.enumerated() where i < self.items.count {
                let a = Self.iconAlpha(isHovered: i == self.hovered, rowHovered: self.rowHovered)
                if v.alphaValue != a { (animated ? v.animator() : v).alphaValue = a }
            }
        }
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            apply(); return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            apply()
        }
    }

    /// An icon's frame in the strip: centred when the row fits, else from the left, scrolled.
    private func iconFrame(_ i: Int) -> NSRect {
        let x0 = contentWidth <= strip.bounds.width ? round((strip.bounds.width - contentWidth) / 2) : -offset
        return NSRect(x: x0 + CGFloat(i) * (iconSide + gap), y: inset, width: iconSide, height: iconSide)
    }

    override func layout() {
        super.layout()
        let band = Self.rowHeight(scale: scale)
        strip.frame = NSRect(x: 0, y: 0, width: bounds.width, height: band)
        offset = min(max(0, offset), maxOffset)
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        for i in items.indices { icons[i].frame = iconFrame(i) }
        plate.layer?.backgroundColor = (dark ? NSColor.white : NSColor.black).withAlphaComponent(dark ? 0.14 : 0.10).cgColor
        updateFade()
        placeHover()
    }

    /// Fades the edge that still hides apps, so the row reads as "more this way".
    private func updateFade() {
        guard maxOffset > 0 else { strip.layer?.mask = nil; return }
        let w = max(1, strip.bounds.width)
        let edge = min(0.5, round(24 * scale) / w)
        let left: CGFloat = offset > 0.5 ? 0 : 1
        let right: CGFloat = offset < maxOffset - 0.5 ? 0 : 1
        fade.frame = strip.bounds
        fade.colors = [NSColor.black.withAlphaComponent(left).cgColor, NSColor.black.cgColor,
                       NSColor.black.cgColor, NSColor.black.withAlphaComponent(right).cgColor]
        fade.locations = [0, NSNumber(value: Double(edge)), NSNumber(value: Double(1 - edge)), 1]
        if strip.layer?.mask !== fade { strip.layer?.mask = fade }
    }

    /// Two-finger scroll (either axis) slides an overflowing row. Returns false when it fits.
    @discardableResult
    func scroll(by event: NSEvent) -> Bool {
        guard maxOffset > 0 else { return false }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        var d = abs(dx) >= abs(dy) ? -dx : -dy
        if !event.hasPreciseScrollingDeltas { d *= 12 }
        scroll(byPoints: d)
        return true
    }

    func scroll(byPoints d: CGFloat) {
        let next = min(max(0, offset + d), maxOffset)
        guard next != offset else { return }
        offset = next
        hovered = nil
        applyAlphas(animated: false)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layout()
        CATransaction.commit()
    }

    /// The app under a window point, if any (the icon plus half the gap on each side).
    func index(atWindowPoint point: NSPoint) -> Int? {
        guard !isHidden else { return nil }
        let p = strip.convert(point, from: nil)
        guard strip.bounds.contains(p) else { return nil }
        let half = gap / 2 + 1
        return items.indices.first { iconFrame($0).insetBy(dx: -half, dy: -inset).contains(p) }
    }

    /// Whether a window point is over the row (for scroll routing).
    func contains(windowPoint point: NSPoint) -> Bool {
        !isHidden && strip.bounds.contains(strip.convert(point, from: nil))
    }

    /// Window point at the centre of an icon (demo mode).
    func windowPoint(of index: Int) -> NSPoint? {
        guard items.indices.contains(index) else { return nil }
        let f = iconFrame(index)
        return strip.convert(NSPoint(x: f.midX, y: f.midY), to: nil)
    }

    func hover(atWindowPoint point: NSPoint?) {
        let i = point.flatMap { index(atWindowPoint: $0) }
        let onRow = point.map { contains(windowPoint: $0) } ?? false
        guard i != hovered || onRow != rowHovered else { return }
        hovered = i
        rowHovered = onRow
        placeHover()
        applyAlphas(animated: true)
    }

    private func placeHover() {
        guard let i = hovered, items.indices.contains(i) else { plate.isHidden = true; return }
        let f = iconFrame(i)
        plate.frame = f.insetBy(dx: -inset, dy: -inset)
        plate.layer?.cornerRadius = round(6 * scale)
        plate.isHidden = false
    }
}
