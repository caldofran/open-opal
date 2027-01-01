import Foundation
import Observation
import OSLog
import SystemExtensions

private let log = Logger(subsystem: "com.openopal", category: "sysext")

/// Drives the OS's system-extension activation flow for the virtual camera.
///
/// Installation is a system affair: the user approves it once in System
/// Settings, macOS copies the extension out of our bundle, and from then on the
/// system owns its lifecycle — it runs even when this app doesn't.
@Observable
@MainActor
final class ExtensionInstaller: NSObject, PermissionProvider {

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

    enum Status: Equatable {
        case unknown
        case checking
        case outdated
        case restartRequired
        case reopenRequired
        case installing
        case needsApproval
        case installed
        case failed(String)

        var decision: PermissionCoordinator.Decision {
            switch self {
            case .installed: return .authorized
            case .installing, .needsApproval, .checking: return .pending
            case .restartRequired, .reopenRequired, .failed: return .unavailable
            case .unknown, .outdated: return .undetermined
            }
        }
    }

    private(set) var status: Status = .unknown

    private var lookup: OSSystemExtensionRequest?
    private var activation: OSSystemExtensionRequest?
    private var lookupID: ObjectIdentifier? { lookup.map(ObjectIdentifier.init) }
    private var activationID: ObjectIdentifier? { activation.map(ObjectIdentifier.init) }
    private var completion: (@MainActor () -> Void)?
    private var isReplacing = false
    var onUnavailable: (() -> Void)?

    var decision: PermissionCoordinator.Decision {
        if status == .unknown && !isIncludedInApp { return .unavailable }
        return status.decision
    }

    /// What the app can actually see, from inside its own process. macOS reports
    /// several very different failures as the same misleading "Extension not
    /// found in App bundle" — including "your app isn't in /Applications" — so
    /// guessing from the outside is hopeless. Ask the app directly.
    private(set) var diagnostics: [String] = []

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
            let requestedID = Self.extensionID ?? "unavailable (missing app bundle identifier)"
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

    func request(_ finished: @escaping @MainActor () -> Void) {
        guard let extensionID = Self.extensionID, decision == .undetermined, activation == nil else {
            finished()
            return
        }
        lookup = nil
        completion = finished
        isReplacing = status == .outdated
        status = .installing
        onUnavailable?()
        let request = OSSystemExtensionRequest.activationRequest(
            forExtensionWithIdentifier: extensionID, queue: .main)
        activation = request
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    /// A properties lookup never submits an activation. A new lookup replaces
    /// any unanswered one, so returning from Settings can recover a lost reply.
    func refresh() {
        guard let extensionID = Self.extensionID, isIncludedInApp,
              status != .restartRequired, status != .reopenRequired else { return }
        switch status {
        case .unknown, .outdated, .failed: status = .checking
        default: break
        }
        let request = OSSystemExtensionRequest.propertiesRequest(
            forExtensionWithIdentifier: extensionID, queue: .main)
        lookup = request
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    private func finish(_ result: Status) {
        activation = nil
        lookup = nil
        status = result
        if status != .installed { onUnavailable?() }
        let finished = completion
        completion = nil
        finished?()
    }

    /// Version and build of the extension inside this app.
    private var bundledVersion: (short: String, build: String)? {
        guard let extensionID = Self.extensionID,
              let info = Bundle(url: Bundle.main.bundleURL
                .appendingPathComponent("Contents/Library/SystemExtensions")
                .appendingPathComponent("\(extensionID).systemextension"))?.infoDictionary,
              let short = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String else { return nil }
        return (short, build)
    }
}

// Both request kinds use the main queue. Check identity before every state
// change, including approval notifications that arrive after completion.
extension ExtensionInstaller: OSSystemExtensionRequestDelegate {
    nonisolated func request(_ request: OSSystemExtensionRequest,
                             actionForReplacingExtension existing: OSSystemExtensionProperties,
                             withExtension ext: OSSystemExtensionProperties)
        -> OSSystemExtensionRequest.ReplacementAction {
        let id = ObjectIdentifier(request)
        return MainActor.assumeIsolated {
            guard activationID == id else { return .cancel }
            isReplacing = true
            return .replace
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             foundProperties properties: [OSSystemExtensionProperties]) {
        let id = ObjectIdentifier(request)
        let current = properties.filter { !$0.isUninstalling }
        let pending = current.contains(where: { $0.isAwaitingUserApproval })
        let enabled = current.filter { $0.isEnabled }.map { ($0.bundleShortVersion, $0.bundleVersion) }
        MainActor.assumeIsolated {
            guard lookupID == id else { return }
            lookup = nil
            if pending {
                status = .needsApproval
                onUnavailable?()
            } else if let bundled = bundledVersion, enabled.contains(where: { $0 == bundled }) {
                finish(activation != nil && isReplacing ? .reopenRequired : .installed)
            } else if activation == nil {
                finish(enabled.isEmpty ? .unknown : .outdated)
            }
        }
    }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        let id = ObjectIdentifier(request)
        MainActor.assumeIsolated {
            guard activationID == id else { return }
            status = .needsApproval
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             didFinishWithResult result: OSSystemExtensionRequest.Result) {
        let id = ObjectIdentifier(request)
        MainActor.assumeIsolated {
            guard activationID == id else { return }
            if result == .willCompleteAfterReboot {
                finish(.restartRequired)
            } else {
                finish(isReplacing ? .reopenRequired : .installed)
            }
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
            guard activationID == id || lookupID == id else { return }
            if lookupID == id && activation != nil {
                lookup = nil
                return
            }
            log.error("sysext failed [\(ns.domain, privacy: .public) code=\(ns.code) — \(meaning, privacy: .public)]: \(error.localizedDescription, privacy: .public)")
            self.diagnose()
            self.diagnostics.insert("error \(ns.code): \(meaning)", at: 0)
            finish(.failed(error.localizedDescription))
        }
    }
}
