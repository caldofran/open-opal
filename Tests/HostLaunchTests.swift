import Foundation

/// Only the OS boundary is fake. Drive the same callbacks as the macOS delegate.
@MainActor
private final class FakeSystem: ExtensionSystem {
    final class Request: ExtensionRequest {
        let kind: ExtensionRequestKind
        weak var owner: FakeSystem?
        weak var receiver: ExtensionInstaller?

        init(_ kind: ExtensionRequestKind, owner: FakeSystem) {
            self.kind = kind
            self.owner = owner
        }

        func submit(to installer: ExtensionInstaller) {
            receiver = installer
            owner?.requests.append(self)
            owner?.events.append(kind == .lookup ? "lookup" : "submit")
        }

        func send(_ event: ExtensionInstaller.Event) {
            receiver?.receive(event, from: ObjectIdentifier(self))
        }

        func replace() -> Bool {
            receiver?.allowReplacement(from: ObjectIdentifier(self)) == true
        }
    }

    var isIncludedInApp = true
    var bundledVersion: (String, String)? = ("1", "2")
    var requests: [Request] = []
    var events: [String] = []
    var reopenArguments: [String] = []
    var drain: (@MainActor () -> Void)?
    var lookups: [Request] { requests.filter { $0.kind == .lookup } }
    var activations: [Request] { requests.filter { $0.kind == .activate } }

    func makeRequest(_ kind: ExtensionRequestKind) -> (any ExtensionRequest)? {
        Request(kind, owner: self)
    }

    func afterFeederDrain(_ submit: @escaping @MainActor () -> Void) {
        precondition(drain == nil)
        events.append("wait")
        drain = submit
    }

    func advance() {
        let submit = drain
        drain = nil
        submit?()
    }

    func reopen(argument: String) {
        events.append("reopen")
        reopenArguments.append(argument)
    }

    func host(arguments: [String] = []) -> HostLaunch {
        HostLaunch(system: self, arguments: arguments,
                   startCamera: { self.events.append("start") },
                   stopCamera: { self.events.append("stop") },
                   connectFeeder: { self.events.append("connect") },
                   disconnectFeeder: { self.events.append("disconnect") })
    }
}

@MainActor
enum HostLaunchTests {
    private static let notification = Notification(name: Notification.Name("Synthetic lifecycle"))
    private static let old = ExtensionInstaller.Event.properties(enabled: [("1", "1")], pending: false)
    private static let current = ExtensionInstaller.Event.properties(enabled: [("1", "2")], pending: false)
    private static let missing = ExtensionInstaller.Event.properties(enabled: [], pending: false)

    static func run() async {
        await startup()
        await lookup()
        await replacement()
        await recheckDuringDrain()
        await recovery()
        await interrupted()
        print("Host integration passed: launch, feeder, replacement, cancellation, recovery and reopen guard")
    }

    private static func startup() async {
        for helper in [false, true] {
            var launcher = CameraLaunchPolicy()
            if helper { precondition(launcher.updateDemand(true)) }
            let system = FakeSystem()
            let host = system.host()
            let delegate = HostApplicationDelegate(launch: host,
                setup: { system.events.append("setup") }, teardown: { system.events.append("exit") })
            delegate.applicationDidFinishLaunching(notification)
            await delegate.startup?.value
            if helper { launcher.launchCompleted() }
            precondition(system.events == ["setup", "lookup", "start"])
            host.pollFeeder() // lost lookup must not stall discovery
            precondition(system.events.last == "connect")
            let stale = system.lookups[0]
            delegate.applicationDidBecomeActive(notification)
            precondition(system.lookups.count == 2)
            system.lookups.last!.send(current)
            stale.send(old)
            host.panelDidHide()
            await host.startAtLaunch()?.value
            precondition(system.events.filter { $0 == "start" }.count == 1)
            precondition(system.activations.isEmpty && system.drain == nil)
            host.permissions.pauseCamera()
            await host.startAtLaunch()?.value
            precondition(system.events.filter { $0 == "start" }.count == 1)
            delegate.applicationWillTerminate(notification)
            precondition(system.events.last == "exit")
        }

        let system = FakeSystem()
        let host = system.host()
        await host.startAtLaunch()?.value
        system.lookups[0].send(missing)
        precondition(system.activations.isEmpty && host.installer.status == .unknown)
        for _ in 0..<10 { host.installExtension() }
        precondition(system.activations.count == 1 && system.drain == nil)
        system.activations[0].send(.completed)
        precondition(host.installer.status == .installed && system.reopenArguments.isEmpty)
    }

    private static func lookup() async {
        typealias Status = ExtensionInstaller.Status
        let absent = FakeSystem()
        absent.isIncludedInApp = false
        let local = absent.host()
        await local.startAtLaunch()?.value
        local.installExtension()
        precondition(absent.events == ["start"] && absent.requests.isEmpty)

        for (enabled, pending, expected) in [
            ([], false, Status.unknown), ([("1", "2")], false, .installed),
            ([("1", "1"), ("1", "2")], false, .installed),
            ([("1", "1")], true, .needsApproval), ([("0", "2")], false, .installing)
        ] {
            let system = FakeSystem()
            let host = system.host()
            await host.startAtLaunch()?.value
            system.lookups[0].send(.properties(enabled: enabled, pending: pending))
            precondition(host.installer.status == expected)
            system.advance()
            let count = expected == .installing ? 1 : 0
            for _ in 0..<10 {
                host.refreshPermissions()
                system.lookups.last!.send(old)
            }
            precondition(system.activations.count == count && system.drain == nil)
        }

        for invalidVersion in [true, false] {
            let system = FakeSystem()
            let host = system.host()
            await host.startAtLaunch()?.value
            if invalidVersion { system.bundledVersion = nil }
            system.lookups[0].send(invalidVersion ? old : .failure("lookup failed"))
            guard case .failed = host.installer.status else { preconditionFailure() }
            system.bundledVersion = ("1", "2")
            host.refreshPermissions()
            system.lookups.last!.send(old)
            precondition(system.activations.isEmpty && system.drain == nil)
        }
    }

