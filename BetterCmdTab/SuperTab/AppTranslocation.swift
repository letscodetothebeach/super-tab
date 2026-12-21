import AppKit
import Foundation

/// Gatekeeper Path Randomization (App Translocation): an app opened from a
/// quarantined place (a download) runs from a read-only random mount, so it
/// cannot update itself and every launch moves it again. Super Tab asks to be
/// moved to Applications first. This lived in the BetterUpdater package, which
/// Sparkle replaced; the move here is a plain copy of the original bundle.
enum AppTranslocation {
    /// Call once at launch. Returns false while the app is being moved or quits;
    /// the caller then skips the rest of its setup.
    @MainActor
    @discardableResult
    static func guardLaunchLocation() -> Bool {
        guard isTranslocated() else { return true }
        Task { @MainActor in resolve() }
        return false
    }

    static func isTranslocated() -> Bool {
        let url = Bundle.main.bundleURL
        if let fn = symbol("SecTranslocateIsTranslocatedURL", as: IsTranslocatedFn.self) {
            var result: DarwinBoolean = false
            if fn(url as CFURL, &result, nil).boolValue { return result.boolValue }
        }
        return url.path.contains("/AppTranslocation/")
    }

    @MainActor
    private static func resolve() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Move Super Tab to Applications")
        alert.informativeText = String(localized: "Super Tab is running from a temporary place and cannot update itself from here. Move it to your Applications folder to go on.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "Move to Applications"))
        alert.addButton(withTitle: String(localized: "Quit"))
        guard alert.runModal() == .alertFirstButtonReturn else { NSApp.terminate(nil); return }

        let target = URL(fileURLWithPath: "/Applications").appendingPathComponent(Bundle.main.bundleURL.lastPathComponent)
        do {
            // An installed copy is opened as it is, never overwritten with a possibly older one.
            if !FileManager.default.fileExists(atPath: target.path) {
                guard let original = originalLocation() else { throw CocoaError(.fileNoSuchFile) }
                try FileManager.default.copyItem(at: original, to: target)
                let xattr = Process()
                xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                xattr.arguments = ["-dr", "com.apple.quarantine", target.path]
                try xattr.run()
                xattr.waitUntilExit()
            }
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            open.arguments = ["-n", target.path]
            try open.run()
        } catch {
            let failure = NSAlert()
            failure.messageText = String(localized: "Could Not Move Super Tab")
            failure.informativeText = String(localized: "Drag Super Tab to your Applications folder, then open it again.")
                + "\n\n" + error.localizedDescription
            failure.alertStyle = .critical
            failure.addButton(withTitle: String(localized: "Quit"))
            failure.runModal()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
    }

    private static func originalLocation() -> URL? {
        guard let fn = symbol("SecTranslocateCreateOriginalPathForURL", as: CreateOriginalPathFn.self) else { return nil }
        return fn(Bundle.main.bundleURL as CFURL, nil)?.takeRetainedValue() as URL?
    }

    // The private but stable Security symbols (Sparkle uses them too), looked up at run time.
    private typealias IsTranslocatedFn = @convention(c) (CFURL, UnsafeMutablePointer<DarwinBoolean>, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> DarwinBoolean
    private typealias CreateOriginalPathFn = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: type)
    }
}
