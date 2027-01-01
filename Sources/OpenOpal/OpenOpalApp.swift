import SwiftUI

@main
struct OpenOpalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: HostApplicationDelegate {
    init() {
        let camera = CameraModel()
        let controls = MenuBarPanelController()
        super.init(launch: camera.launch, setup: {
            NSApp.setActivationPolicy(.accessory)
            controls.install(
                content: NSHostingController(
                    rootView:
                        MenuBarFlyout(controller: controls).environment(camera)))
            // An accessory app rarely becomes active, so refresh when shown instead.
            controls.onShow = { [camera] in
                camera.autoLaunch.refresh()
                camera.launch.refreshPermissions()
            }
            controls.onHide = { [camera] in camera.launch.panelDidHide() }
            // `-showPanel float` or `-showPanel dock` opens the controls at launch,
            // for looking at the panel without clicking the menu bar icon.
            if let mode = UserDefaults.standard.string(forKey: "showPanel") {
                controls.show(floating: mode == "float")
            }
        }, teardown: {
            controls.shutdown()
            camera.stop()
        })
    }
}
