import Foundation

/// Shared by the application delegate, panel and feeder. The camera and CMIO
/// effects are supplied by CameraModel so the launch path can run offline.
@MainActor
final class HostLaunch {
    let installer: ExtensionInstaller
    let permissions: PermissionCoordinator
    private let startCamera: @MainActor () async -> Void
    private let stopCamera: @MainActor () -> Void
    private let connectFeeder: @MainActor () -> Void
    private var stopped = false

    init(system: any ExtensionSystem, arguments: [String],
         startCamera: @escaping @MainActor () async -> Void,
         stopCamera: @escaping @MainActor () -> Void,
         connectFeeder: @escaping @MainActor () -> Void,
         disconnectFeeder: @escaping @MainActor () -> Void) {
        self.startCamera = startCamera
        self.stopCamera = stopCamera
        self.connectFeeder = connectFeeder
        installer = ExtensionInstaller(system: system, arguments: arguments)
        permissions = PermissionCoordinator(providers: [
            .camera: DirectUSBIntent(), .cameraExtension: installer
        ])
        installer.onUnavailable = disconnectFeeder
        installer.onDecisionChanged = { [weak permissions] in permissions?.refresh() }
        installer.onUpdateNeeded = { [weak self] in self?.installExtension(origin: .launch) }
        installer.wantsActivation = { [weak permissions] in
            permissions?.isPending(.cameraExtension) == true
        }
    }

    @discardableResult
    func startAtLaunch() -> Task<Void, Never>? {
        guard !stopped else { return nil }
        refreshPermissions()
        var start: Task<Void, Never>?
        permissions.activate(.camera, origin: .launch) { [weak self] id in
            start = Task { @MainActor [weak self] in
                guard let self, !self.stopped, self.permissions.active[.camera] == id else { return }
                await self.startCamera()
            }
        } stop: { [weak self] in self?.stopCamera() }
        return start
    }

    func refreshPermissions() {
        guard !stopped else { return }
        installer.refresh()
        permissions.refresh()
    }

    func installExtension(origin: PermissionCoordinator.Origin = .panel) {
        guard !stopped else { return }
        permissions.activate(.cameraExtension, origin: origin) { [weak self] _ in
            guard let self, !self.stopped, !self.permissions.isPaused else { return }
            self.installer.relaunchIfReplaced()
        } stop: { [weak installer] in installer?.suspendFeeder() }
    }

    func panelDidHide() { permissions.panelDidHide() }

    func pollFeeder() {
        if !stopped && installer.canPollFeeder { connectFeeder() }
    }

    func shutdown() {
        stopped = true
        permissions.cancelPending()
        installer.invalidate()
    }
}
