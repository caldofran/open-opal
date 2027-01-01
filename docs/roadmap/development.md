# Camera-free development on Apple silicon

Start from an assigned [fork issue](workflow.md). For the exact tested revisions and build inputs see [F1-01](reports/F1-01.md). The commands below build locally. **Do not launch the app** during offline work. Its startup path can open USB and request extension replacement.

## One checkout per contributor

Inspect `git remote -v`, `git status -sb` and `git worktree list`. Verify that `origin` is `caldofran/open-opal` and `upstream` is `alii/open-opal`. Fetch `origin`. Reuse an independent detached worktree with `git switch --no-track -c "$BRANCH" origin/develop`. From the primary checkout, use the following instead. Set `BRANCH` to an unused assigned branch and `DEST` to a new directory outside the primary checkout.

```sh
git worktree add --no-track -b "$BRANCH" "$DEST" origin/develop
cd "$DEST"
```

Run from the new root. Prefix commands with `rtk` in Codex sessions. Use a full Xcode 27 installation. Select a different Xcode for this shell only with `DEVELOPER_DIR` if needed.

```sh
uname -m
sw_vers
xcodebuild -version
xcrun --sdk macosx --show-sdk-version
xcrun swiftc --version
xcrun metal --version
xcodegen --version
python3 --version
bash scripts/check-synthetic.sh
```

The last command needs Swift 6, Core Media and Core Video with IOSurface access. It can run before SDK downloads, project generation or Metal compilation. The full suite needs a Metal device, the Xcode Metal component and working Swift macro plugins. If `xcrun metal --version` fails, inspect `xcodebuild -showComponent MetalToolchain`. Coordinate missing components with the Mac owner. Even an Xcode component export can register the toolchain system-wide.

## Bootstrap and build

Check `cmake --version`, `ninja --version` and `xcodegen --version` first. With XcodeGen available, these optional one-time steps supply the tested CMake and Ninja wheels without global installation. Expose just the three tools so Python test helpers keep a space-free interpreter path in their shebangs.

```sh
python3 -m venv build/tools
build/tools/bin/python -m pip install --no-cache-dir --only-binary=:all: cmake==3.31.6 ninja==1.11.1.4
mkdir -p build/bin
ln -s ../tools/bin/cmake ../tools/bin/ctest ../tools/bin/ninja build/bin/
```

Use a private Hunter cache without spaces for nested dependency builds. Save its path locally and reuse it for this checkout while the directory exists. A temporary cache may disappear after cleanup or reboot. Start from fresh build directories if paths or toolchains change.

```sh
export PATH="$PWD/build/bin:$PATH"
export CLANG_MODULE_CACHE_PATH="$PWD/build/ModuleCache"
export CMAKE_BUILD_PARALLEL_LEVEL=6
mkdir -p build
if [ ! -s build/hunter-path ]; then
    mktemp -d /private/tmp/openopal-hunter.XXXXXXXX > build/hunter-path
fi
export HUNTER_ROOT="$(cat build/hunter-path)"
test -d "$HUNTER_ROOT" || exit 1
bash scripts/bootstrap.sh
xcodegen generate
xcodebuild -project OpenOpal.xcodeproj -scheme OpenOpal \
    -configuration Release -derivedDataPath "$PWD/build/DerivedData" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    EXCLUDED_SOURCE_FILE_NAMES=DepthAnythingV2SmallF16.mlmodelc build
bash scripts/check-camera-free.sh
git status -sb
```

Bootstrap needs network access to clone the SDK and fetch Hunter dependencies and device resources. It verifies the SDK revision and submodule checkouts, applies the zlib, curl, RAM handoff and USB-only changes, builds arm64 Release for macOS 14 and stages the matching libusb. Inspect any existing vendor edits separately. A commit check does not verify working-tree contents. Xcode's pre-build phase builds the C++ bridge with CMake and Ninja. XcodeGen 2.49.1 includes a reference to the optional compiled depth model even when absent. The command excludes just that resource. Leave model downloads, distribution signing and installation out of this workflow.

| Worktree artifact | Ownership and regeneration |
|---|---|
| `project.yml` | Tracked source of targets, settings, build phase, plists and entitlements. Coordinate edits with the project owner. Review tracked plist and entitlement diffs after generation. |
| `OpenOpal.xcodeproj/`, launcher Info.plist | Local XcodeGen output. Regenerate after source membership or manifest changes. |
| `vendor/depthai-core/`, `vendor/install/`, `build/depthai/`, private Hunter cache | Local patched SDK, staging area and CMake outputs. Keep caches and patched source out of Git. |
| `build/bin/`, `build/tools/`, `build/bridge/`, `build/control-tests/`, `build/ModuleCache/`, `build/DerivedData/` | Per-checkout tools and binaries. CMake caches and Python launchers can embed absolute paths. Never copy them between worktrees. |
| `Models/`, `Provisioning/` | Optional or private inputs. Neither is required here. |

