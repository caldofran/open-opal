import AppKit

/// AppKit lifecycle shared by the SwiftUI host and the offline harness.
/// Window creation, user defaults and USB teardown stay in the app target.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    struct Host {
        let launch: HostLaunch
        let setup: () -> Void
        let teardown: () -> Void
    }

    private let host: Host
    private(set) var startup: Task<Void, Never>?

    // SwiftUI constructs the delegate through the Objective-C init selector.
    override convenience init() { self.init(host: Host()) }

    init(host: Host) { self.host = host }

    func applicationDidFinishLaunching(_ notification: Notification) {
        host.setup()
        startup = host.launch.startAtLaunch()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        host.launch.refreshPermissions()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        host.launch.shutdown()
        host.teardown()
    }
}
