# F0-10 · Does AVFoundation focus lock switch the C1 to manual UVC focus?

**Composer Research · [#38](https://github.com/caldofran/open-opal/issues/38) · [Main report](F0-10.md) · [#39](https://github.com/caldofran/open-opal/issues/39) handoff**

**Plausible, unverified.** On macOS, AVFoundation can request that a supporting camera hold its current focus. The C1 advertised that option. No reviewed public contract or C1 observation establishes that this request clears UVC Focus Auto, keeps it off after configuration access is released, or permits an independent Focus Absolute write. Keep **hold current focus**, **manual mode observed** and **position control verified** as separate results.

## What makes the hypothesis plausible

[UVC 1.1](https://www.usb.org/document-library/video-class-v11-document-set) §2.3.3 describes how leaving automatic focus retains the last focus setting. This is a natural way to implement [AVFoundation locked focus](https://developer.apple.com/documentation/avfoundation/avcapturedevice/focusmode-swift.enum/locked). A successful transition could therefore cause **no immediate visible change**. To demonstrate a hold, challenge focus after locking and compare with a continuous-AF baseline. To demonstrate manual positioning, a later independent target must move the focal plane.

| Layer | What it can tell us | What remains unknown |
|---|---|---|
| [#36 inventory](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/docs/roadmap/reports/F0-08.md) and [reader](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/tools/OpalInventory.swift#L18-L23) | One C1 reported continuous AF and lock support. Its Camera Terminal advertised absolute, relative and automatic focus. | The reader calls the mode support predicate. It never sets a mode or observes a corresponding UVC transition. These observations are from the same project and do not provide independent replication. |
| [Configuration lock](https://developer.apple.com/documentation/avfoundation/avcapturedevice/lockforconfiguration%28%29) and [release](https://developer.apple.com/documentation/avfoundation/avcapturedevice/unlockforconfiguration%28%29) | A short exclusive period for changing hardware settings. Release allows subsequent changes. | Neither operation specifies a lens target or a USB transaction. Release need not revert the mode, but persistence must be measured. Holding the lock can affect other clients. |
| [Focus mode](https://developer.apple.com/documentation/avfoundation/avcapturedevice/focusmode-swift.property) and [adjusting state](https://developer.apple.com/documentation/avfoundation/avcapturedevice/isadjustingfocus) | Observe actual mode changes and whether an AF scan is happening. Record initial state, notifications and fresh samples. | An idle continuous-AF controller also reports no scan. A single false reading, a setter returning or a cached mode cannot establish manual control. One-shot autofocus can end in locked mode independently. |
| Camera Terminal Focus Auto, D17, selector 0x08 | A successful one-byte current-value read reports 1 for automatic and 0 for manual. | Even a stable zero says nothing about write access to the **separate** absolute control. A short, failed or stale read is unknown. |
| Camera Terminal Focus Absolute, D5, selector 0x06 | Current position and bounds use two-byte little-endian values. Readback can track automatic changes too. | UVC §§4.2.2.1.6 and 4.2.2.1.8 make absolute SET optional. While AF is active, manual focus requests can be ignored. Do not infer a writable lens from a readable position. |

**The strongest C1 lead does not test the bridge.** In [flowtricks' measurements](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/research/C1_ENUMERATION_AUDIT.md#L52-L56), AF was on and advertised GET only even though UVC requires SET for implemented Focus Auto. Absolute focus reported GET and SET with its disabled flag clear, yet the change stalled. The [later trial](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/research/C1_ENUMERATION_AUDIT.md#L78-L82) began with AF already off. Its stock [model](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalApp/StudioModel.swift#L401-L409) and [capture engine](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalCore/CameraEngine.swift#L488-L492) deliberately suppress AVFoundation focus changes. See the [focus audit](F0-10-focus.md) for the readback and recovery limits. Neither the GET-only exception nor any proprietary calibration is part of this proposal.

**Independent comparison.** Chromium's [macOS photo option path](https://github.com/chromium/chromium/blob/5e77c7ff9cc4282da848d8ceda060956b93fe277/media/capture/video/apple/video_capture_device_apple.mm#L195-L200) calls a [feature-gated UVC implementation](https://github.com/chromium/chromium/blob/5e77c7ff9cc4282da848d8ceda060956b93fe277/media/capture/video/mac/uvc_control_mac.mm#L511-L526) that handles automatic mode and absolute distance separately. It illustrates the separation in an AVFoundation application. It supplies no C1 result and no evidence that Apple implements locked mode through that route.

## A discriminating test for #39

**Future plan only.** After #37, explicit consent and reservation, follow the [interoperability protocol](../interoperability.md). One controlling process, one physical camera, no prior app applying a preset, no reconnect, no virtual or fallback input. Keep the independent physical microphone observer running for ten seconds before video through ten seconds after exit. Pin format, lighting, processing and framing. Follow [F0-04](F0-04.md) for timing. Log relative times and aggregates only.

1. **AVFoundation alone.** Confirm both modes are supported on the active input. Save the original mode. On fresh physical frames, verify a repeatable near/far response under [continuous autofocus](https://developer.apple.com/documentation/avfoundation/avcapturedevice/focusmode-swift.enum/continuousautofocus). Use fixed near and far detail patches, alternating the dominant central target. Check sharpness in both patches, with digital blur and sharpening disabled. Repeat with a short configuration lock and release **without a mode change**, then with locked focus and after restoration. If continuous AF does not respond, apparent stability under lock is inconclusive.
2. **Paired observation in a separate run.** Repeat the same sequence with read-only standard UVC observation. The only focus writer is AVFoundation. Do not hold its configuration lock while waiting for frames, polling, or doing USB I/O. Use the same non-seizing observation path and timing throughout, including the control condition. Do not escalate if access is busy or requires exclusive USB open. Abort on denial, loss of identity, unexpected writer, missing audio or interruption.
3. **Manual positioning is a separate trial.** Only consider it after reproducible mode correlation, optical hold and successful restoration. A new approved run must revalidate all preconditions. No UVC Focus Auto write is needed to test the bridge.

### Paired observations

Collect the actual mode and a complete fresh AF read for each phase. Bracket every USB read with AV mode and connection checks. Reject a sample spanning a change. Use predeclared settling and timeout windows based on the baseline, not a single fixed sleep. Review intermediate notifications and reversions even if the table appears to pass.

| Phase | Action or check | Expected AV mode | UVC AF if the hypothesis holds |
|---|---|---|---|
| A | Fresh continuous baseline, record natural response | Continuous | 1 |
| S | Acquire and release configuration access only, then challenge again | Continuous | 1 |
| L1 | Assign locked mode under configuration access, release and settle | Locked | 0 |
| L2 | Check persistence on later fresh frames, with no writer | Locked | 0 |
| T | Change target dominance while the original detail patches remain visible | Locked | 0 |
| R | Restore the continuous baseline and verify renewed AF response | Continuous | 1 |

If the original mode differs from the continuous baseline, restore and verify it separately. A device initially in manual mode can inform a manual-only study. It cannot establish an on-to-off transition. Repeat complete reversible cycles with near and far starting planes. Match both timing and read frequency in the control condition. Any failed restoration stops the series.

| Observed outcome | Interpretation and next decision |
|---|---|
| AV locked, AF stays 1 | No UVC mode transition observed. Report an optical hold only if the chart supports it. No absolute write. |
| AF drops during the control phase, switches late or returns to 1 under lock | Confounded or unstable. Retain the timing and stop. No repeated writes to force persistence. |
| AF follows 1 → 0 → 1 but the lens keeps tracking | Mode correlation only. Check device binding, actual source, frame freshness and optical confounders. |
| Mode pattern and optical hold both repeat, recovery verified | Candidate for independent position validation. No evidence yet of a writable target or the exact USB messages sent by macOS. |
| UVC unavailable or ambiguous | USB result unmeasured. An AV-only hold can still be useful. Never substitute a Core Media I/O property for the missing USB evidence. |

**Position gate.** Immediately before any later authorized step, verify the same device generation, AF off, fresh absolute GET and SET flags, automatic-disable bit clear, valid current position, range, step and a reversible original value. Stop on unknown timing, a contradictory grid or a read-only control. Use one documented in-range change. Compare command, settled readback, both chart patches and return to baseline. A clamped response, a moving AF loop, a target that snaps back, or a stale readback needs its own outcome. Restore the original manual value while still manual where applicable, then restore automation. Do not convert an uncalibrated value to distance. No capability override, vendor selectors, XLink or automatic retry.

**Audio is independent.** For every phase record route, format, sample positions, missing frames, reset flags, controlled signal and maximum callback gap against a matched baseline. A late callback alone does not prove a gap in samples. Require the same physical input, uninterrupted samples and fresh video through recovery. Never request microphone access from the focus controller. A successful mode pattern alone cannot pass audio.

## Optional corroboration from Core Media I/O

The public macOS 27.3 SDK declares `kCMIOFocusControlClassID` and `kCMIOFeatureControlPropertyAutomaticManual` in `CoreMediaIO/CMIOHardwareControl.h`. The latter represents automatic (1) or manual (0) as UInt32. `CMIOHardwareObject.h` describes class-filtered owned objects. In a separately approved read-only observation, use only a uniquely matched physical source, check [property existence](https://developer.apple.com/documentation/coremediaio/cmioobjecthasproperty%28_%3A_%3A%29) and returned size, and mark absent controls unavailable. Do not take device ownership or write properties. The C1 has not been shown to expose this object. CMIO and AVFoundation may share driver state. Agreement is corroboration within macOS, not an independent hardware measurement.

## Reproducible offline checks

**SDK.** With macOS SDK 27.3, `rtk swiftc -typecheck -warnings-as-errors` targeting `arm64-apple-macos14.0` and `x86_64-apple-macos14.0` accepted the support checks, configuration access, locked assignment, mode key path, adjusting state and CMIO identifiers above. In separate arm64 negative checks, native macOS rejected `lensPosition`, `isLockingFocusWithCustomLensPositionSupported` and `setFocusModeLocked(lensPosition:completionHandler:)` as unavailable. See SDK `AVFoundation/AVCaptureDevice.h` and [Apple's focus API](https://developer.apple.com/documentation/avfoundation/capture-device-focus). These were compile-only checks. No executable interacted with AVFoundation or CMIO.

**Synthetic classifier.** C and L denote actual continuous and locked mode. AF values are independent observations in phase order. Set the validity flags from the full timeline, never infer them from six snapshots. This model checks only one cycle of mode correlation. It cannot authorize a write, grade optics, establish causation or pass audio.

```sh
rtk python3 - <<'PY'
def interpret(av, af, *, same=True, fresh=True, restored=True):
    # A and S, two settled lock samples, a target challenge, then R.
    if not same or not fresh:
        return "invalid session"
    if not restored:
        return "recovery unverified"
    if len(av) != 6 or len(af) != 6 or set(av)-set("CL") or set(af)-set("01"):
        return "incomplete"
    if av != "CCLLLC":
        return "AV mode not sustained"
    if af[0] == "0":
        return "already off"
    if af[-1] != "1":
        return "recovery unverified"
    if af[1] != "1":
        return "sham changed"
    if af[2:5] == "000":
        return "correlated"
    if af[2:5] == "111":
        return "AF still on"
    return "unstable"

cases = [
    ("CCLLLC", "110001", {}, "correlated"),
    ("CCLLLC", "111111", {}, "AF still on"),
    ("CCLLLC", "000000", {}, "already off"),
    ("CCLLLC", "100001", {}, "sham changed"),
    ("CCLLLC", "110011", {}, "unstable"),
    ("CCLLLC", "111001", {}, "unstable"),
    ("CCLCLC", "110001", {}, "AV mode not sustained"),
    ("CCLLLC", "110000", {}, "recovery unverified"),
    ("CCLLLC", "11?001", {}, "incomplete"),
    ("CCLLLC", "11001", {}, "incomplete"),
    ("CCLLLC", "110001", dict(fresh=False), "invalid session"),
    ("CCLLLC", "110001", dict(same=False), "invalid session"),
    ("CCLLLC", "110001", dict(restored=False), "recovery unverified")
]
for av, af, flags, expected in cases:
    if interpret(av, af, **flags) != expected:
        raise SystemExit("Unexpected classification")
from itertools import product
positive = []
for av in map("".join, product("CL", repeat=6)):
    for af in map("".join, product("01", repeat=6)):
        if interpret(av, af) == "correlated":
            positive.append((av, af))
if positive != [("CCLLLC", "110001")]:
    raise SystemExit("Unexpected positive traces")
print(len(cases), "cases and 4096 complete pairs passed")
PY
```

All 13 selected cases and 4,096 complete binary pairs passed. Only the specified pair qualified with valid session flags. This verifies the decision rule by construction. No hardware, firmware, app launch, media, USB requests, service calls or permission changes were involved.
