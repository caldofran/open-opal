#!/bin/bash
# Offline Metal, fixture and watchdog checks. Never link the device SDK or launch the app.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d "${TMPDIR:-/tmp}/openopal-low-light.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

xcrun -sdk macosx metal -mmacosx-version-min=14.0 -c Sources/OpenOpal/Render/Bokeh.metal -o "$WORK/Bokeh.air"
xcrun -sdk macosx metallib "$WORK/Bokeh.air" -o "$WORK/default.metallib"
xcrun clang -mmacosx-version-min=14.0 -I Sources/OpalBridge/include -c Tests/LowLight/Bridge.c -o "$WORK/Bridge.o"
cat Sources/OpenOpal/Camera/OpalDevice.swift Tests/LowLight/DeviceChecks.swift > "$WORK/OpalDevice.swift"
xcrun swiftc -O -swift-version 6 -target arm64-apple-macosx14.0 -parse-as-library \
    -I Sources/OpalBridge/include -import-objc-header Tests/LowLight/Bridge.h "$WORK/Bridge.o" \
    "$WORK/OpalDevice.swift" Sources/OpenOpal/Camera/{CameraSettings,LowLightAssist}.swift \
    Sources/OpenOpal/Render/{BokehRenderer,DepthProvider,DepthPro2Provider,MatteProvider,AnalysisTexturePool}.swift \
    Sources/OpenOpal/VirtualCamera/{BootCard,VirtualCameraFrameConverter}.swift \
    Sources/OpenOpalCameraExtension/SplashCard.swift Sources/Shared/CameraOffSymbol.swift \
    tools/VideoFixtures/*.swift tools/LowLight/*.swift Tests/LowLight/LowLightTests.swift -o "$WORK/check"
"$WORK/check"
