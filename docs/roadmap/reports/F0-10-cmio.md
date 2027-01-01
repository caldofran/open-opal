# F0-10 · Direct Core Media I/O focus on the stock C1

**Composer Research · [#38](https://github.com/caldofran/open-opal/issues/38) · [Main report](F0-10.md) · [#39](https://github.com/caldofran/open-opal/issues/39) handoff**

**macOS provides a public route. C1 support remains unknown.** A client can inspect a published focus control and request changes to individually settable properties. The C1 has not been shown to publish that control, a readable automatic/manual flag or a writable lens target. Prioritize a read-only inventory of **both the device and its input streams**. If the driver exposes a usable control, test it as a separate path with AVFoundation delivering video and no direct USB writes.

## Where the control would live

[Apple's camera extension overview](https://developer.apple.com/videos/play/wwdc2022/10022/) distinguishes the Core Media I/O (CMIO) client C API from camera providers. The app can ask the existing provider about a physical device. No custom driver, extension installation, vendor service or firmware handoff is part of this design. [Open Opal's feeder](../../../Sources/OpenOpal/VirtualCamera/VirtualCameraFeeder.swift) targets our virtual camera. Its UID and sink must never select the lens controller.

```mermaid
flowchart LR
    Client["CMIO client in the host"] --> Device["Selected physical CMIODevice"]
    Device --> Stream["Input CMIOStream"]
    Device -. "possible owner" .-> Focus["Focus feature control"]
    Stream -. "possible owner" .-> Focus
    Focus -.-> Mode["Automatic or manual"]
    Focus -.-> Value["Native or absolute position"]
    Device --> Video["AVFoundation video"]
    Mic["Physical audio input"] --> Observer["Separate Core Audio observer"]
```

Dotted paths are candidates. A single control has one owner. The [#36 inventory](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/docs/roadmap/reports/F0-08.md) established UVC Camera Terminal focus bits and AVFoundation mode support. Its [AV reader](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/tools/OpalInventory.swift#L18-L23) did not enumerate CMIO control objects. Neither [flowtricks' UVC result](F0-10-focus.md) nor a successful [AVFoundation lock](F0-10-lock.md) would establish this route.

## Public evidence and its limits

| Source | Finding | Limit |
|---|---|---|
| [Tecgraf IM hardware report](https://github.com/lispnik/tecgraf-im/commit/c97ddb9a42b6b066cfc57379ff7185b2a554f3d3) | A Logitech BRIO reportedly exposed a settable focus range of 0–255. Two other camera sources returned no owned objects. The [backend](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L1024-L1053) uses separate automatic/manual and native-value properties. | The reported end-to-end write and restore was brightness. No verified BRIO lens movement or Opal result follows. The code proceeds without confirming the mode change. |
| [Camera Control](https://github.com/petercorke/camera-control/blob/1be533628aab747fff5b780010cb3f449662a7ee/CameraControl/UVCControlService.swift#L230-L255) and [property selection](https://github.com/petercorke/camera-control/blob/1be533628aab747fff5b780010cb3f449662a7ee/CameraControl/UVCControlService.swift#L340-L380) | Looks below direct children and considers both absolute and native scalars. Its [device lookup](https://github.com/petercorke/camera-control/blob/1be533628aab747fff5b780010cb3f449662a7ee/CameraControl/UVCControlService.swift#L309-L338) describes a wrapper with no controls as a possible discovery issue. | Treat the wrapper behavior as a third-party observation. Never select a second device by matching display names. |
| [Toucan's focus entries](https://github.com/brick-a-brack/toucan-camera-server/blob/303d0b1ab0099cba1aadd50ef958f2376a42caf4/src/backends/webcam_macos/bridge.m#L352-L361) and [table](https://github.com/brick-a-brack/toucan-camera-server/blob/303d0b1ab0099cba1aadd50ef958f2376a42caf4/src/backends/webcam_macos/bridge.m#L385-L390) | Maps absolute focus to a CMIO range read. Both focus entries leave the CMIO automatic write class unset. Its [write path](https://github.com/brick-a-brack/toucan-camera-server/blob/303d0b1ab0099cba1aadd50ef958f2376a42caf4/src/backends/webcam_macos/bridge.m#L1192-L1214) uses UVC and can synchronize AVFoundation. | This is not a CMIO-only focus write. Its [caching warning](https://github.com/brick-a-brack/toucan-camera-server/blob/303d0b1ab0099cba1aadd50ef958f2376a42caf4/src/backends/webcam_macos/bridge.m#L991-L1010) motivates testing stale readback after another API changes a setting. No C1-specific cache behavior is assumed. |

These are implementation comparisons only. No third-party code or hardware data was imported. No C1-specific public CMIO focus round trip was located in the reviewed material.

## Read-only discovery contract

Use the public macOS 27.3 SDK headers under `CoreMediaIO.framework/Headers`. The control's class identifies its purpose. Its runtime object ID identifies the recipient. The property selector identifies the field. These are three different values.

1. **Bind one physical source.** `CMIOHardwareSystem.h` defines `kCMIOHardwarePropertyDevices` and `kCMIOHardwarePropertyDeviceForUID`. The latter translates an opaque CMIO UID via `AudioValueTranslation`. Check the result against the current physical selection, USB transport, liveness and input stream. Do not assume that an AVFoundation identifier always resolves to a physical CMIO owner. Exclude virtual cameras and ambiguous matches. Keep identifiers local.
2. **Walk both ownership levels.** Read `kCMIOObjectPropertyOwnedObjects` on the device and on each relevant input stream. Cross-check `kCMIODevicePropertyStreams` and `kCMIOStreamPropertyDirection` (1 means input). Enumerate unfiltered for diagnostics and inspect the class and owner of each candidate. A class qualifier is optional. Do not use a class-keyed dictionary that overwrites duplicates. Preserve a mode-only candidate even without a position range.
3. **Identify the control.** Look for `kCMIOFocusControlClassID` (`fcus`), a feature control. Inspect the owning scope, element and variant to disambiguate. Access the control's own properties at global scope and main element. Do not send a feature selector to the device or assume the UVC terminal ID is a CMIO object ID.
4. **Report each property independently.** Check [existence](https://developer.apple.com/documentation/coremediaio/cmioobjecthasproperty%28_%3A_%3A%29), size, [read status and bytes used](https://developer.apple.com/documentation/coremediaio/cmioobjectgetpropertydata%28_%3A_%3A_%3A_%3A_%3A_%3A_%3A%29), then [settable query status and Boolean](https://developer.apple.com/documentation/coremediaio/cmioobjectispropertysettable%28_%3A_%3A_%3A%29). Validate array byte counts, typed sizes and values. A failed writability query leaves writability unknown even if the read succeeded. A property absent on the current object need not be absent on all routes or formats.
5. **Invalidate stale references.** `CMIOHardwareDevice.h` describes device-change and stream-list notifications. Discard cached objects, pending operations and listeners on reconfiguration, disconnect or generation change. A device UID can persist after a stream or control ID is invalid. No automatic reapplication on reconnect.

### Property matrix

Names below use the `kCMIOFeatureControlProperty` prefix in `CMIOHardwareControl.h`, especially lines 145–146 and 289–335. All C1 values, access flags and effects remain **unmeasured**.

| Property | SDK representation | Safe interpretation |
|---|---|---|
| `AutomaticManual` | UInt32, 1 automatic, 0 manual | Candidate AF switch. A manual state alone does not grant position control. |
| `OnOff`, `Tune` | Separate UInt32 states | Feature enablement and tuning have different semantics. Neither substitutes for AF mode. |
| `AbsoluteNative` | UInt32, 1 absolute, 0 native | Describes the value representation, independent of automatic/manual. Keep the existing representation. |
| `NativeValue`, `NativeRange` | Float32 and AudioValueRange | Driver-specific units. No implied integer step, near/far direction, normalized scale or DepthAI mapping. |
| `AbsoluteValue`, `AbsoluteRange`, `AbsoluteUnitName` | Float32, AudioValueRange, CFString | The CMIO focus class specifies **meters**. [UVC 1.1](https://www.usb.org/document-library/video-class-v11-document-set) §4.2.2.1.6 specifies millimeters for its own absolute focus value. Validate actual units and physical behavior independently. |
| `ConvertNativeToAbsolute`, `ConvertAbsoluteToNative` | Float32 in/out | Optional conversions. Validate finite outputs and round trips. No assumed linear calibration. |
| `NativeData`, `NativeDataRange` | Variable byte payloads | Opaque. Do not treat these as native scalars or guess a format. |

Mode and value can both occupy four bytes but have different types. Require exact typed data and a finite, nondegenerate matching range for a position trial. There is no generic focus default or step in this feature property list. The original verified state is required for restoration.

## How to decide whether direct control works

| Observed during an authorized trial | Result for Open Opal |
|---|---|
| No identifiable control after checking both owners | CMIO focus unavailable for this configuration. Record missing, inaccessible and ambiguous separately. Keep AVFoundation and standard UVC results independent. |
| Mode readable only | Use as optional corroboration during the [AV lock experiment](F0-10-lock.md). An OS mode report is distinct from a USB read and from optical evidence. |
| Mode settable, no usable settable position | Test reversible AF switching or hold only. No manual distance slider. |
| Position settable, mode read-only | Consider only if manual mode is already confirmed, stable and reversible. A separate AVFoundation transition would make this a mixed path. Never infer manual mode from a missing switch. |
| Both settable | Candidate for a CMIO-only focus trial. Qualify changes one at a time, with no competing AVFoundation or UVC focus writer. |

**A setter returning success is only submission.** `CMIOHardwareObject.h` lines 15–24 and 350–374 describe asynchronous changes. Register a [property listener](https://developer.apple.com/documentation/coremediaio/cmioobjectaddpropertylistenerblock%28_%3A_%3A_%3A_%3A%29) before the [change request](https://developer.apple.com/documentation/coremediaio/cmioobjectsetpropertydata%28_%3A_%3A_%3A_%3A_%3A_%3A%29). Capture baseline and generation. Ignore unrelated addresses in batched callbacks. Keep one operation outstanding. For a real change, wait within a predeclared deadline for a matching notification, then re-read the property on the same live control. A notification alone cannot attribute a change to this client. Record failures, timeouts, mismatches and optical results separately. Skip no-op writes. Never submit the lens target while manual mode remains pending.

**Trial order for #39.** After #37, reservation and explicit approval, keep the agreed AVFoundation-first and documented UVC trials separate. Add CMIO observation without a second writer. If capabilities justify an additional authorized CMIO trial, start from a fresh baseline with the same physical capture and mic observer. Verify manual mode, re-query position access and range, and attempt only a documented reversible change. Measure the settled position and near/far sharpness on fresh physical frames. Restore the original position where valid before restoring automation, verify renewed AF response, then remove listeners. Stop on failure or denial. Do not retry blindly, take exclusive device control, set hog mode, replace the UVC provider, reset permissions or switch backends automatically.

**Audio.** `kCMIODevicePropertyLinkedCoreAudioDeviceUID` can optionally identify a linked audio input. The synced variant also requires a shared clock. Absence of either property does not establish microphone loss. Neither proves sample delivery. Follow the [continuity protocol](../interoperability.md) before, through and after changes, including restoration and exit. Check input identity, format, sample positions, signal, reset flags and video freshness. The controller needs no microphone input. Do not publish identifiers.

## Reproducible offline evidence

The following original C++17 checks use SDK declarations and synthetic outcomes. Compile from standard input with Apple Clang. Repeat with `-arch x86_64`. No linking or CMIO calls occur.

```sh
rtk clang++ -std=c++17 -arch arm64 -mmacosx-version-min=14.0 -fblocks -fsyntax-only -x c++ - <<'CPP'
#include <CoreMediaIO/CMIOHardware.h>
#include <CoreMediaIO/CMIOHardwareControl.h>
static_assert(sizeof(UInt32) == 4 && sizeof(Float32) == 4);
static_assert(sizeof(AudioValueRange) == 2 * sizeof(Float64));
static_assert(kCMIOFocusControlClassID != kCMIOFeatureControlClassID);
static_assert(kCMIOFeatureControlPropertyAutomaticManual != kCMIOFeatureControlPropertyOnOff);
static_assert(kCMIOFeatureControlPropertyAbsoluteNative != kCMIOFeatureControlPropertyAutomaticManual);
static_assert(kCMIOFeatureControlPropertyNativeValue != kCMIOFeatureControlPropertyAbsoluteValue);

enum class Access { absent, unreadable, unknownWrite, readOnly, candidate };
constexpr Access classify(bool present, OSStatus read, UInt32 used, UInt32 expected,
                          OSStatus query, bool writable) {
    if (!present) return Access::absent;
    if (read || !expected || used != expected) return Access::unreadable;
    if (query) return Access::unknownWrite;
    return writable ? Access::candidate : Access::readOnly;
}
static_assert(classify(false,0,4,4,0,true) == Access::absent);
static_assert(classify(true,-1,4,4,0,true) == Access::unreadable);
static_assert(classify(true,0,2,4,0,true) == Access::unreadable);
static_assert(classify(true,0,4,4,-1,true) == Access::unknownWrite);
static_assert(classify(true,0,4,4,0,false) == Access::readOnly);
static_assert(classify(true,0,4,4,0,true) == Access::candidate);

enum class Result { stale, failed, pending, mismatch, matched };
constexpr Result observed(bool same, OSStatus submitted, bool notified,
                          bool freshRead, bool matches) {
    if (!same) return Result::stale;
    if (submitted) return Result::failed;
    if (!notified || !freshRead) return Result::pending;
    return matches ? Result::matched : Result::mismatch;
}
static_assert(observed(false,0,true,true,true) == Result::stale);
static_assert(observed(true,-1,true,true,true) == Result::failed);
static_assert(observed(true,0,false,true,true) == Result::pending);
static_assert(observed(true,0,true,false,true) == Result::pending);
static_assert(observed(true,0,true,true,false) == Result::mismatch);
static_assert(observed(true,0,true,true,true) == Result::matched);
CPP
```

Both architectures passed all 18 static assertions with the macOS 27.3 SDK. The model tests classification after an exact-address notification filter. At deadline, pending becomes unconfirmed. Matched only means matching readback. Separately, Swift type checking with warnings as errors for arm64 and x86_64 targeting macOS 14 accepted the seven property operations (presence, size, read, writability, listener registration, write and listener removal), focus selectors and linked audio properties.

**Scope.** No camera or audio enumeration, runtime CMIO calls, app launch, firmware access, vendor service, hardware test or permission change. This is source review and compile-time verification only.
