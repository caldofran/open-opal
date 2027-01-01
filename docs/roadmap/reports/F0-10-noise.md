# F0-10 · Can Core Media I/O change stock C1 image noise reduction?

**Composer Research · [#38](https://github.com/caldofran/open-opal/issues/38) · [PR #41](https://github.com/caldofran/open-opal/pull/41) · for [#39](https://github.com/caldofran/open-opal/issues/39).** Offline review against fork `081e32b` and macOS SDK 27.3. See the [architecture report](F0-10.md) and [CMIO discovery procedure](F0-10-cmio.md).

**Decision.** Include `s2nr` in read-only capability discovery. Leave stock noise reduction unavailable in the UI pending evidence. Apple defines a class for strength. We found no C1 object inventory, confirmed write or image measurement using that class. There is no public mapping from this identifier to a C1 command, to Composer or to the two DepthAI sliders. This concerns video grain, independently of microphone processing.

## Evidence and limits

| Question | Method and observation | Result |
|---|---|---|
| What can a provider expose? | In the macOS SDK under `CoreMediaIO.framework/Headers`, `CMIOHardwareControl.h` lines 160–161 and 221 define `kCMIONoiseReductionControlClassID` (`s2nr`) as a `CMIOFeatureControl` for strength with unspecified absolute units. Sharpness has its own class (`shrp`). | Verified SDK contract. No specified algorithm, direction, universal scale, step, default, off value or channel separation. Do not decode “2” as spatial filtering. |
| Is there a standard path from this C1? | [#36 inventory](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/docs/roadmap/reports/F0-08.md#L39-L49) includes Processing Unit sharpness (D4). The Camera Terminal and Processing Unit tables in [USB-IF UVC 1.1](https://www.usb.org/document-library/video-class-v11-document-set) §§3.7.2.3, 3.7.2.5 and A.9.4–5 have no dedicated noise reduction selector. The [Extension Unit](F0-10-xu.md) has no verified mapping. | Weak basis for a direct standard UVC bridge. A macOS provider could still implement a control independently. No inference from smoothness, sharpness or an unknown selector. |
| Do public examples demonstrate it? | [Opal](https://support.opalcamera.com/faqs/uDDK4A1Tm7ShrLx98tHYAe/when-is-pc-support-expected/jkrZrrE1noBzFwtq2SYcS2) describes ordinary UVC support. A [DAL example](https://github.com/lvsti/CoreMediaIO-DAL-Example/blob/742ccb114735245bf3bc7f5a29d381526b82b720/Sources/Extras/CoreMediaIO/DeviceAbstractionLayer/Devices/DP/Base/CMIO_DP_Control.cpp#L626) labels the class. [Tecgraf IM's fork](https://github.com/lispnik/tecgraf-im/blob/b47712c4d703d07cfb3f635640c08226884f9638/src/im_capture_avf.mm#L362-L366) omits it from its fixed list. | None reports a stock C1 result for this class. IM cannot rule it out. |
| Can saved settings transfer? | The [bridge](https://github.com/caldofran/open-opal/blob/081e32bfccbbe65e1dded26cbf28689834b5761f/Sources/OpalBridge/OpalBridge.cpp#L738-L747) clamps separate luma and chroma strengths to 0–4. [Settings](https://github.com/caldofran/open-opal/blob/081e32bfccbbe65e1dded26cbf28689834b5761f/Sources/OpenOpal/Camera/CameraSettings.swift#L202-L205) start at 1 and 4. [F0-06](F0-06.md) observed stock microphone loss during takeover. | Keep settings local to each backend. Never replay these defaults, alias sharpness or switch to DepthAI to satisfy a stock request. |
| Is the physical microphone preserved? | No live trial, enumeration, device commands, app launch, firmware access or permission requests. | Unmeasured for discovery, changes, restoration, video, audio and recovery. No reservation or state to release. |

The most conservative working hypothesis is that no user-adjustable strength surfaces through the standard stock path. A provider-specific control or connection processing is plausible. Evidence for two independently adjustable stock channels is weakest. An absent control would still allow permanent or automatic image processing inside the camera.

## Independent interface for #39

1. **Identify the owner.** During a future approved session, resolve the unique physical C1 locally. Walk `kCMIOObjectPropertyOwnedObjects` on the device and each input stream. Match `kCMIOObjectPropertyClass` against `kCMIONoiseReductionControlClassID`. Use the returned control object ID for property access. Passing the class code as a device property selector, object ID or USB request is invalid. Keep virtual outputs separate.
2. **Disambiguate.** Query the control at global scope and main element. Record the owner's scope, element and variant as described by `CMIOHardwareControl.h` lines 235–248. Keep multiple instances separate. Deduplicate identical objects within a generation. Never infer luma and chroma from order or count. Report absent only after successful enumeration. Keep denied, incomplete, ambiguous and stale distinct.
3. **Describe actual capabilities.** Check [property presence](https://developer.apple.com/documentation/coremediaio/cmioobjecthasproperty%28_%3A_%3A%29), status, expected size, bytes returned and [settability](https://developer.apple.com/documentation/coremediaio/cmioobjectispropertysettable%28_%3A_%3A_%3A%29) per field. Preserve unavailable values as unknown. Use these suffixes of `kCMIOFeatureControlProperty` from lines 289–335.

| Field | Type | Decision |
|---|---|---|
| `OnOff`, `AutomaticManual`, `AbsoluteNative` | Separate UInt32 flags, 1 means on, automatic and absolute respectively | A switch alone can at most support a toggle. Auto and representation flags do not indicate enabled state. Never assume missing flags mean zero. |
| `NativeValue` and `NativeRange` | Float32 and AudioValueRange | Preserve native units. Require finite ordered bounds and an in-range current value. Equal bounds give no adjustment. |
| `AbsoluteValue` and `AbsoluteRange` | Float32 and AudioValueRange | Evaluate separately. An absolute-only control is possible. Preserve reported units if available. Do not normalize to a guessed percentage or convert between ranges. |
| `NativeData` | Provider-defined data alternative to native scalar | Record presence only. No opaque payload reads or speculative writes. |

4. **Gate the experiment.** Only a documented, reversible target in the active representation qualifies. A range alone cannot establish quantization. Require a saved readable baseline, one writer, a stable generation and a known restoration path. If off or automatic, do not combine enabling, manual selection and strength in one trial. Skip changes when semantics or restoration are unclear. Exercise failure, cancellation and stale events with fakes first.
5. **Observe completion.** Subscribe before a single [submission](https://developer.apple.com/documentation/coremediaio/cmioobjectsetpropertydata%28_%3A_%3A_%3A_%3A_%3A_%3A%29). Per `CMIOHardwareObject.h` lines 350–374, changes are asynchronous. Require matching notification, fresh readback and stable modes within a bounded interval. A notification alone cannot identify the writer. Record timeout, mismatch or clamping explicitly. Restore the original snapshot and verify it on the same live owner. Stop on failure or replacement, invalidate stale IDs and report any unresolved restoration. No blind retries.
6. **Expose only verified behavior.** Report discovery, readability, settability, confirmed change, image effect, restoration and audio independently. A repeatable effect can justify a scoped strength or toggle. Its location remains unknown without independent evidence. If absent or inert, leave it unavailable. A future host filter could be offered separately and labeled as software.

## A separate macOS 27 variable

AVFoundation exposes **low-light video noise reduction**. Check availability from the project's macOS 14 minimum. SDK references are `AVCaptureDevice.h` lines 4140–4145 and `AVCaptureSession.h` lines 1275–1288.

- [Format support](https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/islowlightvideonoisereductionsupported) alone is insufficient. [Connection support](https://developer.apple.com/documentation/avfoundation/avcaptureconnection/islowlightvideonoisereductionsupported) also depends on the output and can change with stabilization, auto frame rate and maximum frame rate.
- Record [automatic policy](https://developer.apple.com/documentation/avfoundation/avcaptureconnection/automaticallyenableslowlightvideonoisereduction) and [enabled state](https://developer.apple.com/documentation/avfoundation/avcaptureconnection/islowlightvideonoisereductionenabled) after configuration and across every window. The movie-file automatic default cannot be assumed for video data output. A direct change while automatic is true or enabling an unsupported connection can raise an exception.
- This is a separate Boolean API. No reviewed source equates it with `s2nr` or establishes C1 support. Keep the connection state fixed during CMIO trials. If it changes, attribution is confounded. Test the AVFoundation path separately first, if supported. Older systems should report this API as unavailable.

## Distinguishing noise, softness and stale frames

Future Imaging QA only, after [#36](https://github.com/caldofran/open-opal/issues/36), [#37](https://github.com/caldofran/open-opal/issues/37), explicit resource approval and reservation under the [protocol](../interoperability.md). Keep Composer comparisons in a separate session. Do not start video to discover properties.

- Use the physical video feed before app filters. At each of two fixed light levels, compare settled baseline A, a same-duration sham with no setting change, one approved change B and restored A′. Repeat at least three cycles with equal fresh-frame counts. Keep format, rate, compression, exposure, gain, white balance, focus, sharpness and framing stable. Record missing telemetry. A drifting mean or automatic change limits attribution.
- Use an evenly lit, unsaturated gray patch, fine texture, edge and moving marker outside the patch. Check timestamps, drops and actual marker motion. A fresh timestamp can carry a repeated picture. Count repeats separately. Exclude contaminated pairs and report valid counts at each lag. For [420v](https://developer.apple.com/documentation/corevideo/kcvpixelformattype_420ypcbcr8biplanarvideorange), respect row strides and half-resolution interleaved chroma. Analyze Y′, Cb and Cr separately with matching physical regions. The [existing probe](https://github.com/caldofran/open-opal/blob/081e32bfccbbe65e1dded26cbf28689834b5761f/tools/FrameProbe/main.swift#L48-L113) samples luma for freshness. It cannot measure chroma noise. Do not run it for discovery.
- For each channel report mean level, per-pixel temporal variance averaged across the patch, and `D(k) = sqrt(mean((x[t] - x[t-k])²) / 2)` at lags 1 and 2. At stationary variance σ² and autocorrelation ρ(k), expanding the square gives `D(k)² = σ² (1 - ρ(k))`. Positive correlation lowers this score even without lower marginal variance. Compare edge contrast and step response for detail loss and trails. The [EMVA 1288 General standard](https://www.emva.org/wp-content/uploads/EMVA1288General_4.0Release.pdf#page=10) motivates difference measurements. These processed video comparisons cannot certify sensor noise.
- Publish aggregate paired deltas by cycle. Require an effect beyond sham variation in the same direction across repeats and return to baseline within that variation. Record detail loss and ghosting separately. A virtual-only difference, a returned scalar or lower frame differences alone cannot locate processing in the ISP.
- Use the independent authorized physical microphone observer from ten seconds before video through ten seconds after exit. Record format, route stability, timing, missing samples, resets, controlled signal and video-host mic requests per transition. Stop on denial or continuity failure, restore safely and release. No retained media, identifiers or raw logs.

### Synthetic check

All 256 equally likely histories for two independent samples over four instants. Columns are final noise RMS across histories, D(1), D(2), alternating spatial contrast response and first unit-step response. The repeat case deliberately ends on a duplicate. Run from a shell with Python 3.8+.

```sh
rtk python3 - <<'PY'
from itertools import product
from math import isclose, sqrt
from statistics import fmean

# Two neighboring flat-field samples at four times. No capture or image files.
histories = list(product((-4, 4), repeat=8))
def compare(transform):
    series = [transform(row[:4], row[4:]) for row in histories]
    rms = sqrt(fmean(y[-1]**2 for y in series))
    def diff(k):
        return sqrt(fmean((y[-1]-y[-1-k])**2 for y in series)/2)
    detail = transform([1]*4, [-1]*4)[-1]
    trail = transform([0, 0, 0, 1], [0, 0, 0, 1])[-1]
    return (rms, diff(1), diff(2), detail, trail)

root = sqrt(8)
checks = [
    ("baseline", lambda x,z: x, (4,4,4,1,1)),
    ("temporal", lambda x,z: [(a+b)/2 for a,b in zip(x,x[1:])],
     (root,2,root,1,0.5)),
    ("spatial", lambda x,z: [(a+b)/2 for a,b in zip(x,z)],
     (root,root,root,0,1)),
    ("repeat", lambda x,z: [x[0],x[0],x[2],x[2]], (4,0,4,1,0)),
    ("gain", lambda x,z: [a/2 for a in x], (2,2,2,0.5,0.5))
]
for name, transform, expected in checks:
    got = compare(transform)
    if not all(isclose(a,b) for a,b in zip(got, expected)):
        raise SystemExit(name)
    print(name, *(round(x,3) for x in got))
PY
```

All five assertions passed. Temporal and spatial averaging both produced RMS 2.828. Their D(1) scores were 2 and 2.828 respectively. The temporal filter halved the first step response. The spatial filter removed alternating detail. A duplicate drove D(1) to zero while RMS stayed at 4. Halving gain reduced both RMS and contrast. These are counterexamples to a single-score decision, independent of any camera.

### SDK reproduction and review

Use `rtk xcrun --show-sdk-path` to locate the public headers. With `rtk clang++ -std=c++17 -fblocks -mmacosx-version-min=14.0 -fsyntax-only -x c++` and each of `-arch arm64` and `-arch x86_64`, include `CoreMediaIO/CMIOHardware.h` and `CoreMediaIO/CMIOHardwareControl.h`. Assert at compile time that the noise reduction and sharpness classes equal `'s2nr'` and `'shrp'` respectively. Both targets passed.

With `rtk swiftc -typecheck -warnings-as-errors` targeting `arm64-apple-macos14.0` and `x86_64-apple-macos14.0`, import CoreMediaIO and AVFoundation. Type the class as CMIOClassID and the eight table fields as CMIOObjectPropertySelector using UInt32 conversions. Inside `if #available(macOS 27, *)`, check Bool key paths for the two support properties and writable Bool key paths for the two connection settings. Both targets passed. Removing the guard yielded four expected availability diagnostics on arm64. No linking, execution or device SDK build. Reviewers can reproduce these checks offline. C1 qualification remains open with Imaging QA.
