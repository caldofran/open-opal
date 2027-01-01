import SwiftUI
import SystemExtensions

/// Only the OS boundary is fake. Drive the same callbacks as the macOS delegate.
@MainActor
private final class FakeSystem: ExtensionSystem {
    var isIncludedInApp = true
    var bundledVersion: (String, String)? = ("1", "2")
    var events: [String] = []
    var reopenArguments: [String] = []
    var drain: (@MainActor () -> Void)?
    var lookups: [OSSystemExtensionRequest] = []
    var activations: [OSSystemExtensionRequest] = []
    var removals: [OSSystemExtensionRequest] = []

    func makeRequest(_ kind: ExtensionRequestKind) -> (any ExtensionRequest)? {
        MacExtensionSystem.makeRequest(kind, identifier: "test.offline.camera") { [weak self] request in
            precondition(request.identifier == "test.offline.camera" && request.delegate != nil)
            self?.events.append(kind == .lookup ? "lookup" : "submit")
            switch kind {
            case .lookup: self?.lookups.append(request)
            case .activate: self?.activations.append(request)
            case .remove: self?.removals.append(request)
            }
        }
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

// Only the app target constructs CameraModel and the controls panel.
@MainActor
extension AppDelegate.Host {
    init() { self.init(launch: FakeSystem().host(), setup: {}, teardown: {}) }
}

@MainActor
enum HostLaunchTests {
    private static let notification = Notification(name: Notification.Name("Synthetic lifecycle"))
    private static let old = Reply.properties([Properties("1")])
    private static let current = Reply.properties([Properties("2")])
    private static let missing = Reply.properties([])
    private static let pending = Reply.properties([Properties("1"), Properties("2", enabled: false, pending: true)])

    static func run() async {
        try! MacExtensionSystemTests.bundle()
        await startup()
        await lookup()
        await callbackResults()
        await replacement()
        await recheckDuringDrain()
        await revalidation()
        await recovery()
        await interrupted()
        print("Host integration passed: launch, feeder, replacement, cancellation, recovery and reopen guard")
    }

    private static func startup() async {
        let delegate = NSApplicationDelegateAdaptor(AppDelegate.self).wrappedValue
        delegate.applicationDidFinishLaunching(notification)
        precondition(delegate.startup != nil)
        await delegate.startup?.value
        delegate.applicationWillTerminate(notification)

        for helper in [false, true] {
            var launcher = CameraLaunchPolicy()
            if helper { precondition(launcher.updateDemand(true)) }
            let system = FakeSystem()
            let host = system.host()
            let delegate = AppDelegate(host: .init(launch: host,
                setup: { system.events.append("setup") }, teardown: { system.events.append("exit") }))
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
        precondition(absent.events == ["start"])

        for (reply, expected) in [
            (missing, Status.unknown), (current, .installed), (pending, .needsApproval),
            (.properties([Properties("1"), Properties("2")]), .installed),
            (.properties([Properties("2", version: "0")]), .installing),
            (.properties([Properties("1", enabled: false)]), .unknown),
            (.properties([Properties("1", uninstalling: true)]), .unknown),
            (.properties([Properties("1", pending: true, uninstalling: true), Properties("2")]), .installed),
            (.properties([Properties("1"), Properties("2", enabled: false)]), .installing)
        ] {
            let system = FakeSystem()
            let host = system.host()
            await host.startAtLaunch()?.value
            system.lookups[0].send(reply)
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

    private static func callbackResults() async {
        let system = FakeSystem()
        let host = system.host()
        await host.startAtLaunch()?.value
        system.lookups[0].send(missing)
        host.installExtension()
        let first = system.activations[0]
        first.send(.completed)
        host.installer.uninstall()
        let removal = system.removals[0]
        precondition(host.installer.status == .removing && !removal.replace())
        first.send(.approval)
        first.send(.failure("late"))
        precondition(host.installer.status == .removing && host.installer.diagnostics.isEmpty)
        removal.send(.completed)
        precondition(host.installer.status == .unknown && host.permissions.active[.cameraExtension] == nil)
        host.installExtension()
        let next = system.activations[1]
        removal.send(.completed)
        first.send(.reboot)
        precondition(host.installer.status == .installing)
        precondition(next.replace())
        let future = OSSystemExtensionRequest.Result(rawValue: 99)!
        next.delegate!.request(next, didFinishWithResult: future)
        next.send(.completed)
        guard case .failed = host.installer.status else { preconditionFailure("Unrecognized completion") }
        precondition(system.reopenArguments.isEmpty && !host.permissions.isPending(.cameraExtension))
        print("macOS adapter passed: properties, approval, replacement, removal, failure and completion identity")
    }

    private static func replacement() async {
        let system = FakeSystem()
        let host = system.host()
        let delegate = AppDelegate(host: .init(launch: host, setup: {}, teardown: {}))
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
        precondition(host.installer.status == .needsApproval)
        delegate.applicationDidBecomeActive(notification)
        system.lookups.last!.send(pending)
        host.pollFeeder()
        precondition(host.installer.status == .needsApproval && system.activations.count == 1)
        precondition(!system.events.contains("connect"))
        operation.send(.completed)
        operation.send(.completed)
        operation.send(.approval)
        precondition(!operation.replace() && host.installer.status == .reopenRequired)
        precondition(system.reopenArguments.count == 1 && host.permissions.active[.cameraExtension] == nil)
        let next = FakeSystem()
        let reopened = next.host(arguments: system.reopenArguments)
        let nextDelegate = AppDelegate(host: .init(launch: reopened, setup: {}, teardown: {}))
        nextDelegate.applicationDidFinishLaunching(notification)
        await nextDelegate.startup?.value
        next.lookups[0].send(old)
        next.advance()
        precondition(next.activations.isEmpty && next.reopenArguments.isEmpty)
    }

    private static func recheckDuringDrain() async {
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

    private static func revalidation() async {
        for missingBundle in [true, false] {
            let system = FakeSystem()
            let host = system.host()
            await host.startAtLaunch()?.value
            system.lookups[0].send(old)
            if missingBundle { system.isIncludedInApp = false }
            else { system.bundledVersion = ("1", "1") }
            system.advance()
            precondition(system.activations.isEmpty && !host.permissions.isPending(.cameraExtension))
            system.isIncludedInApp = true
            system.bundledVersion = ("1", "2")
            host.refreshPermissions()
            system.lookups.last!.send(old)
            precondition(system.drain == nil && host.installer.status == .outdated)
        }

        let system = FakeSystem()
        let host = system.host()
        await host.startAtLaunch()?.value
        system.lookups[0].send(current)
        precondition(host.permissions.decisions[.cameraExtension] == .authorized)
        host.refreshPermissions()
        system.lookups.last!.send(old)
        host.refreshPermissions()
        host.pollFeeder()
        system.lookups.last!.send(.failure("lookup failed"))
        host.pollFeeder()
        precondition(!system.events.contains("connect"))
        host.refreshPermissions()
        system.lookups.last!.send(current)
        host.pollFeeder()
        precondition(system.events.last == "connect" && system.activations.isEmpty)

        let panel = FakeSystem()
        let visible = panel.host()
        await visible.startAtLaunch()?.value
        panel.lookups[0].send(missing)
        visible.installExtension()
        precondition(visible.permissions.decisions[.cameraExtension] == .pending)
        panel.activations[0].send(.completed)
        visible.pollFeeder()
        precondition(panel.events.last == "connect" && visible.permissions.active[.cameraExtension] != nil)
        visible.refreshPermissions()
        panel.lookups.last!.send(.failure("transient lookup failure"))
        precondition(visible.permissions.active[.cameraExtension] != nil && panel.events.last != "disconnect")
        visible.refreshPermissions()
        panel.lookups.last!.send(missing)
        visible.pollFeeder()
        precondition(visible.permissions.active[.cameraExtension] == nil)
        precondition(panel.events.last == "disconnect" && panel.activations.count == 1)
        precondition(visible.permissions.active[.camera] != nil)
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
        precondition(host.installer.diagnostics.isEmpty)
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
        let delegate = AppDelegate(host: .init(launch: early, setup: {}, teardown: {}))
        delegate.applicationDidFinishLaunching(notification)
        delegate.applicationWillTerminate(notification)
        await delegate.startup?.value
        stopped.lookups[0].send(old)
        stopped.advance()
        precondition(stopped.events == ["lookup"])

        for submitted in [false, true] {
            let system = FakeSystem()
            let host = system.host()
            let delegate = AppDelegate(host: .init(launch: host, setup: {}, teardown: {}))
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

        for result in [Reply.reboot, .failure("test"), .completed] {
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
            case .failure:
                precondition(host.installer.status == .failed("test"))
                precondition(host.installer.diagnostics == ["error 9: validationFailed", "synthetic"])
            default: precondition(host.installer.status == .reopenRequired && !system.events.contains("connect"))
            }
        }
    }
}
