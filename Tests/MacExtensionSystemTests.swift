import Foundation
import SystemExtensions

final class Properties: OSSystemExtensionProperties {
    private let version: String
    private let build: String
    private let enabled: Bool
    private let pending: Bool
    private let uninstalling: Bool

    init(_ build: String, version: String = "1", enabled: Bool = true,
         pending: Bool = false, uninstalling: Bool = false) {
        self.version = version
        self.build = build
        self.enabled = enabled
        self.pending = pending
        self.uninstalling = uninstalling
    }

    override var bundleShortVersion: String { version }
    override var bundleVersion: String { build }
    override var isEnabled: Bool { enabled }
    override var isUninstalling: Bool { uninstalling }
    override var isAwaitingUserApproval: Bool { pending }
}

enum Reply {
    case properties([Properties])
    case approval, completed, reboot
    case failure(String)
}

@MainActor
extension OSSystemExtensionRequest {
    func send(_ reply: Reply) {
        guard let delegate else { preconditionFailure("Missing extension delegate") }
        switch reply {
        case .properties(let properties): delegate.request?(self, foundProperties: properties)
        case .approval: delegate.requestNeedsUserApproval(self)
        case .completed: delegate.request(self, didFinishWithResult: .completed)
        case .reboot: delegate.request(self, didFinishWithResult: .willCompleteAfterReboot)
        case .failure(let message):
            let error = NSError(domain: OSSystemExtensionErrorDomain, code: 9,
                                userInfo: [NSLocalizedDescriptionKey: message])
            delegate.request(self, didFailWithError: error)
        }
    }

    func replace() -> Bool {
        delegate!.request(self, actionForReplacingExtension: Properties("1"),
                          withExtension: Properties("2")) == .replace
    }
}

// Never inspect the installed app or log local paths for a synthetic failure.
extension ExtensionInstaller {
    func diagnose() { diagnostics = ["synthetic"] }
}

@MainActor
enum MacExtensionSystemTests {
    static func bundle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Offline.app")
        let contents = app.appendingPathComponent("Contents")
        let ext = contents.appendingPathComponent("Library/SystemExtensions/test.offline.camera.systemextension/Contents")
        let binary = ext.appendingPathComponent("MacOS/Stub")
        try FileManager.default.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        func writeInfo(_ info: [String: String], to directory: URL) throws {
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: directory.appendingPathComponent("Info.plist"))
        }
        try writeInfo(["CFBundleIdentifier": "test.offline", "CFBundlePackageType": "APPL"], to: contents)
        try writeInfo(["CFBundleIdentifier": "test.offline.camera", "CFBundlePackageType": "SYSX",
                       "CFBundleExecutable": "Stub", "CFBundleShortVersionString": "1",
                       "CFBundleVersion": "2"], to: ext)
        try Data().write(to: binary) // Empty marker only. No executable code or signing.
        var requests: [OSSystemExtensionRequest] = []
        let system = MacExtensionSystem(app: Bundle(url: app)!, submitRequest: { requests.append($0) },
                                        reopenHost: { _ in preconditionFailure("Unexpected reopen") })
        let installer = ExtensionInstaller(system: system, arguments: [])
        precondition(installer.isIncludedInApp)
        installer.refresh()
        precondition(requests.count == 1 && requests[0].identifier == "test.offline.camera")
        requests[0].send(.properties([Properties("2")]))
        precondition(installer.status == .installed)
        let retry = ExtensionInstaller(system: system, arguments: [])
        retry.refresh()
        let lookup = requests.last!
        let unrelated = NSError(domain: "test.offline", code: 13,
                                userInfo: [NSLocalizedDescriptionKey: "Synthetic metadata failure"])
        lookup.delegate!.request(lookup, didFailWithError: unrelated)
        precondition(retry.status == .failed("Synthetic metadata failure"))
        precondition(retry.diagnostics.first == "error 13")
        retry.refresh()
        let next = requests.last!
        next.delegate!.request(next, didFailWithError: NSError(domain: OSSystemExtensionErrorDomain, code: 13))
        precondition(retry.diagnostics.first == "error 13: authorizationRequired")

        try FileManager.default.removeItem(at: binary)
        precondition(!installer.isIncludedInApp)
        installer.refresh()
        precondition(requests.count == 3)
    }
}
