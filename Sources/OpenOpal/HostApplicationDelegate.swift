import AppKit

/// AppKit lifecycle shared by the SwiftUI host and the offline harness.
/// Window creation, user defaults and USB teardown stay in the app target.
@MainActor
class HostApplicationDelegate: NSObject, NSApplicationDelegate {
    private let launch: HostLaunch
    private let setup: () -> Void
    private let teardown: () -> Void
    private(set) var startup: Task<Void, Never>?

    init(launch: HostLaunch, setup: @escaping () -> Void, teardown: @escaping () -> Void) {
        self.launch = launch
        self.setup = setup
        self.teardown = teardown
    }

    final func applicationDidFinishLaunching(_ notification: Notification) {
        setup()
        startup = launch.startAtLaunch()
    }

    final func applicationDidBecomeActive(_ notification: Notification) {
        launch.refreshPermissions()
    }

    final func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    final func applicationWillTerminate(_ notification: Notification) {
        launch.shutdown()
        teardown()
    }
}
