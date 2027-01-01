# F0-10 · What Tecgraf IM's macOS capture fork teaches us about the C1

**Composer Research · [#38](https://github.com/caldofran/open-opal/issues/38) · [Main report](F0-10.md) · [CMIO property contract](F0-10-cmio.md) · [#39](https://github.com/caldofran/open-opal/issues/39)**

**Recommendation.** Keep AVFoundation video and a separate Core Media I/O (CMIO) control client as the stock candidate. Implement a small independent inventory in the host if authorized in a future issue. Do not add IM as a capture dependency or run its attribute utility for passive discovery. It starts video. The most useful evidence for the C1 is the fork's example of discovering native scalar properties on another USB camera. Its fixed attribute list can both miss a valid control and choose a control with the wrong meaning.

## Scope and evidence

The subject is the [lispnik fork](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/README.md#L166-L174) at `b47712c`, specifically its Objective-C++ Apple backend. [Tecgraf IM](https://www.tecgraf.puc-rio.br/im/en/home.html) is a broader imaging toolkit. Do not attribute this fork's camera support to every IM release. The fork's [optional build](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/CMakeLists.txt#L587-L650) links the IM library, AVFoundation, Core Media, Core Video, Foundation and Core Media I/O. [Capture defaults to off](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/CMakeLists.txt#L131). The reviewed control path uses Apple's public client APIs. It contains no direct UVC packet construction, DepthAI startup or C1-specific commands.

| Source | Supported conclusion | Boundary |
|---|---|---|
| [Implementation commit and reported measurements](https://github.com/lispnik/tecgraf-im/commit/c97ddb9a42b6b066cfc57379ff7185b2a554f3d3) | A Logitech BRIO reportedly exposed nine attributes, including a settable focus range of 0–255. The reported write/read/restore test used **brightness**, with a requested 25% reading back as 24.7%. | No reported AF transition, manual optical test, C1 or simultaneous audio measurement. The BRIO range cannot calibrate the C1. |
| [Build notes](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/BUILDING.md#L342-L380) | No controls were reported for the author's built-in and Continuity cameras. Results depend on the provider. | USB transport and UVC descriptors alone cannot predict publication by macOS. This repeats the same source, not a second replication. |
| [Test suite](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/test/test_capture.cpp#L345-L490) | Covers range arithmetic, clamping, invalid ranges, missing outputs and disconnected handles. | It does not establish a successful connected write. Even the [device-list tests](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/test/test_capture.cpp#L38-L78) enumerate cameras. None were run here. |
| [#36](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/docs/roadmap/reports/F0-08.md) | Stock UVC focus and processing bits and a UAC2 microphone were present together. | No physical C1 CMIO feature graph, write permission, optical response or sample continuity was measured. |

## Following one request through the fork

1. **Connection has side effects.** [The attribute utility](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/test/im_capture_grab.cpp#L103-L144) connects before listing values. [Connect](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L1446-L1498) checks video authorization and creates a capture session. [The authorization helper](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L1094-L1161) can request access and block the caller for up to 30 seconds waiting for the answer. [The output](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L1500-L1525) requests BGRA and a serial delegate. Video transport is distinct from CMIO property access.
2. **Resolve a control owner.** The [resolver](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L458-L504) enumerates CMIO devices and takes the first UID matching the selected AVFoundation identity. [The connection](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L1585-L1602) can succeed even without a match. It inventories controls before measuring frames. The [size check](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L1185-L1212) calls [startRunning](https://developer.apple.com/documentation/avfoundation/avcapturesession/startrunning%28%29), waits up to two seconds for a frame after startup, then stops the session if it started. This is a capture lifecycle change, with no demonstrated USB reboot. The timeout does not bound the synchronous startup itself.
3. **Discover candidate attributes.** [The inventory](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L596-L657) reads only the device's direct owned objects. Each must have a recognized class and a native range with maximum greater than minimum. It keeps the first matching object per name. The [per-handle list](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L1056-L1084) survives until disconnect. This call site runs once on connect. A [format change](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L1731-L1759) remeasures video without rebuilding that inventory.
4. **Read a percentage.** [Fixed reads](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L370-L399) check success and exact bytes used. [GetAttribute](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L986-L1011) reads a fresh native range and Float32 value, then [linearly normalizes and clamps](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L420-L456) to a percentage. This discards units and can mask out-of-range data. Ordered bounds alone do not reject infinities or a nonfinite input value. The listing step checks neither native-value readability nor writability.
5. **Attempt manual control.** [SetAttribute](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L1013-L1054) checks native-value writability, reads the range and maps percentage back to a native scalar. If automatic/manual is settable, the code requests manual mode. It ignores that request's result and proceeds to the scalar submission. If the check fails or the property is read-only, it still attempts the value. There is no confirmation that AF was disabled, no settling interval, no final value comparison and no rollback if the second operation fails.
6. **Reset is limited.** [ResetAttribute](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L948-L984) can request automatic mode. It cannot recover an arbitrary previous manual value or a factory default. A return code from [CMIOObjectSetPropertyData](https://developer.apple.com/documentation/coremediaio/cmioobjectsetpropertydata%28_%3A_%3A_%3A_%3A_%3A_%3A%29) does not establish that the asynchronous change took effect. Preserve the actual baseline separately.

The [author's metadata-only observation](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/BUILDING.md#L392-L404) must be distinguished from the utility's connection path. Do not infer a general TCC exemption. Keep the [permission policy](../permissions.md) and manual pause authoritative. Querying for controls must never start a session, request media authorization or trigger a retry.

## Implications for C1 settings

A static count of the [attribute table](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L314-L366) gives **20 names, 16 with a CMIO mapping, two allowing alternate classes**. Four names have no mapping. The [public attribute contract](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/include/im_capture.h#L220-L275) is percentage-oriented. The correspondence below follows the macOS 27.3 SDK, `CoreMediaIO/CMIOHardwareControl.h`, lines 109–161 and 196–221. Units refer to **absolute** properties. Native values remain device-specific.

| Setting | What the fork does | Independent #39 interpretation |
|---|---|---|
| Focus | Maps `CameraFocus` to `fcus` and requires a native range. | Inspect automatic/manual even if no position range exists. Check device **and input stream** owners. Distinguish an AF switch, hold, readable position and a reversible physical target. No distance or lens direction from a percentage. |
| Exposure time | One name accepts `xpsr` or `shtr`. | Keep exposure value (EV) and integration time (seconds) separate. Neither backlight compensation nor a brightness change establishes shutter control. |
| Gain | Maps a single gain class. | Absolute gain is in dB. Do not label it ISO or assume analog gain. |
| White balance | One name accepts `whbl` or `temp`. | The SDK describes `whbl` as white balance and `temp` as device temperature with undefined units. **Never send a white-balance adjustment to** `temp`. Preserve separate U/V controls if present. Verify Kelvin independently. |
| Sharpness | Recognizes a scalar sharpness class. | Test edge response with host sharpening disabled. A slider does not identify sensor or ISP ownership. |
| Noise reduction | Omitted from the fixed names along with power-line frequency. | Inventory `kCMIONoiseReductionControlClassID` (`s2nr`) and `kCMIOPowerLineFrequencyControlClassID` (`pwfq`) separately. Neither SDK symbol proves C1 support. Absence of a standard noise-reduction bit in #36 leaves the CMIO question open. |

**Order matters in the fork.** The loop visits objects first, skips names already assigned, and accepts primary or alternate class in one condition. Its comment about preferring the primary class is not enforced. Reversing the order of two valid objects can change the meaning of the same slider. The source also has no way to expose a mode-only or absolute-only feature through this native-range filter.

## Proposed handoff

- **Discovery.** Preserve owner, input direction, class, scope, element and variant. Reject ambiguous identity. Keep separate outcomes for no matching device, no published object, failed property query, absent range, unreadable value, read-only and settable. Invalidate the graph on device, stream or format changes. Do not retry by display name. Compare idle and intentionally active states only in separately approved sessions.
- **Test progression.** After #37 and an explicit reservation, keep AVFoundation, CMIO and UVC writers isolated. Start with read-only CMIO observations during the [AV focus-lock test](F0-10-lock.md). If a reversible CMIO trial is later approved, use one writer, listeners and fresh readback in the same generation. Confirm manual state before any position change. On mode failure, timeout, ambiguity or loss of identity, send no target. Do not replay a pending change on reconnect.
- **Recovery and audio.** Verify return to the original value and mode independently. Record frame-size changes and reset-to-auto separately from restoration. Follow the [shared protocol](../interoperability.md) with the same independent audio observer through every transition, including exit. Stop on access denial, microphone loss or disrupted samples. The fork's video-only session provides no audio qualification.

## Offline reproduction

Inspect the pinned sources as text only. In the table count each public name once, count nonzero primary classes, then nonzero alternates. Follow the two call sites for the size helper, the one for control discovery and the setter's two independent property submissions. Compare the SDK class comments with the table, especially white balance and exposure.

This original fixture isolates the ordering issue without loading a camera framework. All values and ownership assignments are invented. The direct-device list models the range filter before name matching. The independent view keeps mode and scalar evidence separate by class.

```sh
rtk python3 - <<'PY'
from collections import Counter
from itertools import permutations
from math import isfinite
if not __debug__:
    raise SystemExit('Run with assertions enabled')

# Invented properties on one device and its one input stream.
# owner, class, native range, readable mode, readable native scalar
rows = (("device", "xpsr", (-2, 2), False, True),
        ("device", "shtr", (1, 500), False, True),
        ("device", "temp", (1, 100), False, True),
        ("device", "whbl", (1, 200), True, True),
        ("stream", "fcus", None, True, False),
        ("device", "s2nr", (0, 4), False, True))
def listed(sequence):
    return [k for owner, k, bounds, _, _ in sequence
            if owner == "device" and bounds and bounds[1] > bounds[0]]
def scalar(bounds, readable):
    return bool(readable and bounds and all(map(isfinite, bounds))
                and bounds[0] < bounds[1])
first = Counter()
for order in permutations(rows):
    direct = listed(order)
    first[(next(k for k in direct if k in {"xpsr", "shtr"}),
           next(k for k in direct if k in {"temp", "whbl"}))] += 1
    assert "temp" in direct and "fcus" not in direct and "s2nr" in direct
    modes = {k for _, k, _, readable, _ in order if readable}
    values = {k for _, k, bounds, _, read in order if scalar(bounds, read)}
    assert modes == {"fcus", "whbl"}
    assert values == {"xpsr", "shtr", "temp", "whbl", "s2nr"}
assert len(first) == 4 and set(first.values()) == {180}
assert not listed([("device", "fcus", None, True, False)])
assert not scalar((0, 255), False)
assert not scalar((0, 0), True)
assert not scalar((0, float("inf")), True)
assert not scalar((float("nan"), 1), True)
print("720 orders checked", first)
PY
```

All **720** permutations passed. Each of four first-match combinations occurred 180 times. In half the orders, device temperature preceded white balance even though both were present. This demonstrates sensitivity to ordering. Actual device ordering and prevalence are unknown. The independent sets remained stable and retained a stream-owned mode-only focus feature. Separate Apple Clang C++17 syntax-only checks on arm64 and x86_64 confirmed the seven SDK class codes used here.

No IM build, utility, test suite, app, hardware enumeration, firmware access, vendor service, media capture or permission changes. The evidence is limited to public host sources, reports, SDK declarations and synthetic checks.
