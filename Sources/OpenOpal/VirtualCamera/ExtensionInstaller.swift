import AppKit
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
        case removing
        case needsApproval
        case installed
        case failed(String)

        // Preserve independent CMIO discovery if a properties lookup stalls.
        var canPollFeeder: Bool {
            switch self {
            case .unknown, .checking, .installed, .failed: return true
            case .outdated, .installing, .removing, .needsApproval, .restartRequired, .reopenRequired: return false
            }
        }

        var decision: PermissionCoordinator.Decision {
            switch self {
            case .installed: return .authorized
            case .installing, .removing, .needsApproval, .checking: return .pending
            case .restartRequired, .reopenRequired, .failed: return .unavailable
            case .unknown: return .undetermined
            case .outdated: return .updateAvailable
            }
        }
    }

    /// Only the first conclusive lookup can trigger the existing launch
    /// update. Later panel and foreground checks are strictly observational.
    struct LaunchCheck {
        private var pendingLaunch: Bool

        init(afterReplacement: Bool = false) {
            pendingLaunch = !afterReplacement
        }

        mutating func endLaunch() { pendingLaunch = false }

        mutating func inspect(bundled: (String, String)?, enabled: [(String, String)],
                              pending: Bool) -> (status: Status, replace: Bool) {
            defer { pendingLaunch = false }
            if pending { return (.needsApproval, false) }
            guard !enabled.isEmpty else { return (.unknown, false) }
            guard let bundled else { return (.failed("Missing extension version."), false) }
            if enabled.contains(where: { $0 == bundled }) { return (.installed, false) }
            return (.outdated, pendingLaunch)
        }
    }

    private static let replacementFlag = "--openopal-after-replacement"
    private var launchCheck = LaunchCheck(
        afterReplacement: ProcessInfo.processInfo.arguments.contains(ExtensionInstaller.replacementFlag))
    private(set) var status: Status = .unknown

    private var lookup: OSSystemExtensionRequest?
    private var operation: OSSystemExtensionRequest?
    private var lookupID: ObjectIdentifier? { lookup.map(ObjectIdentifier.init) }
    private var operationID: ObjectIdentifier? { operation.map(ObjectIdentifier.init) }
    private var completion: (@MainActor () -> Void)?
    private var isReplacing = false
    private var isRemoving = false
    var onUnavailable: (() -> Void)?
    var onUpdateNeeded: (() -> Void)?
    var wantsActivation: () -> Bool = { false }

    var decision: PermissionCoordinator.Decision {
        if status == .unknown && !isIncludedInApp { return .unavailable }
        return status.decision
    }

    /// Start the app again, as a fresh process.
    ///
    /// A process that was running while the extension was replaced never sees
    /// the new camera: CoreMediaIO keeps the old, dead one in its device list.
    /// A fresh process sees the new one at once, so the picture would
    /// otherwise stay off in other apps until the user quit and reopened.
    func relaunchIfReplaced() {
        guard isReplacing, status == .installed else { return }
        isReplacing = false
        log.notice("starting the app again so it can see the replaced camera extension")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\" --args \"$1\"",
                          Bundle.main.bundleURL.path, Self.replacementFlag]
        guard (try? task.run()) != nil else { return }
        NSApplication.shared.terminate(nil)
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
        guard let extensionID = Self.extensionID, decision.canRequest, operation == nil else {
            finished()
            return
        }
        lookup = nil
        completion = finished
        let replacing = status == .outdated
        status = .installing
        onUnavailable?()
        let request = OSSystemExtensionRequest.activationRequest(
            forExtensionWithIdentifier: extensionID, queue: .main)
        operation = request
        request.delegate = self
        if replacing {
            // Let the old feeder drain before asking macOS to replace it.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                guard self.operation === request else { return }
                guard self.wantsActivation() else {
                    self.finish(.outdated)
                    return
                }
                self.isReplacing = true
                OSSystemExtensionManager.shared.submitRequest(request)
            }
        } else {
            OSSystemExtensionManager.shared.submitRequest(request)
        }
    }

    /// Keep the existing explicit removal entry point separate from updates.
    func uninstall() {
        guard let extensionID = Self.extensionID, operation == nil else { return }
        lookup = nil
        launchCheck.endLaunch()
        isRemoving = true
        status = .removing
        onUnavailable?()
        let request = OSSystemExtensionRequest.deactivationRequest(
            forExtensionWithIdentifier: extensionID, queue: .main)
        operation = request
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    /// A new lookup supersedes an unanswered one. Only the launch check
    /// can originate a replacement, and only through the coordinator.
    func refresh() {
        guard let extensionID = Self.extensionID, isIncludedInApp,
              !isRemoving, status != .restartRequired, status != .reopenRequired else { return }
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
        let replaced = operation != nil && isReplacing && result == .installed
        let removed = status == .installed && result == .unknown
        isRemoving = false
        operation = nil
        lookup = nil
        status = result
        if removed || !result.canPollFeeder { onUnavailable?() }
        let finished = completion
        completion = nil
        finished?()
        // An abandoned intent or manual pause suppresses automatic relaunch.
        if replaced { status = .reopenRequired }
        isReplacing = false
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

// All requests use the main queue. Check identity before every state
// change, including approval notifications that arrive after completion.
extension ExtensionInstaller: OSSystemExtensionRequestDelegate {
    nonisolated func request(_ request: OSSystemExtensionRequest,
                             actionForReplacingExtension existing: OSSystemExtensionProperties,
                             withExtension ext: OSSystemExtensionProperties)
        -> OSSystemExtensionRequest.ReplacementAction {
        let id = ObjectIdentifier(request)
        return MainActor.assumeIsolated {
            guard operationID == id, wantsActivation() else { return .cancel }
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
            let check = launchCheck.inspect(bundled: bundledVersion, enabled: enabled, pending: pending)
            if operation != nil && check.status != .installed {
                if check.status == .needsApproval { status = .needsApproval }
                return
            }
            finish(check.status)
            if check.replace { onUpdateNeeded?() }
        }
    }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        let id = ObjectIdentifier(request)
        MainActor.assumeIsolated {
            guard operationID == id else { return }
            status = .needsApproval
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             didFinishWithResult result: OSSystemExtensionRequest.Result) {
        let id = ObjectIdentifier(request)
        MainActor.assumeIsolated {
            guard operationID == id else { return }
            if result == .willCompleteAfterReboot {
                finish(.restartRequired)
            } else {
                finish(isRemoving ? .unknown : .installed)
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
            guard operationID == id || lookupID == id else { return }
            if lookupID == id && operation != nil {
                lookup = nil
                return
            }
            if lookupID == id { launchCheck.endLaunch() }
            log.error("sysext failed [\(ns.domain, privacy: .public) code=\(ns.code) — \(meaning, privacy: .public)]: \(error.localizedDescription, privacy: .public)")
            self.diagnose()
            self.diagnostics.insert("error \(ns.code): \(meaning)", at: 0)
            finish(.failed(error.localizedDescription))
        }
    }
}
