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
    Sources/OpenOpal/VirtualCamera/ExtensionInstaller.swift tools/VideoFixtures/*.swift \
    Tests/PermissionCoordinatorTests.swift Tests/HostLaunchTests.swift -o "$work/permissions"
"$work/permissions"