The full suite runs synthetic, metric, settings, sink, Metal, launcher, docking, Python and native checks. Sink authorization signs a temporary test executable ad hoc. The boot patch test reads pristine tagged SDK source, so a cached install alone is insufficient. CTest selects only command serialization and discovery behind the empty USB list and socket observer. Never execute `bridge_test`, `region_test`, inventory tools or a media probe as part of these checks.

## Input and ownership contract

Compile [VideoFrame.swift](../../tools/VideoFixtures/VideoFrame.swift) and [SyntheticFrameSource.swift](../../tools/VideoFixtures/SyntheticFrameSource.swift) with a test driver. These files are outside app targets. Use [the tests](../../Tests/SyntheticFrameTests.swift) as examples.

```swift
let source = try SyntheticFrameSource(width: 1920, height: 1080, scene: .chart)
source.start()
defer { source.stop() }
let frame = try source.nextFrame()
// Pass frame.pixelBuffer to the renderer and retain the frame through completion.
```

- **Capabilities.** Read `format` without starting. Even widths 64–3840 and heights 32–2160, nominal 30 Hz, IOSurface-backed 420v (NV12 video range), Y then interleaved CbCr at 128. Use each plane's stride. No sensor controls, audio, permissions, timeouts, file output or automatic device fallback.
- **Orientation.** Top-left origin, x right, y down, upright and unmirrored. Chart corner Y values in reading order are 16, 100, 160 and 210. The white F and six decimal digits show sequence modulo 1,000,000. Dark scenes use Y 16–28. `.dark` advances the counter and `.staticDark` holds the image at zero while timestamps advance. Mirroring belongs to preview presentation.
- **Lifecycle.** Call `TestFrameSource` serially. Start creates a session only from stopped. Repeated start cannot undo pause. Resume is explicit. Stop ends the session and prevents pulls until a new start. Drivers must discard stale results by session and keep user pause authoritative across external events.
- **Clock.** Sequence starts at zero. Each successful pull has PTS sequence/30 s and duration 1/30 s, independent of elapsed time. Pause and errors consume no ticks. Pair by (sessionID, sequence). A new session gets a new UUID, with reproducible pixels and timing. For real latency, instrument both ends on one monotonic host clock per [F0-04](reports/F0-04.md).
- **Memory and errors.** Each frame strongly owns an immutable-by-contract buffer. Retain through all CPU, GPU and analysis readers. Never retain a plane pointer outside a lock. Three outstanding buffers exhaust this source's pool. A fourth pull throws `.backpressure` until a reader releases storage. Count it separately from dropped callbacks. `.stopped`, `.paused`, `.unsupportedFormat` and `.coreVideo(status)` distinguish lifecycle, configuration and allocation or access failures. None authorizes a permission request.

## Production boundaries

| Owner | Current behavior and future test seam |
|---|---|
| SwiftUI host and [CameraModel](../../Sources/OpenOpal/CameraModel.swift) | Startup configures rendering, polls the feeder, checks extension replacement and connects the device. Exercise isolated functions with fake consent. Never use startup to query permissions. |
| [OpalBridge](../../Sources/OpalBridge/include/OpalBridge.h) and [OpalDevice](../../Sources/OpenOpal/Camera/OpalDevice.swift) | The C++ SDK owns borrowed NV12 planes for one callback. Swift copies rows before return and forwards a retained pixel buffer and latency. The trampoline currently discards capture host time. Future adapters should preserve session identity, negotiated format and clock provenance. |
| [BokehRenderer](../../Sources/OpenOpal/Render/BokehRenderer.swift) | Metal produces completed BGRA storage shared by preview and feeder. Vision and optional depth have independent leases. Capture generations fence stale results. Use `bash scripts/check-render.sh` to exercise real GPU pixels and conversion in isolation. |
| [Feeder](../../Sources/OpenOpal/VirtualCamera/VirtualCameraFeeder.swift) and [extension](../../Sources/OpenOpalCameraExtension) | Convert to 1920×1080 BGRA, stamp host time at send, then enqueue to the CMIO sink. The extension validates producer, session and timing. The converter test stops before enqueue. The launcher observes demand. |

F0-07 owns live capture policy. A future adapter may deliver frames by callback. Keep device capability, user intent, OS authorization, extension status and transport errors separate. Require explicit selection, reject stale replies, drop queued data on revocation and keep the physical microphone client-owned. See the [permission matrix](permissions.md) and [stock protocol](interoperability.md).
