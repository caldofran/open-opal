import Foundation
import Observation

/// Read cached/system status without prompting. Submit asynchronously and call
/// finished on the main actor after updating decision. Never wait for a dialog.
@MainActor
protocol PermissionProvider: AnyObject {
    var decision: PermissionCoordinator.Decision { get }
    func request(_ finished: @escaping @MainActor () -> Void)
}

/// The existing USB bridge requires explicit local intent. It has no
/// AVFoundation grant and must never serve as a fallback for denied access.
@MainActor
final class DirectUSBIntent: PermissionProvider {
    let decision = PermissionCoordinator.Decision.intentOnly
    func request(_ finished: @escaping @MainActor () -> Void) { finished() }
}

/// One instance per host. A local intent can end while its system request is
/// still outstanding. Only a terminal decision or completion frees that slot.
@Observable
@MainActor
final class PermissionCoordinator {
    enum Resource { case camera, recordingAudio, screen, cameraExtension }
    enum Decision {
        case undetermined, authorized, denied, restricted, pending, unavailable, intentOnly, updateAvailable

        var canRequest: Bool { self == .undetermined || self == .updateAvailable }
        var allowsStart: Bool { self == .authorized || self == .intentOnly }
    }
    enum Origin { case panel, launch }
    enum Availability { case ready, absent, busy, stalled }

    private struct Intent {
        let id = UUID()
        let resource: Resource
        let origin: Origin
        let start: @MainActor (UUID) -> Void
        let stop: @MainActor () -> Void
    }

    private let providers: [Resource: any PermissionProvider]
    private var queue: [Intent] = []
    private var outstanding: (resource: Resource, id: UUID)?
    private var stops: [Resource: @MainActor () -> Void] = [:]
    private(set) var decisions: [Resource: Decision] = [:]
    private(set) var active: [Resource: UUID] = [:]
    private(set) var isPaused = false

    var cameraAvailability: Availability = .ready {
        didSet {
            if cameraAvailability != .ready { cancel(.camera) }
        }
    }

    init(providers: [Resource: any PermissionProvider]) {
        self.providers = providers
    }

    func isPending(_ resource: Resource) -> Bool {
        queue.contains { $0.resource == resource }
    }

    func pauseCamera() {
        isPaused = true
        cancel(.camera)
    }

    /// Clearing pause does not itself authorize or start a session.
    func resumeCamera() { isPaused = false }

    /// Media prompts require an explicit action. Neither reconnect notifications
    /// nor status refreshes create intents. Fence async delivery with the ID.
    func activate(_ resource: Resource, origin: Origin = .panel,
                  start: @escaping @MainActor (UUID) -> Void, stop: @escaping @MainActor () -> Void) {
        // Preserve the host's USB launch path without granting launch the
        // ability to ask for media access or install a missing extension.
        if origin == .launch {
            switch resource {
            case .camera: guard providers[resource] is DirectUSBIntent else { return }
            case .cameraExtension: guard providers[resource]?.decision == .updateAvailable else { return }
            case .recordingAudio, .screen: return
            }
        }
        refresh()
        guard providers[resource] != nil, active[resource] == nil, !isPending(resource),
              outstanding?.resource != resource,
              resource != .camera || (!isPaused && cameraAvailability == .ready) else { return }
        queue.append(Intent(resource: resource, origin: origin, start: start, stop: stop))
        advance()
    }

    /// Panel dismissal must not abandon the host's launch-time update.
    func panelDidHide() { queue.removeAll { $0.origin == .panel } }

    func cancelPending() { queue.removeAll() }

    func cancel(_ resource: Resource) {
        queue.removeAll { $0.resource == resource }
        active[resource] = nil
        stops.removeValue(forKey: resource)?()
    }

    /// Launch, foreground, panel show and explicit retry. The provider may
    /// already have a decision even if the notification was lost.
    func refresh() {
        for (resource, provider) in providers {
            let state = provider.decision
            decisions[resource] = state
            if active[resource] != nil && !state.allowsStart { cancel(resource) }
            if outstanding?.resource == resource && !state.canRequest && state != .pending {
                outstanding = nil
            }
        }
        advance()
    }

    private func advance() {
        // An already authorized feature never waits behind an unrelated dialog.
        for intent in queue {
            let resource = intent.resource
            guard queue.contains(where: { $0.id == intent.id }), let provider = providers[resource] else { continue }
            let state = provider.decision
            decisions[resource] = state
            if state.canRequest {
                // A queued launch update may have lost its installed target.
                if intent.origin == .launch && state != .updateAvailable {
                    queue.removeAll { $0.id == intent.id }
                    continue
                }
                guard outstanding == nil else { continue }
                outstanding = (resource, intent.id)
                let id = intent.id
                provider.request { [weak self] in self?.finished(id) }
                decisions[resource] = provider.decision
                continue
            }
            if state == .pending && outstanding?.id == intent.id { continue }
            queue.removeAll { $0.id == intent.id }
            if state.allowsStart {
                active[resource] = intent.id
                stops[resource] = intent.stop
                intent.start(intent.id)
            }
        }
    }

    private func finished(_ id: UUID) {
        guard let intent = outstanding, intent.id == id else { return }
        outstanding = nil
        // A dismissed picker or failed activation can be requestable again.
        // Consume this intent without implicitly retrying it.
        if providers[intent.resource]?.decision != .authorized {
            queue.removeAll { $0.id == id }
        }
        refresh()
    }
}
