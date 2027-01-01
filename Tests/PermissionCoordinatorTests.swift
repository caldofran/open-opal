import Foundation

private typealias Resource = PermissionCoordinator.Resource
private typealias Decision = PermissionCoordinator.Decision

@MainActor
private final class ManualClock {
    private(set) var now = 0
    private var events: [Int: () -> Void] = [:]

    func after(seconds: Int, run: @escaping () -> Void) {
        events[now + seconds] = run
    }

    func tick() {
        now += 1
        events.removeValue(forKey: now)?()
    }
}

@MainActor
private final class FakeProvider: PermissionProvider {
    var decision: Decision = .undetermined
    var replies: [@MainActor () -> Void] = []
    var dialogs = 0

    func request(_ finished: @escaping @MainActor () -> Void) {
        replies.append(finished)
        dialogs += 1
    }

    func resolve(_ decision: Decision) {
        self.decision = decision
        replies.last!()
    }
}

@MainActor
private final class Scenario {
    let video = FakeProvider()
    let audio = FakeProvider()
    let screen = FakeProvider()
    let installer = FakeProvider()
    let source = try! SyntheticFrameSource(width: 64, height: 32)
    let coordinator: PermissionCoordinator
    var starts: [Resource] = []
    var stops: [Resource] = []
    var queued: VideoFrame?
    var requests: Int { [video, audio, screen, installer].reduce(0) { $0 + $1.replies.count } }

    init() {
        coordinator = PermissionCoordinator(providers: [
            .camera: video, .recordingAudio: audio, .screen: screen, .cameraExtension: installer
        ])
        coordinator.refresh()
        precondition(requests == 0 && starts.isEmpty)
    }

    func activate(_ resource: Resource) {
        coordinator.activate(resource) { [unowned self] _ in
            starts.append(resource)
            if resource == .camera {
                source.start()
                queued = try! source.nextFrame()
            }
        } stop: { [unowned self] in
            stops.append(resource)
            if resource == .camera {
                source.stop()
                queued = nil
            }
        }
    }

    func panelClick() { activate(.camera) }
    func menuClick() { activate(.camera) }
}

@main
@MainActor
struct PermissionCoordinatorTests {
    static func main() async {
        await firstUse()
        await interrupted()
        revoked()
        unavailable()
        extensionApproval()
        launchGuards()
        await HostLaunchTests.run()
    }

