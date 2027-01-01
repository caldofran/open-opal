# F0-10 supplement · What Opal C1 Revive establishes about UVC

**Composer Research · [#38](https://github.com/caldofran/open-opal/issues/38) · [Main report](F0-10.md)**

**Recommendation for [#39](https://github.com/caldofran/open-opal/issues/39).** Test a non-exclusive IOKit control path alongside AVFoundation video. Start with standard VideoControl reads and a separately authorized audio observer. All 14 controls in OpalMini correspond to bits in the [#36 passive inventory](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/docs/roadmap/reports/F0-08.md). Three critical manual controls can legally be read-only under UVC 1.1. No successful C1 write, physical effect or continuous audio follows from this comparison.

## Evidence boundary

Reviewed the public [Opal C1 Revive README](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/README.md#L54-L69), OpalMini Swift source, build metadata and published observations at `94b86dc`. No license grant was identified in the repository root or README. Use this review to identify tests. Implement independently from the [USB-IF UVC 1.1 specification](https://www.usb.org/document-library/video-class-v11-document-set), Apple SDK contracts and our own observations. No Revive code, assets or device artifacts were imported. No vendor binary internals, firmware tools or private interfaces are needed for this proposal.

**Correction to the Composer hypothesis.** Revive's [notes](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/NOTES.md#L36) attribute the UVC XPC service to Tadpole. Its [README](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/README.md) suggests a C1 restart into another pipeline. These are third-party claims with no matching process or continuity trace for our build. Lower confidence in attributing the C1 to that service. Test for removal from *before* Composer launch in [#37](https://github.com/caldofran/open-opal/issues/37). An uninterrupted observer would challenge a disruptive transition. Neither result identifies the responsible XPC process. A successful independent UVC implementation would remain useful regardless of Composer's choice.

## How OpalMini separates control and video

| Stage | Public source observation | Implication for the fork |
|---|---|---|
| Selection | [Discovery and plug-in](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L40-L62) take the first matching USB host device, obtain an IOKit device user client through a plug-in and query a device interface. [Preview](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L267-L300) independently picks an external video device by name substring and requests 720p when possible. | Neither first match nor similar names establish a shared physical target. Reject ambiguous identity. Bind the selected AVFoundation device and USB topology to one local connection generation. |
| Control | [Request path](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L64-L85) uses synchronous `DeviceRequestTO` on the default control pipe with two 500 ms timeout fields. No explicit device open, interface seizure, configuration switch or DepthAI boot appears in this path. | The OS can retain its streaming drivers in this design. Whether macOS allows each request and whether streaming survives must be measured. A timeout is a transport result, never a new privacy decision. |
| Addressing | [Device assumptions and controls](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L10-L36) hard-code VideoControl interface 1, Camera Terminal 1 and Processing Unit 3. | #36 corroborates the interface position and topology for one configuration. Derive entity IDs from descriptors on every connection. Verify the streaming terminal link and trace sources to the camera. Reject a missing, cyclic or ambiguous chain. |
| State | [Refresh and update](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L91-L146) perform synchronous requests on the main actor, attempt saved writes before discovery of supported values, default to 50 Hz on first use and prefer saved settings over device reads. [Notifications](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L162-L191) can trigger another delayed application. | Keep UI intent, requested values, actual readback and measured effects separate. No write on launch, menu open or reconnect. Use a serialized worker, bounded timeouts and stale-result rejection. |
| Access | [Entitlements](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.entitlements) and [usage description](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/Info.plist) cover the camera. The preview creates a video input. | No audio observer or client delivery evidence in that path. A camera entitlement cannot establish permission for a USB operation. Follow the [fork permission matrix](../permissions.md). |

### Two reasons to validate the transport independently

1. **Interface version.** The [UUID and query](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L13-L16) correspond to `kIOUSBDeviceInterfaceID100`. The macOS 27.3 SDK's `IOKit/usb/IOUSBLib.h` aliases the unversioned structure to 942 but the unversioned ID to 100. It documents the timed method from [182](https://developer.apple.com/documentation/iokit/iousbdeviceinterface182) onward. A cast does not negotiate that version. This is a contract mismatch, with runtime behavior unmeasured. Use an explicit matching ID/type pair as in the [#36 reader](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/tools/StockInventory/main.cpp#L59-L76). Check the query result and pointer. The header allows a request without opening the device, with caveats for state changes. If access requires exclusivity, report a blocker and stop.
2. **Completion and readback.** Revive checks the return code without checking the actual byte count. A short read into a zero-filled buffer can produce a plausible value. Preserve the IOKit status and require the expected transfer length (`wLenDone`, SDK `IOKit/usb/USB.h`). A successful transfer only acknowledges transport. The [model](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L115-L136) even flags unexpected zero readback for sharpness and anti-flicker. Treat both as disputed until independently reproduced.

### Why the supplied self-test cannot qualify a control

The [build script](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/build.sh#L13-L16) uses `-O`. In the [self-test](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L194-L207), the trial saturation write and comparison, plus the final verification, are inside Swift [assertions](https://developer.apple.com/documentation/swift/assert%28_%3A_%3Afile%3Aline%3A%29). That build skips their conditions. The separate write of the original value remains, and the success message can still print. **The test is neither read-only nor evidence of a successful round trip.** In a debug build a failed check could abort before restoration. A fixed probe value does not establish a safe range. Use explicit error checks, record every result and schedule restoration before the first authorized change.

## Independent control specification for #39

Use the main UVC 1.1 document, sections 3.7, 4.2, 4.2.2.1, 4.2.2.3 and appendices A.8–A.9.4/A.9.5. CT denotes Camera Terminal and PU Processing Unit. D numbers are **descriptor bitmap positions** from #36. Selectors are hexadecimal **control selectors within an entity**. Types are little-endian payload integers. The SET column describes the standard for an implemented control. Every actual C1 result is unmeasured.

| Control | Entity and bit | Selector | Type | SET_CUR under UVC 1.1 | Test interpretation |
|---|---|---|---|---|---|
| Autofocus | CT D17 | 08 | u8 | Required | Boolean. Confirm off before a manual trial. |
| Absolute focus | CT D5 | 06 | u16 | Optional | Target distance in mm per spec. Verify near/far response before labeling units. No DepthAI position conversion. |
| Exposure mode | CT D1 | 02 | u8 | Required | GET_RES gives a supported mode mask. Select exactly one supported bit. |
| Absolute exposure | CT D3 | 04 | u32 | Optional | 100 µs per tick. Exclude zero and respect the negotiated frame interval. |
| Gain | PU D9 | 04 | u16 | Required | Relative units. No ISO inference or assumed linkage to AE. |
| Automatic white balance temperature | PU D12 | 0B | u8 | Required | Boolean. Confirm off before a temperature trial. |
| White balance temperature | PU D6 | 0A | u16 | Optional | Kelvin. Use returned bounds and a neutral patch. |
| Sharpness | PU D4 | 08 | u16 | Required | Measure edge response with consistent scaling. |
| Brightness | PU D0 | 02 | i16 | Required | Signed relative value. Keep shutter and gain evidence separate. |
| Contrast | PU D1 | 03 | u16 | Required | Use a gray ramp. |
| Hue | PU D2 | 06 | i16 | Optional | Signed hundredths of a degree. |
| Saturation | PU D3 | 07 | u16 | Required | Reversible transport check with color patches. |
| Backlight compensation | PU D8 | 01 | u16 | Required | May expose a switch or range. |
| Power-line frequency | PU D10 | 05 | u8 | Required | Off, 50 or 60 Hz. Do not select by locale. |

Revive's 14 entries cover four of seven CT bits and all ten PU bits in #36. The remaining CT bits are AE priority (D2), relative exposure (D4) and relative focus (D6). Defer them. AE priority can affect frame cadence, and relative controls have distinct movement or step semantics. Leave the vendor interface and opaque Extension Unit untouched. No standard noise reduction control emerged here.

### Request and validation rules

- For terminal/unit requests use interface-recipient class transfers on endpoint zero. `bmRequestType` is `0xA1` for reads and `0x21` for writes. Compose `wIndex` from entity ID in the high byte and VideoControl interface number in the low byte. `wValue` has the selector high and zero low. Supply setup words in host order to IOKit and encode payloads in USB order. Never substitute a bitmap position for a selector. CT and PU both use selector 04 for different widths and purposes.
- Revive reads current, minimum, maximum and default. Add **GET_INFO (86)** first with length one. D0 and D1 describe GET and SET capability. D2 means temporarily disabled by automatic control, even if D1 remains set. D3 and D4 flag auto-update and asynchronous operation. #36 saw no VideoControl interrupt endpoint. Do not assume a completion event or write asynchronously controlled settings without a reliable completion mechanism.
- For readable controls obtain **GET_CUR (81)**. For applicable scalar ranges require **GET_MIN (82), GET_MAX (83), GET_RES (84)** and check **GET_DEF (87)** where defined. Use each control's own request set. Never invent limits on failure. Reject malformed, inverted or misaligned ranges, zero steps and values outside the wire type. Defaults are distinct from the original values needed for restoration.
- Exposure mode is special. `GET_RES` is a bitmap, not a numeric step. Manual (01) and shutter priority (04) allow manual exposure time. Auto (02) and aperture priority (08) do not. [Revive's switch](https://github.com/mathieuletyrant/opal-c1-revive/blob/94b86dc33c8573430763d4e91914d4a9ee68d067/app/OpalMini.swift#L218-L241) groups non-manual modes together. Check the actual mask and current mode before exposing any transition. Re-read capabilities and bounds after changing mode or format.
- **SET_CUR (01)** is a future authorized action only. A timeout after submission leaves state uncertain. Never repeat the write blindly. Separate denied, not open, busy, stalled, short, disconnected, unsupported, auto-disabled, acknowledged, readback mismatch and effect unverified. A stall alone cannot establish that the selector is absent.

## Trial order and acceptance

1. **Keep [#36](https://github.com/caldofran/open-opal/issues/36) passive.** Its descriptor parser reports topology and masks. Preserve the explicit 942 query and unique-match checks. A future adapter should consume structured descriptors, validate the active path and derive addresses. No class requests belong in passive discovery.
2. **Synthetic first.** Include duplicate devices, a replaced connection, malformed topology, wrong entity, short success, signed values, a zero step, an AE mask without manual, D1 plus D2, timeout after submission and an absent observer. Simulate cancellation after the mode change and before the dependent write. Expect no stale writes, no automatic retry and no UI stall.
3. **Hardware only after #36/#37, reservation and consent.** Follow the [interoperability protocol](../interoperability.md). Separate Composer, AVFoundation-only and independent UVC trials with one controller. Pin the physical mic before opening video and keep the observer running through restoration and exit. #36's 48 kHz, stereo, 24-bit HAL format is a baseline. Count missing samples, resets, route/format changes and signal loss independently. No host mic request.
4. **Read before writing.** Compare capabilities with stock video idle and running. Recheck that the OS has not changed automatic modes at stream start. If authorized, try a reversible, range-derived saturation step first. Confirm readback, chart change and restore. This tests processing control only. Then isolate focus, shutter, gain and white balance with the [main report's physical checks](F0-10.md).
5. **Restore and stop safely.** Save mode and readable values before any change, including the automatic mode itself. Skip if restoration is uncertain. Verify any mode change, then change one dependent value and measure. Restore the original manual value where valid before restoring automation. Verify both as applicable. Stop the trial on access denial, audio failure or loss of identity. Attempt restoration only while authorized and still bound to the same device. Report incomplete recovery to the operator. Never replay a queued write on reconnect.

Record each edge separately with access, transfer count, requested and returned values, physical evidence, restore outcome and audio continuity. A control may pass transport and fail the optical test. Only independent effect, recovery and uninterrupted audio support a daily candidate.

## Offline reproduction

On Apple silicon with macOS 27.3.1, SDK 27.3 and Swift 6.4.4, the type check passed. A standalone counter printed 1 at `-Onone` and 0 at `-O`. Thirteen in-memory cases passed for a conservative synchronous scalar policy, exposure modes and payload decoding. These original examples perform no device discovery or I/O. They exercise selected rules only. They do not test Revive itself or qualify the future adapter. From the repository root, use a fresh ignored build subdirectory.

```sh
rtk clang++ -std=c++17 -fsyntax-only -x c++ - <<'CPP'
#include <IOKit/usb/IOUSBLib.h>
#include <type_traits>
static_assert(std::is_same_v<IOUSBDeviceInterface, IOUSBDeviceInterface942>);
static_assert(std::is_same_v<decltype(IOUSBDeviceInterface182::DeviceRequestTO),
                             decltype(IOUSBDeviceInterface942::DeviceRequestTO)>);
CPP

rtk mkdir -p build/f0-10
rtk proxy cat > build/f0-10/check.swift <<'SWIFT'
var calls = 0
func observe() -> Bool { calls += 1; return true }
assert(observe())
print(calls)
SWIFT
rtk swiftc -module-cache-path build/f0-10/cache -Onone build/f0-10/check.swift -o build/f0-10/debug
rtk swiftc -module-cache-path build/f0-10/cache -O build/f0-10/check.swift -o build/f0-10/release
rtk proxy ./build/f0-10/debug
rtk proxy ./build/f0-10/release

rtk python3 - <<'PY'
def eligible(info, low, high, step, value):
    return ((info & 7) == 3 and not (info & 16) and step > 0
            and low <= value <= high and (high-low) % step == 0
            and (value-low) % step == 0)

def shutter(mask, mode):
    return mode in (1, 4) and bool(mask & mode)

def exact(payload, width, signed=False):
    if len(payload) != width:
        return None
    return int.from_bytes(payload, "little", signed=signed)

checks = [
    eligible(3, -8, 8, 4, -4),
    not eligible(1, -8, 8, 4, -4),
    not eligible(7, -8, 8, 4, -4),
    not eligible(3, -8, 8, 0, 0),
    not eligible(3, -8, 8, 4, 3),
    not eligible(3, -8, 8, 4, 12),
    not eligible(3, -8, 7, 4, 0),
    shutter(6, 4), not shutter(6, 1), not shutter(6, 2),
    exact(bytes.fromhex("fc ff"), 2, True) == -4,
    exact(bytes.fromhex("4d 01"), 4) is None,
    exact(bytes.fromhex("4d 01 00 00"), 4) == 333,
]
if not all(checks):
    raise SystemExit("Synthetic check failed")
print(len(checks), "checks passed")
PY
```

**Handoff.** No application launch, device reservation, class request, privacy prompt, live sample, timing or physical recovery trial in this review. #39 owns control verification. #37 owns continuity across Composer transitions. The [capture decision](https://github.com/caldofran/open-opal/issues/7) remains open.
