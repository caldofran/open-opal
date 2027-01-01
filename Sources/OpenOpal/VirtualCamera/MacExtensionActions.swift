import AppKit
import OSLog
import SystemExtensions

private let log = Logger(subsystem: "com.openopal", category: "sysext")

// Only the app target can submit to macOS or reopen the host.
extension MacExtensionSystem {
    init() {
        self.init(app: .main, submitRequest: { OSSystemExtensionManager.shared.submitRequest($0) },
                  reopenHost: Self.reopenApp)
    }

    private static func reopenApp(argument: String) {
        log.notice("starting the app again so it can see the replaced camera extension")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\" --args \"$1\"",
                          Bundle.main.bundleURL.path, argument]
        guard (try? task.run()) != nil else { return }
        NSApplication.shared.terminate(nil)
    }
}

extension ExtensionInstaller {
    /// What the app can actually see, from inside its own process. macOS reports
    /// several very different failures as the same misleading "Extension not
    /// found in App bundle" — including "your app isn't in /Applications" — so
    /// guessing from the outside is hopeless. Ask the app directly.
    func diagnose() {
        var out: [String] = []
        let bundle = Bundle.main
        let path = bundle.bundleURL.path

        out.append("app path: \(path)")
        out.append("in /Applications: \(path.hasPrefix("/Applications/") ? "yes" : "NO — macOS refuses system extensions for apps outside /Applications")")
        out.append("app id: \(bundle.bundleIdentifier ?? "nil")")

        let sysexts = bundle.bundleURL.appendingPathComponent("Contents/Library/SystemExtensions")
        let items = (try? FileManager.default.contentsOfDirectory(
            at: sysexts, includingPropertiesForKeys: nil)) ?? []
        if items.isEmpty {
            out.append("extensions found: NONE at Contents/Library/SystemExtensions")
        }
        for item in items {
            guard let ext = Bundle(url: item) else {
                out.append("\(item.lastPathComponent): not a loadable bundle")
                continue
            }
            let id = ext.bundleIdentifier ?? "nil"
            let pkg = ext.infoDictionary?["CFBundlePackageType"] as? String ?? "nil"
            out.append("extension: \(id)")
            out.append("  package type: \(pkg)\(pkg == "SYSX" ? "" : "  ← must be SYSX")")
            let requestedID = MacExtensionSystem.extensionID(for: bundle) ?? "unavailable (missing app bundle identifier)"
            out.append("  matches requested id: \(id == requestedID ? "yes" : "NO (want \(requestedID))")")
            let exec = ext.executableURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            out.append("  executable present: \(exec ? "yes" : "NO")")
        }

        // Other copies of this app confuse the daemon: it resolves the bundle ID
        // through LaunchServices, and if it lands on a stale build outside
        // /Applications it refuses — then blames the bundle.
        out.append("translocated: \(path.contains("/AppTranslocation/") ? "YES — move the app to /Applications and relaunch" : "no")")

        diagnostics = out
        for line in out { log.info("\(line, privacy: .public)") }
    }
}
