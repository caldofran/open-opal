import Foundation
import SystemExtensions

/// The app submits to macOS. Offline checks capture the same delegate-bound
/// requests in memory, without linking the live actions.
@MainActor
struct MacExtensionSystem: ExtensionSystem {
    let app: Bundle
    let submitRequest: @MainActor (OSSystemExtensionRequest) -> Void
    let reopenHost: @MainActor (String) -> Void

    static func extensionID(for app: Bundle) -> String? {
        guard let appID = app.bundleIdentifier, !appID.isEmpty else { return nil }
        return appID + ".camera"
    }

    private var bundledExtension: Bundle? {
        guard let id = Self.extensionID(for: app) else { return nil }
        let url = app.bundleURL.appendingPathComponent("Contents/Library/SystemExtensions")
            .appendingPathComponent("\(id).systemextension")
        guard let bundle = Bundle(url: url), bundle.bundleIdentifier == id else { return nil }
        return bundle
    }

    var isIncludedInApp: Bool {
        guard let url = bundledExtension?.executableURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    var bundledVersion: (String, String)? {
        guard let info = bundledExtension?.infoDictionary,
              let short = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String else { return nil }
        return (short, build)
    }

    func makeRequest(_ kind: ExtensionRequestKind) -> (any ExtensionRequest)? {
        guard let id = Self.extensionID(for: app) else { return nil }
        return Self.makeRequest(kind, identifier: id, submit: submitRequest)
    }

    func reopen(argument: String) { reopenHost(argument) }

    func afterFeederDrain(_ submit: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .seconds(1))
            submit()
        }
    }

    private final class Request: ExtensionRequest {
        let native: OSSystemExtensionRequest
        let send: @MainActor (OSSystemExtensionRequest) -> Void
        var id: ObjectIdentifier { ObjectIdentifier(native) }

        init(_ native: OSSystemExtensionRequest, send: @escaping @MainActor (OSSystemExtensionRequest) -> Void) {
            self.native = native
            self.send = send
        }

        func submit(to installer: ExtensionInstaller) {
            native.delegate = installer
            send(native)
        }
    }

    static func makeRequest(_ kind: ExtensionRequestKind, identifier: String,
                            submit: @escaping @MainActor (OSSystemExtensionRequest) -> Void) -> any ExtensionRequest {
        let request: OSSystemExtensionRequest = switch kind {
        case .lookup: .propertiesRequest(forExtensionWithIdentifier: identifier, queue: .main)
        case .activate: .activationRequest(forExtensionWithIdentifier: identifier, queue: .main)
        case .remove: .deactivationRequest(forExtensionWithIdentifier: identifier, queue: .main)
        }
        return Request(request, send: submit)
    }
}

// SystemExtensions delivers all requests on the main queue.
extension ExtensionInstaller: OSSystemExtensionRequestDelegate {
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
            switch result {
            case .completed: receive(.completed, from: id)
            case .willCompleteAfterReboot: receive(.reboot, from: id)
            @unknown default: receive(.failure("Unrecognized extension request result."), from: id)
            }
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest,
                             didFailWithError error: Error) {
        let ns = error as NSError
        let id = ObjectIdentifier(request)
        MainActor.assumeIsolated {
            receive(.failure(ns.localizedDescription) {
                self.diagnose()
                self.diagnostics.insert(Self.diagnostic(for: ns), at: 0)
            }, from: id)
        }
    }

    private static func diagnostic(for ns: NSError) -> String {
        // Only SystemExtensions assigns these meanings to the numeric codes.
        guard ns.domain == OSSystemExtensionErrorDomain else { return "error \(ns.code)" }
        let meaning = switch ns.code {
        case 1:  "unknown"
        case 2:  "missingEntitlement"
        case 3:  "unsupportedParentBundleLocation — app must be in /Applications"
        case 4:  "extensionNotFound"
        case 5:  "extensionMissingIdentifier"
        case 6:  "duplicateExtensionIdentifier"
        case 7:  "unknownExtensionCategory"
        case 8:  "codeSignatureInvalid"
        case 9:  "validationFailed"
        case 10: "forbiddenBySystemPolicy"
        case 11: "requestCanceled"
        case 12: "requestSuperseded"
        case 13: "authorizationRequired"
        default: "code \(ns.code)"
        }
        return "error \(ns.code): \(meaning)"
    }
}