    static func firstUse() async {
        let s = Scenario()
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<10 {
                group.addTask { @MainActor in
                    if i.isMultiple(of: 2) { s.panelClick() } else { s.menuClick() }
                }
            }
        }
        precondition(s.requests == 1 && s.video.dialogs == 1 && s.starts.isEmpty)
        s.video.resolve(.authorized)
        s.menuClick()
        precondition(s.starts == [.camera] && s.queued?.sequence == 0 && s.requests == 1)
        for _ in 0..<10 {
            s.activate(.recordingAudio)
            s.activate(.screen)
        }
        precondition(s.audio.dialogs == 1 && s.screen.dialogs == 0)
        s.audio.resolve(.authorized)
        precondition(s.screen.dialogs == 1)
        s.screen.resolve(.authorized)
        precondition(s.requests == 3 && s.starts == [.camera, .recordingAudio, .screen])
        print("P1 passed: ten concurrent panel/menu clicks, one video request/start, optional dialogs serialized")
    }

    static func interrupted() async {
        let s = Scenario()
        s.panelClick()
        s.activate(.recordingAudio) // queued, then abandoned with the panel
        let late = s.video.replies[0]
        let clock = ManualClock()
        clock.after(seconds: 60) { s.video.resolve(.authorized) }
        var ticks = 0
        for second in 1...60 {
            await Task { @MainActor in ticks += 1 }.value
            if second == 30 { s.coordinator.panelDidHide() }
            if second == 59 { s.menuClick() }
            precondition(s.video.decision == .undetermined)
            clock.tick()
        }
        precondition(ticks == 60 && s.requests == 1 && s.starts.isEmpty)
        precondition(clock.now == 60 && s.video.decision == .authorized)
        late()
        precondition(s.starts.isEmpty)
        s.panelClick()
        precondition(s.requests == 1 && s.starts == [.camera])

        // No callback and no decision. Already authorized work stays usable.
        let missing = Scenario()
        missing.activate(.screen)
        missing.coordinator.cancel(.screen)
        missing.video.decision = .authorized
        missing.panelClick()
        missing.activate(.screen)
        precondition(missing.screen.dialogs == 1 && missing.starts == [.camera])
        missing.screen.resolve(.undetermined) // dismissed picker
        precondition(missing.requests == 1 && missing.starts == [.camera])

        let omitted = Scenario()
        omitted.menuClick()
        omitted.activate(.screen)
        omitted.coordinator.cancel(.camera)
        omitted.coordinator.refresh()
        precondition(omitted.requests == 1)
        omitted.video.decision = .authorized
        omitted.coordinator.refresh()
        precondition(omitted.starts.isEmpty && omitted.screen.dialogs == 1)
        omitted.screen.resolve(.authorized)
        omitted.video.decision = .undetermined
        omitted.panelClick()
        omitted.video.replies[0]()
        precondition(omitted.starts == [.screen] && omitted.video.dialogs == 2)
        omitted.video.decision = .authorized
        omitted.coordinator.refresh() // second missing callback, still wanted
        omitted.video.replies[1]()
        omitted.video.replies[0]()
        precondition(omitted.starts == [.screen, .camera] && omitted.requests == 3)
        print("P2 passed: 60 simulated seconds, cancellation, omission, Settings, stale and duplicate replies")
    }

    static func revoked() {
        let s = Scenario()
        s.panelClick()
        s.video.resolve(.denied)
        s.coordinator.refresh()
        s.menuClick()
        precondition(s.coordinator.decisions[.camera] == .denied)
        s.video.decision = .restricted
        s.panelClick()
        precondition(s.coordinator.decisions[.camera] == .restricted)
        s.video.decision = .authorized
        s.coordinator.refresh()
        precondition(s.starts.isEmpty && s.requests == 1)
        s.panelClick()
        let old = s.coordinator.active[.camera]!
        s.audio.decision = .authorized
        s.activate(.recordingAudio)
        precondition(s.queued != nil)
        s.video.decision = .denied
        s.coordinator.refresh()
        precondition(s.stops == [.camera] && s.queued == nil && (try? s.source.nextFrame()) == nil)
        precondition(s.coordinator.active[.recordingAudio] != nil)
        s.video.decision = .authorized
        s.coordinator.refresh()
        precondition(s.starts.count == 2)
        s.menuClick()
        precondition(s.coordinator.active[.camera] != nil && s.coordinator.active[.camera] != old)
        precondition(s.starts == [.camera, .recordingAudio, .camera] && s.requests == 1)
        print("P3 passed: denial, restriction, grant, revocation, queued frame discarded, audio unaffected")
    }

    static func unavailable() {
        let s = Scenario()
        s.installer.decision = .pending
        s.audio.decision = .denied
        for state in [PermissionCoordinator.Availability.absent, .busy, .stalled] {
            s.coordinator.cameraAvailability = state
            s.menuClick()
            s.activate(.cameraExtension)
            s.coordinator.refresh()
        }
        precondition(s.starts.isEmpty && s.requests == 0)
        let lost = Scenario()
        lost.panelClick()
        lost.coordinator.cameraAvailability = .absent
        lost.video.resolve(.authorized)
        lost.coordinator.cameraAvailability = .ready
        lost.coordinator.refresh()
        precondition(lost.starts.isEmpty && lost.requests == 1)
        s.coordinator.cameraAvailability = .ready
        s.panelClick()
        s.coordinator.pauseCamera()
        s.coordinator.cameraAvailability = .absent
        s.video.resolve(.authorized)
        s.coordinator.cameraAvailability = .ready
        var launcher = CameraLaunchPolicy()
        for _ in 0..<10 {
            precondition(launcher.updateDemand(true))
            s.coordinator.refresh() // simulate the launch hook without opening the host
            launcher.launchCompleted()
            s.menuClick()
            precondition(!launcher.updateDemand(false))
        }
        precondition(s.requests == 1 && s.starts.isEmpty && s.coordinator.isPaused)
        s.coordinator.resumeCamera()
        s.panelClick()
        s.coordinator.pauseCamera()
        s.coordinator.refresh()
        precondition(s.starts == [.camera] && s.stops == [.camera] && s.queued == nil)
        precondition(s.audio.dialogs == 0 && s.installer.dialogs == 0)
        print("P6 passed: absent/busy/stalled, pending approval, churn, paused reconnect, zero host mic requests")
    }

    static func extensionApproval() {
        typealias Status = ExtensionInstaller.Status
        let s = Scenario()
        for state in [Status.checking, .needsApproval, .restartRequired, .reopenRequired, .failed("test")] {
            s.installer.decision = state.decision
            s.activate(.cameraExtension)
            precondition(s.requests == 0 && s.starts.isEmpty)
        }
        s.installer.decision = Status.outdated.decision
        s.activate(.cameraExtension)
        s.installer.decision = Status.needsApproval.decision
        for _ in 0..<10 { s.activate(.cameraExtension) }
        precondition(s.coordinator.isPending(.cameraExtension) && s.installer.dialogs == 1)
        s.video.decision = .authorized
        s.panelClick()
        s.coordinator.panelDidHide()
        s.installer.resolve(Status.installed.decision)
        s.installer.replies[0]()
        precondition(s.requests == 1 && s.starts == [.camera] && s.stops.isEmpty)

        print("P6 passed: extension states, abandoned update, independent preview")
    }

    static func launchGuards() {
        let media = Scenario()
        for resource in [Resource.camera, .cameraExtension, .recordingAudio, .screen] {
            media.coordinator.activate(resource, origin: .launch, start: { _ in preconditionFailure() }, stop: {})
        }
        precondition(media.requests == 0 && media.starts.isEmpty)

        typealias Status = ExtensionInstaller.Status
        let removed = Scenario()
        removed.panelClick()
        removed.installer.decision = Status.outdated.decision
        removed.coordinator.activate(.cameraExtension, origin: .launch,
                                     start: { _ in preconditionFailure() }, stop: {})
        removed.installer.decision = Status.unknown.decision
        removed.video.resolve(.denied)
        precondition(removed.installer.dialogs == 0 && !removed.coordinator.isPending(.cameraExtension))

        print("Launch guards passed: no media prompts, first install or replacement of a removed target")
    }
}
