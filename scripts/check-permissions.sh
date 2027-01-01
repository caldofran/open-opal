#!/bin/bash
# Isolated Swift test executable. No app, device discovery or system requests.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/openopal-permissions.XXXXXX")"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -swift-version 6 -target arm64-apple-macosx14.0 -parse-as-library \
    -module-cache-path "$PWD/build/PermissionModules" \
    Sources/OpenOpalLauncher/CameraLaunchPolicy.swift \
    Sources/OpenOpal/HostApplicationDelegate.swift \
    Sources/OpenOpal/PermissionCoordinator.swift Sources/OpenOpal/HostLaunch.swift \
    Sources/OpenOpal/VirtualCamera/ExtensionInstaller.swift \
    Sources/OpenOpal/VirtualCamera/MacExtensionSystem.swift tools/VideoFixtures/*.swift \
    Tests/PermissionCoordinatorTests.swift Tests/HostLaunchTests.swift Tests/MacExtensionSystemTests.swift -o "$work/permissions"
# MacExtensionActions.swift belongs only to the app. Fail before execution if
# the offline harness imports the system extension manager.
xcrun nm -u "$work/permissions" > "$work/imports"
if grep -q OSSystemExtensionManager "$work/imports"; then
    echo "Unexpected live extension manager in offline tests" >&2
    exit 1
fi
"$work/permissions"
