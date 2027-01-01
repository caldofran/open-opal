# F0-10 · Physical C1 focus during stock video on macOS

**Composer Research · [#38](https://github.com/caldofran/open-opal/issues/38) · [Main report](F0-10.md) · [#39](https://github.com/caldofran/open-opal/issues/39) handoff**

**Prioritize a Camera Terminal focus test.** [flowtricks/opal-app](https://github.com/flowtricks/opal-app/tree/6677ba41afe49defa52d87cfe7077ee1f757d07d) reports visibly different near and far focus during AVFoundation capture. The strongest instrumented success **started with autofocus already off**. The first experiment to isolate is how a fresh stock session enters manual mode. Neither an uninterrupted USB generation nor continuous physical microphone samples were established by that report.

This review covers public host-side source and reported behavior at `6677ba4`. No license grant for reuse was identified. The project discusses proprietary analysis elsewhere. Keep the behavioral evidence separate from implementation. Use the USB-IF and Apple contracts and independent measurements. No third-party code, calibration, vendor artifacts or device images were imported or run.

## Reconstructing the evidence

All rows are **the project's reports**, not our measurements. AF denotes Focus Auto. Raw values are historical observations, never suggested commands or universal bounds.

| Observation | Evidence | What it establishes |
|---|---|---|
| [Initial diagnostic](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/research/C1_ENUMERATION_AUDIT.md#L52-L56) with camera apps stopped | AF was on and reported GET only. Absolute reported GET and SET, disabled bit clear, range 0–255, step 3 and current 130. The request for 90 stalled. Restoration also stalled. A new read still returned 130. | A positive absolute capability flag did not suffice. The original value itself was off the advertised grid. |
| [Later bounded test](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/research/C1_ENUMERATION_AUDIT.md#L78-L80) | Initial position 142, AF already off. Reasserting off and requesting 90 returned 110. The author reports restoring 142 and AF off. | A different readback is consistent with clamping. One point cannot establish a lower limit. This test never had to change AF from on to off. |
| [Subsequent live capture](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/research/C1_ENUMERATION_AUDIT.md#L80) | Requests for 255 and 111 reportedly matched readback and gave visibly different focus. Both lie on the reported step grid. | Strongest evidence for a physical effect while streaming. There is no paired USB-generation or audio timeline. |
| [Installed app, build 11](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/research/RUNTIME_VALIDATION.md#L59) | Changing the distance slider reportedly moved focus without restarting capture. The tester restored Auto. | Additional visual evidence from the same project. Slider labels are not calibrated distance measurements. The starting AF state and intermediate transfers are missing. |

These observations support **mode dependence**. They do not isolate it. Earlier app activity, preview state, auto-mode history and timing differ. A stalled request does not prove a missing control. A visible change in a processed preview also needs confirmation on the physical feed with host blur and sharpening disabled.

## How the host separates focus from streaming

1. **Keep the video session running.** [StudioModel](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalApp/StudioModel.swift#L401-L410) selects the stock capture path separately from its direct backend. [CameraEngine](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalCore/CameraEngine.swift#L350-L358) uses an AVFoundation input. [External focus ownership](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalCore/CameraEngine.swift#L475-L492) suppresses its ordinary AVFoundation focus writes, preventing that settings loop from switching AF back on during a manual adjustment.
2. **Bind a separate control client.** [The model](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalApp/StudioModel.swift#L253-L278) waits for running capture and a preview, rechecks selection after a delay and expects one eligible USB candidate. [IOKit matching](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/C1API/StockC1Control.cpp#L72-L117) requires the selected local identity and rejects duplicate matches. The [descriptor parser](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/C1API/StockC1Control.cpp#L21-L36) finds the VideoControl interface and Camera Terminal in the active configuration. It checks bits D5 and D17 and requires a unique terminal. This is weaker than proving the selected video stream's complete terminal chain. Require an unambiguous binding and a fresh frame from the same connection in Open Opal.
3. **Use the control pipe.** The production client explicitly negotiates [IOUSBDeviceInterface182](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/C1API/StockC1Control.cpp#L90-L101). It uses [DeviceRequestTO](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/C1API/StockC1Control.cpp#L136-L149) on endpoint zero with finite timeouts, an interface recipient, a terminal ID, a selector and exact transfer counts. The [standalone test helper](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/scripts/c1-uvc-focus.cpp#L103-L112) instead uses DeviceRequest. The control messages do not travel over the video stream, the [Extension Unit](F0-10-xu.md), a vendor bulk interface or [XLink](F0-10-xlink.md).
4. **Read mode and range.** The [production initializer](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/C1API/StockC1Control.cpp#L164-L181) requires readable and writable absolute focus with D2 clear, but only readable AF. It caches the absolute range, step, position and AF state. It restricts the range to a C1 assumption and does not apply the reported step to manual targets. Neither decision is portable.
5. **Resolve mode before position.** The [diagnostic exception](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/scripts/c1-uvc-focus.cpp#L172-L180) allows a mode change with readable AF even when SET is not advertised. Its [special path](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/scripts/c1-uvc-focus.cpp#L204-L217) reasserts AF off and checks that it reads off. The [production path](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/C1API/StockC1Control.cpp#L296-L323) changes mode only when its cache says AF is on. The [mode helper](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/C1API/StockC1Control.cpp#L254-L258) verifies the new state. It then writes the absolute target and reads position and mode. Success from that function does **not** require equality with the target or confirm the final mode is still manual. This is the project's compatibility exception, outside #39's documented-control baseline.
6. **Keep USB off the frame path.** [Swift scheduling](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalApp/StockC1FocusController.swift#L120-L169) waits 25 ms for slider changes, retains the latest target and limits concurrent position work. [A serial worker](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalApp/StockC1FocusController.swift#L339-L355) and [invalidation before close](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalApp/StockC1FocusController.swift#L450-L483) limit stale work. [The model](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalApp/StudioModel.swift#L164-L183) adopts actual readings initially and can reapply saved settings later. Open Opal should start observationally and require explicit intent before any change.

**Why a restart is avoidable in principle.** The focus operation targets a control on the current video function. The reviewed open, focus and [close](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/C1API/StockC1Control.cpp#L421) paths contain no device reset, boot, configuration selection, interface detach or capture restart. That source finding is narrower than proving uninterrupted hardware operation. The app also has a [separate startup retry](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/OpalApp/StudioModel.swift#L390-L399). Count fresh frames and session changes independently.

### Two integration hazards

**Non-seizing still means exclusive device open.** Apple's [device interface](https://developer.apple.com/documentation/iokit/iousbdeviceinterface182) and macOS 27.3 SDK `IOKit/usb/IOUSBLib.h` distinguish three operations. `USBDeviceOpen` seeks an exclusive device-level link and can fail if busy. `USBDeviceOpenSeize` can ask an existing owner to close. Flowtricks uses the former. Device-level ownership and streaming-interface ownership are different. `DeviceRequestTO` can be attempted without an open, subject to state-change restrictions. For [our proposed non-exclusive path](F0-10-revive.md), stop on a busy, denied or not-open result. Do not escalate to seizure or change configuration. The project's [entitlements](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Config/App.entitlements#L7-L18) include sandbox, USB, camera and audio input. They establish neither microphone use by focus control nor continuous audio.

**A failed mode change can leave uncertain state.** In the [manual setter](https://github.com/flowtricks/opal-app/blob/6677ba41afe49defa52d87cfe7077ee1f757d07d/Sources/C1API/StockC1Control.cpp#L303-L315), the AF change occurs before the recovery block. A successful mode transfer followed by a failed verification can leave manual mode active. Later failures trigger best-effort AF recovery only if it was previously on. The worker may return both an error and a fresh reading. An observed reading is not an applied-setting confirmation. Install recovery handling before the first change, invalidate cached state on errors and track restore success separately. Never issue stale recovery writes after disconnect, pause or identity change.

## Independent contract for #39

[UVC 1.1](https://www.usb.org/document-library/video-class-v11-document-set) §§4.2, 4.2.2.1.6 and 4.2.2.1.8, tables 4-3, 4-14 and 4-16, and appendix A.9.4 explain the contradiction. [#36](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/docs/roadmap/reports/F0-08.md) saw both bits and AVFoundation continuous focus and lock. No class request was measured there.

| Control | Camera Terminal advertisement | Selector and value | Rule |
|---|---|---|---|
| Focus Auto | D17 | 0x08, one-byte Boolean | When implemented, SET is mandatory under UVC 1.1. The published GET-only result conflicts with that expectation. Record the discrepancy. Do not override the reported capability. |
| Focus Absolute | D5 | 0x06, two-byte little-endian unsigned value | SET is optional and automatic focus can prevent manual adjustment. Read AF itself even with D2 clear. UVC specifies millimeters. The observed range and behavior require independent calibration before presenting physical distances. |

**Proposed discriminator, unmeasured.** [AVFoundation locked focus](https://developer.apple.com/documentation/avfoundation/avcapturedevice/focusmode-swift.enum/locked) holds the current lens position. [Configuration locking](https://developer.apple.com/documentation/avfoundation/avcapturedevice/lockforconfiguration()) only arbitrates access to settings. Native macOS does not expose the custom lens-position setter in the reviewed SDK. Whether setting the supported locked mode changes the Camera Terminal's AF reading is the key open question. Flowtricks suppresses this AVFoundation writer on its stock path. The following is an independent proposal.

| Stage for a separately authorized trial | Measurement and stop rule |
|---|---|
| Fresh baseline | After #37, reservation and consent, isolate a stock session with no prior Composer setup writes. Use the [interoperability protocol](../interoperability.md). Start the physical audio observer before video. Record AF, focus, support flags, bounds, defaults and stream generation after fresh frames. Treat a manual initial state separately. |
| AVFoundation only | If supported and reversible, compare continuous focus with a deliberate lock and restoration. Hold the configuration lock briefly, release it before waiting, and verify a near/far target. No USB writes. |
| Correlate mode | In a separate controlled run, compare read-only UVC snapshots before and after the AVFoundation lock, then after restoration. Use one controller with serialized phases. If AF stays on, cannot be read, or reverts, record lock-only or inconclusive. Do not force AF off. If UVC explicitly supports AF writes, evaluate that route separately from AVFoundation. |
| Manual candidate | Only after repeatable AF-off confirmation, re-read capabilities, current position and bounds. Require valid, reversible values on a verified grid. An off-grid original such as the reported 130 or 142 blocks the conservative test until restoration is understood. No inferred clamp or borrowed calibration. |
| Effect and recovery | For a separately approved reversible step, measure the requested value, immediate and settled readback, AF state, an independent change in near/far chart sharpness and restoration. Keep exposure, framing, processing and lighting constant. Mark a mismatch separately even if focus moves. On uncertain state stop, never retry blindly and report incomplete restoration. |
| Audio and video | Track USB generation, video interruptions and frame timestamps alongside the same physical microphone's sample positions, route, format, controlled signal and callback timing through restoration and exit. Fail on loss, reset or route substitution. Report unavailable measurements as unmeasured. No microphone request by the video host. |

### Offline verification

The following original decision model operates on invented snapshots. It deliberately withholds asynchronous, auto-updating and inconsistent states. A candidate still requires authorization, device binding, independent observation and a recovery plan. This is neither a driver nor a device test.

```sh
rtk python3 - <<'PY'
from dataclasses import dataclass, replace

@dataclass(frozen=True)
class Snapshot:
    same_session: bool = True
    fresh: bool = True
    paused: bool = False
    auto: int = 0
    auto_info: int = 1
    absolute_info: int = 3
    minimum: int = 12
    maximum: int = 72
    step: int = 4
    original: int = 32
    target: int = 48
    restoration_known: bool = True

def assess(s):
    if s.paused or not s.same_session or not s.fresh:
        return "discard"
    if s.auto_info not in (1, 3) or s.auto not in (0, 1):
        return "unknown mode"
    if s.auto:
        return "mode first"
    if s.absolute_info != 3 or not s.restoration_known:
        return "hold"
    if not (0 <= s.minimum < s.maximum <= 65535 and s.step > 0):
        return "range"
    for value in (s.original, s.target):
        if not s.minimum <= value <= s.maximum or (value - s.minimum) % s.step:
            return "range"
    return "unchanged" if s.original == s.target else "candidate"

cases = [
    ("candidate", {}), ("candidate", dict(auto_info=3)),
    ("discard", dict(same_session=False)), ("discard", dict(paused=True)),
    ("discard", dict(fresh=False)), ("unknown mode", dict(auto=2)),
    ("unknown mode", dict(auto_info=0)), ("mode first", dict(auto=1)),
    ("mode first", dict(auto=1, auto_info=3)), ("hold", dict(absolute_info=1)),
    ("hold", dict(absolute_info=7)), ("hold", dict(absolute_info=19)),
    ("hold", dict(restoration_known=False)), ("range", dict(step=0)),
    ("range", dict(minimum=80)), ("range", dict(original=31)),
    ("range", dict(target=49)), ("range", dict(target=76)),
    ("unchanged", dict(target=32))
]
for expected, changes in cases:
    if assess(replace(Snapshot(), **changes)) != expected:
        raise SystemExit("Unexpected decision")
print(len(cases), "synthetic cases passed")
PY
```

All **19** cases passed. Separately, Apple Clang in C++17 syntax-only mode accepted the 182 timed-method type and completion-count field. Swift type checking for arm64, macOS 14 deployment target and SDK 27.3 accepted the supported-mode check, configuration lock, locked-mode assignment and unlock. No executable was run against a device. No app, hardware, firmware, private service, permission change or media capture was involved.
