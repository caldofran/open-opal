import Foundation
import Observation

enum ExtensionRequestKind { case lookup, activate, remove }

@MainActor
protocol ExtensionRequest: AnyObject {
    func submit(to installer: ExtensionInstaller)
}

@MainActor
protocol ExtensionSystem {
    var isIncludedInApp: Bool { get }
    var bundledVersion: (String, String)? { get }
    func makeRequest(_ kind: ExtensionRequestKind) -> (any ExtensionRequest)?
    func afterFeederDrain(_ submit: @escaping @MainActor () -> Void)
    func reopen(argument: String)
}

@Observable
@MainActor
final class ExtensionInstaller: NSObject, PermissionProvider {
    private let system: any ExtensionSystem
    var isIncludedInApp: Bool { system.isIncludedInApp }
    var diagnostics: [String] = []

    init(system: any ExtensionSystem, arguments: [String]) {
        self.system = system
        launchCheck = LaunchCheck(afterReplacement: arguments.contains(Self.replacementFlag))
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
    private struct LaunchCheck {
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
    private var launchCheck: LaunchCheck
    private(set) var status: Status = .unknown

    // Initial discovery can proceed without a lookup reply. Once disconnected,
    // a pending or failed recheck cannot make the old sink usable again.
    private(set) var canPollFeeder = true
    func suspendFeeder() {
        guard canPollFeeder else { return }
        canPollFeeder = false
        onUnavailable?()
    }

    private var lookup: (any ExtensionRequest)?
    private var operation: (any ExtensionRequest)?
    private var lookupID: ObjectIdentifier? { lookup.map(ObjectIdentifier.init) }
    private var operationID: ObjectIdentifier? { operation.map(ObjectIdentifier.init) }
    private var completion: (@MainActor () -> Void)?
    private var waitingForDrain = false
    private var isReplacing = false
    private var isRemoving = false
    var onUnavailable: (() -> Void)?
    var onDecisionChanged: (() -> Void)?
    var onUpdateNeeded: (() -> Void)?
    var wantsActivation: () -> Bool = { false }

    var decision: PermissionCoordinator.Decision {
        if status.decision.canRequest && !isIncludedInApp { return .unavailable }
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
        system.reopen(argument: Self.replacementFlag)
    }

    func request(_ finished: @escaping @MainActor () -> Void) {
        guard decision.canRequest, operation == nil, let request = system.makeRequest(.activate) else {
            finished()
            return
        }
        lookup = nil
        completion = finished
        let replacing = status == .outdated
        status = .installing
        operation = request
        suspendFeeder()
        if replacing {
            let target = system.bundledVersion
            waitingForDrain = true
            system.afterFeederDrain { [weak self] in
                guard let self, self.operation === request, self.waitingForDrain else { return }
                self.waitingForDrain = false
                guard self.wantsActivation() else {
                    self.finish(.outdated)
                    return
                }
                guard self.isIncludedInApp, let target, let current = self.system.bundledVersion,
                      current == target else {
                    self.finish(.failed("The bundled extension changed. Check again before updating."))
                    return
                }
                self.isReplacing = true
                request.submit(to: self)
            }
        } else {
            request.submit(to: self)
        }
    }

    func uninstall() {
        guard operation == nil, let request = system.makeRequest(.remove) else { return }
        lookup = nil
        launchCheck.endLaunch()
        isRemoving = true
        status = .removing
        suspendFeeder()
        operation = request
        request.submit(to: self)
    }

    func refresh() {
        guard isIncludedInApp, !isRemoving, status != .restartRequired, status != .reopenRequired,
              let request = system.makeRequest(.lookup) else { return }
        switch status {
        case .unknown, .outdated, .failed: status = .checking
        default: break
        }
        lookup = request
        request.submit(to: self)
    }

    func invalidate() {
        lookup = nil
        operation = nil
        completion = nil
    }

    private func finish(_ result: Status) {
        let replaced = operation != nil && isReplacing && result == .installed
        let removed = status == .installed && result == .unknown
        isRemoving = false
        waitingForDrain = false
        operation = nil
        lookup = nil
        status = result
        if result == .installed && !replaced { canPollFeeder = true }
        if removed || result == .outdated || result == .needsApproval { suspendFeeder() }
        let finished = completion
        completion = nil
        finished?()
        // An abandoned intent or manual pause suppresses automatic relaunch.
        if replaced { status = .reopenRequired }
        isReplacing = false
        // Passive lookups have no request completion. A replacement also
        // changes state after delivering its successful completion.
        if finished == nil || replaced { onDecisionChanged?() }
    }

    enum Event {
        case properties(enabled: [(String, String)], pending: Bool)
        case approval, completed, reboot
        case failure(String, diagnostics: (@MainActor () -> Void)? = nil)
    }

    func allowReplacement(from id: ObjectIdentifier) -> Bool {
        guard operationID == id, !isRemoving, wantsActivation() else { return false }
        isReplacing = true
        return true
    }

    /// Consume every terminal lookup reply, including failures that should
    /// leave an already submitted activation and its approval state alone.
    private func consumeFailure(from id: ObjectIdentifier) -> Bool {
        if operationID == id { return true }
        guard lookupID == id else { return false }
        lookup = nil
        launchCheck.endLaunch()
        // An inconclusive foreground lookup is not a revocation.
        return status != .installed && (operation == nil || waitingForDrain)
    }

    func receive(_ event: Event, from id: ObjectIdentifier) {
        switch event {
        case let .properties(enabled, pending):
            guard lookupID == id else { return }
            lookup = nil
            let check = launchCheck.inspect(bundled: system.bundledVersion, enabled: enabled, pending: pending)
            // Before submission, a newer lookup can invalidate the launch
            // update. Once submitted we must retain its slot until resolved.
            if waitingForDrain {
                if check.status != .outdated { finish(check.status) }
                return
            }
            if operation != nil && check.status != .installed {
                if check.status == .needsApproval { status = .needsApproval }
                return
            }
            finish(check.status)
            if check.replace { onUpdateNeeded?() }
        case .approval:
            guard operationID == id else { return }
            status = .needsApproval
        case .completed, .reboot:
            guard operationID == id else { return }
            if case .reboot = event {
                finish(.restartRequired)
            } else {
                finish(isRemoving ? .unknown : .installed)
            }
        case let .failure(message, diagnose):
            guard consumeFailure(from: id) else { return }
            diagnose?()
            finish(.failed(message))
        }
    }
}
