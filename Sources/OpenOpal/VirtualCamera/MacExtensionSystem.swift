import AppKit
import OSLog
import SystemExtensions

private let log = Logger(subsystem: "com.openopal", category: "sysext")

@MainActor
struct MacExtensionSystem: ExtensionSystem {
    static var extensionID: String? {
        guard let appID = Bundle.main.bundleIdentifier, !appID.isEmpty else { return nil }
        return appID + ".camera"
    }

    var isIncludedInApp: Bool {
        guard let extensionID = Self.extensionID else { return false }
        let extensionURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/SystemExtensions")
            .appendingPathComponent("\(extensionID).systemextension")
        guard let bundle = Bundle(url: extensionURL), bundle.bundleIdentifier == extensionID,
              let executableURL = bundle.executableURL else { return false }
        return FileManager.default.fileExists(atPath: executableURL.path)
    }

    func makeRequest(_ kind: ExtensionRequestKind) -> (any ExtensionRequest)? {
        guard let id = Self.extensionID else { return nil }
        switch kind {
        case .lookup:
            return OSSystemExtensionRequest.propertiesRequest(forExtensionWithIdentifier: id, queue: .main)
        case .activate:
            return OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: id, queue: .main)
        case .remove:
            return OSSystemExtensionRequest.deactivationRequest(forExtensionWithIdentifier: id, queue: .main)
        }
    }

    func afterFeederDrain(_ submit: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .seconds(1))
            submit()
        }
    }

    func reopen(argument: String) {
        log.notice("starting the app again so it can see the replaced camera extension")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\" --args \"$1\"",
                          Bundle.main.bundleURL.path, argument]
        guard (try? task.run()) != nil else { return }
        NSApplication.shared.terminate(nil)
    }

    /// Version and build of the extension inside this app.
    var bundledVersion: (String, String)? {
        guard let extensionID = Self.extensionID,
              let info = Bundle(url: Bundle.main.bundleURL
                .appendingPathComponent("Contents/Library/SystemExtensions")
                .appendingPathComponent("\(extensionID).systemextension"))?.infoDictionary,
              let short = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String else { return nil }
        return (short, build)
    }
}

extension OSSystemExtensionRequest: ExtensionRequest {
    @MainActor
    func submit(to installer: ExtensionInstaller) {
        delegate = installer
        OSSystemExtensionManager.shared.submitRequest(self)
    }
}

// SystemExtensions delivers all requests on the main queue.
extension ExtensionInstaller: OSSystemExtensionRequestDelegate {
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
            let requestedID = MacExtensionSystem.extensionID ?? "unavailable (missing app bundle identifier)"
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

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             actionForReplacingExtension existing: OSSystemExtensionProperties,
                             withExtension ext: OSSystemExtensionProperties)
        -> OSSystemExtensionRequest.ReplacementAction {
        let id = ObjectIdentifier(request)
        return MainActor.assumeIsolated { allowReplacement(from: id) ? .replace : .cancel }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             foundProperties properties: [OSSystemExtensionProperties]) {
        let id = ObjectIdentifier(request)
        let current = properties.filter { !$0.isUninstalling }
        let pending = current.contains(where: { $0.isAwaitingUserApproval })
        let enabled = current.filter { $0.isEnabled }.map { ($0.bundleShortVersion, $0.bundleVersion) }
        MainActor.assumeIsolated {
            receive(.properties(enabled: enabled, pending: pending), from: id)
        }
    }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        let id = ObjectIdentifier(request)
        MainActor.assumeIsolated { receive(.approval, from: id) }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             didFinishWithResult result: OSSystemExtensionRequest.Result) {
        let id = ObjectIdentifier(request)
        MainActor.assumeIsolated {
            receive(result == .willCompleteAfterReboot ? .reboot : .completed, from: id)
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             didFailWithError error: Error) {
        let ns = error as NSError
        // The localized string is unreliable — macOS reports several distinct
        // failures as "Extension not found in App bundle". The numeric code is
        // the truth.
        let meaning: String
        switch ns.code {
        case 1:  meaning = "unknown"
        case 2:  meaning = "missingEntitlement"
        case 3:  meaning = "unsupportedParentBundleLocation — app must be in /Applications"
        case 4:  meaning = "extensionNotFound"
        case 5:  meaning = "extensionMissingIdentifier"
        case 6:  meaning = "duplicateExtensionIdentifier"
        case 7:  meaning = "unknownExtensionCategory"
        case 8:  meaning = "codeSignatureInvalid"
        case 9:  meaning = "validationFailed"
        case 10: meaning = "forbiddenBySystemPolicy"
        case 11: meaning = "requestCanceled"
        case 12: meaning = "requestSuperseded"
        case 13: meaning = "authorizationRequired"
        default: meaning = "code \(ns.code)"
        }

        let id = ObjectIdentifier(request)
        MainActor.assumeIsolated {
            receive(.failure(error.localizedDescription) {
                self.diagnose()
                self.diagnostics.insert("error \(ns.code): \(meaning)", at: 0)
            }, from: id)
        }
    }
}