    private static func replacement() async {
        let system = FakeSystem()
        let host = system.host()
        let delegate = HostApplicationDelegate(launch: host, setup: {}, teardown: {})
        delegate.applicationDidFinishLaunching(notification)
        await delegate.startup?.value
        system.lookups[0].send(old)
        host.pollFeeder()
        precondition(system.events == ["lookup", "start", "disconnect", "wait"])
        host.panelDidHide()
        system.advance()
        precondition(system.activations.count == 1 && system.events.last == "submit")
        let operation = system.activations[0]
        precondition(operation.replace())
        operation.send(.approval)
        delegate.applicationDidBecomeActive(notification)
        system.lookups.last!.send(.properties(enabled: [("1", "1")], pending: true))
        host.pollFeeder()
        precondition(host.installer.status == .needsApproval && system.activations.count == 1)
        precondition(!system.events.contains("connect"))
        operation.send(.completed)
        operation.send(.completed)
        operation.send(.approval)
        precondition(!operation.replace() && host.installer.status == .reopenRequired)
        precondition(system.reopenArguments.count == 1)
        let next = FakeSystem()
        let reopened = next.host(arguments: system.reopenArguments)
        let nextDelegate = HostApplicationDelegate(launch: reopened, setup: {}, teardown: {})
        nextDelegate.applicationDidFinishLaunching(notification)
        await nextDelegate.startup?.value
        next.lookups[0].send(old)
        next.advance()
        precondition(next.activations.isEmpty && next.reopenArguments.isEmpty)
    }

    private static func recheckDuringDrain() async {
        let pending = ExtensionInstaller.Event.properties(enabled: [("1", "1")], pending: true)
        for event in [missing, pending, current, .failure("lookup failed")] {
            let system = FakeSystem()
            let host = system.host()
            await host.startAtLaunch()?.value
            system.lookups[0].send(old)
            host.refreshPermissions()
            system.lookups.last!.send(event)
            system.advance()
            precondition(system.activations.isEmpty, "A new lookup invalidated the pending replacement")
            precondition(!host.permissions.isPending(.cameraExtension))
            precondition(system.reopenArguments.isEmpty)
        }
    }

    private static func recovery() async {
        let system = FakeSystem()
        let host = system.host()
        await host.startAtLaunch()?.value
        system.lookups[0].send(old)
        host.refreshPermissions()
        system.lookups.last!.send(old) // still eligible
        system.advance()
        let activation = system.activations[0]
        activation.send(.approval)
        host.refreshPermissions()
        let failedLookup = system.lookups.last!
        failedLookup.send(.failure("lookup failed"))
        failedLookup.send(current)
        precondition(host.installer.status == .needsApproval && system.reopenArguments.isEmpty)
        host.refreshPermissions()
        system.lookups.last!.send(current) // missing activation completion
        activation.send(.completed)
        activation.send(.failure("stale"))
        precondition(system.reopenArguments.count == 1 && host.installer.status == .reopenRequired)

        let panel = FakeSystem()
        let visible = panel.host()
        await visible.startAtLaunch()?.value
        panel.lookups[0].send(current)
        visible.refreshPermissions()
        panel.lookups.last!.send(old)
        precondition(panel.drain == nil) // foreground changes do not auto-update
        visible.installExtension()
        visible.panelDidHide()
        panel.advance()
        precondition(panel.activations.isEmpty && visible.installer.status == .outdated)
        visible.installExtension()
        panel.advance()
        let submitted = panel.activations[0]
        visible.panelDidHide()
        precondition(!submitted.replace())
        submitted.send(.completed)
        precondition(panel.reopenArguments.isEmpty && panel.activations.count == 1)
    }

    private static func interrupted() async {
        let stopped = FakeSystem()
        let early = stopped.host()
        let delegate = HostApplicationDelegate(launch: early, setup: {}, teardown: {})
        delegate.applicationDidFinishLaunching(notification)
        delegate.applicationWillTerminate(notification)
        await delegate.startup?.value
        stopped.lookups[0].send(old)
        stopped.advance()
        precondition(stopped.events == ["lookup"])

        for submitted in [false, true] {
            let system = FakeSystem()
            let host = system.host()
            let delegate = HostApplicationDelegate(launch: host, setup: {}, teardown: {})
            delegate.applicationDidFinishLaunching(notification)
            await delegate.startup?.value
            system.lookups[0].send(old)
            if submitted { system.advance() }
            delegate.applicationWillTerminate(notification)
            system.advance()
            system.activations.first?.send(.completed)
            precondition(system.activations.count == (submitted ? 1 : 0))
            precondition(system.reopenArguments.isEmpty)
        }

        for result in [ExtensionInstaller.Event.reboot, .failure("test"), .completed] {
            let system = FakeSystem()
            let host = system.host()
            await host.startAtLaunch()?.value
            system.lookups[0].send(old)
            system.advance()
            let operation = system.activations[0]
            if case .completed = result { host.permissions.pauseCamera() }
            operation.send(result)
            operation.send(.completed)
            precondition(system.reopenArguments.isEmpty && system.activations.count == 1)
            host.pollFeeder()
            switch result {
            case .reboot: precondition(host.installer.status == .restartRequired && !system.events.contains("connect"))
            case .failure: precondition(host.installer.status == .failed("test"))
            default: precondition(host.installer.status == .reopenRequired && !system.events.contains("connect"))
            }
        }
    }
}
