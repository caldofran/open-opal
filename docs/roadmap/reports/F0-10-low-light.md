# F0-10 · AVFoundation low-light video noise reduction on a stock C1

**Composer Research · [#38](https://github.com/caldofran/open-opal/issues/38) · [PR #41](https://github.com/caldofran/open-opal/pull/41) · handoff to [#39](https://github.com/caldofran/open-opal/issues/39).** Offline review of fork `081e32b`, [#36](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/docs/roadmap/reports/F0-08.md#L30) and macOS SDK 27.3. Extends the [CMIO strength analysis](F0-10-noise.md) and [architecture report](F0-10.md).

**Verdict — available in the SDK, unmeasured on the stock C1.** Apple documents a Boolean setting on a particular video connection. The reviewed public contracts neither promise support for USB webcams nor exclude external cameras. We found no published result for the physical C1 with this API and a video data output. Treat the option as unavailable to users until tested. The cheapest decisive negative result would be a complete, successful inventory with every physical format reporting false on the tested Mac. A positive format result only identifies a candidate.

## What previous observations can establish

The [passive inventory](https://github.com/caldofran/open-opal/blob/081e32bfccbbe65e1dded26cbf28689834b5761f/tools/OpalInventory.swift#L30-L50) asks about Portrait, Studio Light and Center Stage. It inserts formatted descriptions into a set. Two format objects with identical printed fields but different noise reduction support would collapse into one line. This is a risk of that representation. There is no evidence that the C1 actually has duplicates.

| Stock size at nominal 30 fps, 420v | Portrait and Studio Light in [F0-01](F0-01.md) | Low-light format support | Data connection support / enabled | Priority |
|---|---|---|---|---|
| 1920×1080 | Both advertised | Unknown | Unknown / unknown | First, matches the target and prior physical feed |
| 1280×720 | Both advertised | Unknown | Unknown / unknown | Second, client comparison if advertised for noise reduction |
| 2560×1440 | Neither advertised | Unknown | Unknown / unknown | Retain in passive inventory |
| 3840×2160 | Neither advertised | Unknown | Unknown / unknown | Retain in passive inventory |

- [F0-05](F0-05.md) measured 1,799 physical buffers in a minute at 1080p, 29.970 fps. This establishes video delivery only. The [probe](https://github.com/caldofran/open-opal/blob/081e32bfccbbe65e1dded26cbf28689834b5761f/tools/FrameProbe/main.swift#L36-L46) selects the first matching size and maximum rate. It [requests 420v and starts a session](https://github.com/caldofran/open-opal/blob/081e32bfccbbe65e1dded26cbf28689834b5761f/tools/FrameProbe/main.swift#L133-L166) without recording these flags. Do not execute it for inventory.
- The [USB evidence](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/docs/roadmap/reports/F0-08.md#L39-L49) describes UVC 1.1 and no named standard denoise control. An AVFoundation output feature need not be a USB control. Neither USB descriptors, CMIO `s2nr`, system effects nor the absence of one of them determines this answer.
- Apple API searches for `isLowLightVideoNoiseReductionSupported` and `automaticallyEnablesLowLightVideoNoiseReduction` with C1, UVC, external camera and video data output found generic documentation and SDK bindings. No per-model compatibility list or C1 observation surfaced. We cannot assign a reliable probability from these sources.

## Four distinct states

| Field | Public contract | Interpretation |
|---|---|---|
| F · [format support](https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/islowlightvideonoisereductionsupported) | Read-only on each `AVCaptureDevice.Format` | Preserve every object within the current inventory. A different active format invalidates a prior inference. |
| C · [connection support](https://developer.apple.com/documentation/avfoundation/avcaptureconnection/islowlightvideonoisereductionsupported) | Read-only and observable. Depends on active format, output and current configuration | Use the physical source and the actual [video data output](https://developer.apple.com/documentation/avfoundation/avcapturevideodataoutput) delivering sample buffers. A movie file, preview or virtual camera connection cannot qualify it. |
| A · [automatic policy](https://developer.apple.com/documentation/avfoundation/avcaptureconnection/automaticallyenableslowlightvideonoisereduction) | Defaults to true for movie file outputs. Automatic enablement occurs at configuration commit when supported in the single-output case | Read the actual policy on the data output. A can be true with C false and have no effect. This policy concerns configuration, not a reported ambient light threshold. |
| E · [enabled state](https://developer.apple.com/documentation/avfoundation/avcaptureconnection/islowlightvideonoisereductionenabled) | Observable Boolean on the connection | A true E says the feature is enabled. It cannot identify filter strength, scene-dependent activity, processor location or measurable benefit. Apple warns of additional power use. |

The SDK declares all four from macOS 27 in `AVFoundation.framework/Headers/AVCaptureDevice.h` lines 4140–4145 and `AVCaptureSession.h` lines 1275–1288. Guard the [macOS 14 deployment target](https://github.com/caldofran/open-opal/blob/081e32bfccbbe65e1dded26cbf28689834b5761f/project.yml#L5-L14) with runtime availability and build with an SDK that declares the names. Preserve ordinary stock capture on older systems.

**Platform limits.** Apple's general discussion mentions stabilization, automatic frame rate and maximum frame rate. The native macOS 27.3 SDK marks `activeVideoStabilizationMode`, `preferredVideoStabilizationMode`, `unsupportedCaptureOutputClasses` and the older device feature `isLowLightBoostSupported` unavailable. See `AVCaptureSession.h` lines 1213–1223 and `AVCaptureDevice.h` lines 2040 and 3704. Record stabilization as unobservable through those properties. Avoid porting an iOS preflight or conflating boost with denoising.

[Auto FPS](https://developer.apple.com/documentation/avfoundation/avcapturedevice/isautovideoframerateenabled) is separately available from macOS 15. Record both support and current setting. Lower cadence can improve exposure and mimic lower noise. The reciprocal of the **minimum frame duration** is the maximum rate. Inspect both active durations and delivered timestamps. While Auto FPS is enabled, assigning either duration can raise an exception (`AVCaptureDevice.h` lines 407–432 and 463–470). Do not reuse the probe's unconditional duration writes in discovery.

## Read-only interface sketch

This Swift example only declares functions. It assumes an already authorized, uniquely resolved physical device. No global discovery, session creation, start, delegate, write or permission request. Use a generation-local ordinal for candidates. Never persist it as device identity. A missing, ambiguous or mismatched connection returns unknown. [connection(with:)](https://developer.apple.com/documentation/avfoundation/avcaptureoutput/connection%28with%3A%29) takes the first match, so the example deliberately rejects more complex graphs.

```swift
import AVFoundation

@available(macOS 27, *)
func candidates(_ device: AVCaptureDevice) -> [(Int, Bool)] {
    device.formats.enumerated().map { ($0.offset, $0.element.isLowLightVideoNoiseReductionSupported) }
}

// Precondition: serialized access to a committed, single-source video path.
@available(macOS 27, *)
func snapshot(_ device: AVCaptureDevice, _ output: AVCaptureVideoDataOutput) -> [String: Bool]? {
    guard output.connections.count == 1,
          let c = output.connection(with: .video), c.output === output,
          c.inputPorts.count == 1,
          let input = c.inputPorts.first?.input as? AVCaptureDeviceInput,
          input.device === device else { return nil }
    let f = device.activeFormat
    return [
        "format": f.isLowLightVideoNoiseReductionSupported,
        "connection": c.isLowLightVideoNoiseReductionSupported,
        "automatic": c.automaticallyEnablesLowLightVideoNoiseReduction,
        "enabled": c.isLowLightVideoNoiseReductionEnabled,
        "pathEnabled": c.isEnabled, "pathActive": c.isActive,
        "autoFPSSupported": f.isAutoVideoFrameRateSupported,
        "autoFPS": device.isAutoVideoFrameRateEnabled
    ]
}
```

These reads are sequential. Serialize configuration on the session queue and bracket the sample with generation, input, active format, durations and output checks. Re-read after the outer [configuration commit](https://developer.apple.com/documentation/avfoundation/avcapturesession/commitconfiguration%28%29), on support or enabled-state changes and during the approved live window. Invalidate stale observations. [isActive](https://developer.apple.com/documentation/avfoundation/avcaptureconnection/isactive) describes the path's ability to consume data. It cannot prove fresh frame delivery.

## Staged decision for Imaging QA

Future work under the [interoperability protocol](../interoperability.md) after #36, [#37](https://github.com/caldofran/open-opal/issues/37), explicit resource approval and reservation. Keep one writer, no Composer or virtual source in the physical trial and no fallback to another camera, microphone, output type or backend.

1. **Format inventory only.** Without starting capture, record OS, host class, format ordinal, dimensions, subtype, frame rate ranges, F and Auto FPS support. Missing permission, no matching device, an empty list or a failed read leaves support unknown. If all F are false, stop here. Do not start video to confirm a negative. If only some are true, restrict subsequent checks to those exact candidates. A positive 720p result cannot qualify 1080p.
2. **Committed path.** During a separately approved video test, use one data output. Compare the selected and actual formats, requested and delivered pixel layouts, durations, A, E and C. Check format again after attaching the output. If F true and C false on a stable matching path, report unsupported for this configuration only. A missing path is inconclusive. If C true with F false or E true with C false, discard the inconsistent snapshot and investigate changes. Never force support by enabling automatic policy.
3. **Activation.** Confirm the path is active, enabled and delivering fresh frames. With C true and E false, report supported but disabled. With C and E true, report enabled on this path and measure independently. Record initial A and E. Setting E directly while A is true, or enabling E with C false, raises an Objective-C invalid-argument exception. Swift error handling cannot be relied on to recover. Require a stable, reversible baseline and test cancellation with fakes first.
4. **Controlled change only if authorized.** If A is true, disable automatic policy in a separate configuration step and confirm A, C and E again. Establish a new baseline if E changes. Compare E off and on with identical manual policy, C true, matched rate and no other changes. Recheck support before each mutation. Restore the original enabled state while manual if safe, then the original policy and verify both after commit. If the original pair cannot be reproduced safely, skip the change. On interruption or lost support, stop and report unresolved restoration. Never write to a replacement connection.
5. **Effect and release.** Apply the [noise, detail and motion protocol](F0-10-noise.md) at fixed moderate and dim illumination, including sham and restore. Report actual frame timing, exposure drift, detail, trails, resource use and paired latency where available. Observe the same physical microphone independently from ten seconds before video through ten seconds after exit. Record format, signal, missing samples, route, gaps, resets and host requests per transition. Stop on denial or audio failure, restore safely and release. Keep aggregate statistics only.

A quiet image with lower FPS, changes in exposure, repeated frames or a software filter cannot establish an isolated effect. Offer at most a configuration-specific Boolean if a reversible benefit and uninterrupted audio are verified. Preserve the user's automatic policy and avoid silently changing resolution to obtain support.

## Reproducible offline checks

With SDK 27.3, type-check the Swift block from standard input using `rtk swiftc -typecheck -warnings-as-errors -swift-version 6 -target arm64-apple-macos14.0 -`, then repeat for `x86_64-apple-macos14.0`. Both passed without linking or executing. Removing both availability annotations for an arm64 macOS 26 target produced five expected availability errors at the five low-light reads. A separate arm64 macOS 27 negative check referencing the four unavailable properties listed above produced four expected compiler errors.

The following synthetic classifier uses three-valued readings. Stable means the same committed configuration with a verified source and output. Live means an enabled, active path delivering fresh frames. Unknown A conservatively withholds a complete policy assessment. For known A, changing that field alone cannot prove a change in E.

```sh
rtk python3 - <<'PY'
from itertools import product

# Same display key, opposite synthetic support flags in either order.
for flags in [(False, True), (True, False)]:
    rows = [('1080p30 420v', flag) for flag in flags]
    assert len({key for key, _ in rows}) == 1
    assert {i for i, (_, flag) in enumerate(rows) if flag} == {flags.index(True)}

def assess(stable, fmt, conn, auto, enabled, live):
    if not stable or None in (fmt, conn, auto, enabled):
        return "unknown"
    if (conn and not fmt) or (enabled and not conn):
        return "recheck"
    if not fmt:
        return "format unavailable"
    if not conn:
        return "path unavailable"
    if not enabled:
        return "supported, disabled"
    return "on with delivery" if live else "on, delivery unverified"

count = 0
for stable, live in product((False, True), repeat=2):
    for f, c, a, e in product((False, True, None), repeat=4):
        result = assess(stable, f, c, a, e, live)
        assert (result == "on with delivery") == (
            stable and live and f is True and c is True and a is not None and e is True)
        if a is not None:
            assert result == assess(stable, f, c, not a, e, live)
        if not stable or None in (f, c, a, e):
            assert result == "unknown"
        count += 1
assert assess(True, True, False, True, False, True) == "path unavailable"
assert assess(True, False, True, False, True, True) == "recheck"
print(count, "snapshots and two orderings passed")
PY
```

All 324 synthetic snapshots and both ordering checks passed. These checks cover bookkeeping only. No device discovery or camera app, no firmware, no permission changes and no hardware reservation. Image effect, power, latency, microphone continuity, resets and recovery remain unmeasured. No automatic device SDK build was run.
