#!/bin/bash
# Full local suite after bootstrap. Never launch the app or run hardware probes.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d "${TMPDIR:-/tmp}/openopal-checks.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

bash scripts/check-synthetic.sh
bash scripts/check-permissions.sh
python3 tools/check_metrics.py
bash scripts/check-settings.sh
bash scripts/check-sink.sh
bash scripts/check-render.sh

check_swift() {
    xcrun swiftc -swift-version 6 -parse-as-library "$1" "Tests/$2.swift" -o "$WORK/$2"
    "$WORK/$2"
}
check_swift Sources/OpenOpalLauncher/CameraLaunchPolicy.swift CameraLaunchPolicyTests
check_swift Sources/OpenOpal/UI/MenuBarPanelController.swift MenuBarDockingTests

if [[ ! -f vendor/install/lib/libdepthai-core.dylib || ! -d vendor/depthai-core ]]; then
    echo "Missing SDK. Run scripts/bootstrap.sh for the Python and native bridge tests." >&2
    exit 1
fi
python3 -m unittest discover -s scripts/tests
cmake -S Sources/OpalBridge -B build/control-tests -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DOPAL_BRIDGE_TEST=ON
cmake --build build/control-tests --target control_delta_test usb_only_test
export DEPTHAI_DISABLE_CRASHDUMP_COLLECTION=1
unset DEPTHAI_ENABLE_ANALYTICS_COLLECTION
ctest --test-dir build/control-tests -R '^(control_delta|usb_only)$' --no-tests=error --output-on-failure
