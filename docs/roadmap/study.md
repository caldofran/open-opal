# What the fork should reuse and what remains open

This study targets the Opal C1 and [Composer 2.0](https://op.al/composer) on Apple silicon. It describes the product goal and the measured baseline. See the [roadmap](README.md) for milestones and the [current source](../../TECHNICAL.md) for upstream implementation details. The first six evidence sheets separate device observations, requirements, static review, synthetic checks and live measurements.

## Capture decision

Start with the existing application. Preserve Swift and SwiftUI, the C++ boundary around DepthAI, the Metal renderer and Vision segmentation. Profile queue waits, memory transfers and mask processing before changing languages. Keep a single processed stream for preview, extension and future recording. Hide local guides and mirroring from the output. Avoid copying proprietary software, assets, tuning files or firmware.

| Option | Benefit | Limitation and next check |
|---|---|---|
| Stock USB video through AVFoundation | Standard recovery path and integrated audio. | AVFoundation reports a subset of controls. Verify physical effects and audio continuity in isolation before integrating the renderer. |
| Stock video plus USB-specific controls | Could expose additional sensor controls while keeping audio. | Prioritize documented UVC capabilities alongside AVFoundation. Record macOS access limits and avoid private vendor services. |
| Existing DepthAI bridge | Direct sensor control and an existing virtual camera. | Changes USB mode. The tested C1 lost its microphone and needed about 13–14 s to return to stock mode. Verify the cable and sleep paths before selecting the default. |

Follow the [Composer interoperability protocol](interoperability.md) first. Continuous physical C1 audio is required for daily use. [F0-07](https://github.com/caldofran/open-opal/issues/7) depends on the independent stock prototype and separate DepthAI recovery evidence. Keep any disruptive advanced mode opt-in with a warning. A missing grant cannot trigger a path change or microphone substitution.

## Functional baseline

| Area | Current evidence | Remaining work |
|---|---|---|
| Menu bar and preview | Floating panel, existing launcher and saved controls | Explicit activation, independent pause and idle demand handling |
| Virtual camera | Client negotiated 1080p30. Input settings include 720p, 1080p and 4K. | Verify signing, replacement and fallback. Selecting 4K input does not deliver 4K to a client. |
| Focus and exposure | Lens telemetry, focus modes, exposure, ISO, anti-banding and manual white balance | Compare mode capabilities and add picker and exposure aids. |
| Tone and image | Brightness, contrast, saturation, low-light assistance, sharpness and denoise | Diagnose dark output and add fine highlights, shadows, hue, tint and selective color. |
| Framing | Follow-face autofocus targets the lens. | Digital crop and smooth face tracking share sensor coordinate mapping. |
| Background | Vision and Metal blur with optional depth | Replacement, pixelation, motion tests and a private fallback if a mask fails |
| Filters and retouching | Vendor results are not fully specified. | Original adjustable equivalents with neutral reference and stated limits |
| Presets | Last settings persist. | Named profiles, shortcuts, versioning and safe import |
| Overlays | Additional composition needed | Text, image, timer, ticker, clock, anchoring and layer order |
| Recording and loops | Additional independent media paths needed | Video, opt-in audio, selected screen, track layout and bounded loop |
| Gestures, firmware and other hardware | Gesture support needs confirmation. | Defer gestures pending need. Exclude firmware updates and support for other models from initial scope. |

## Integration boundaries

A frame contract should carry its session, sequence, monotonic timestamp, dimensions, format, color space, orientation and memory ownership. Keep queues bounded. Discard old generations on restart. The camera controller owns hardware and the access coordinator owns user intent. Keep the UI responsive to late or missing callbacks. Separate local preview freeze from stopping delivery to clients.

The proposed render sequence is crop and coordinate mapping, correction, masks and background, optional layers, then the shared output. Keep recording work off the live delivery path. Use AVAssetWriter for recording and ScreenCaptureKit for explicit screen selection. Screen content is never routed to the virtual camera.

Use a separate signing identity for a fork build, preserve it across upgrades and test the actual signed installation. Keep the [permission criteria](permissions.md) and [common test](reports/F0-04.md) as release gates. The first contribution track can progress without changing the product identity or waiting for the physical tests.

## Evidence map

- [F0-01 · Inventory](reports/F0-01.md) and [F0-02 · Requirements](reports/F0-02.md)
- [F0-03 · Platform and signing](reports/F0-03.md) and [F0-04 · Measurement protocol](reports/F0-04.md)
- [F0-05 · UVC and Composer](reports/F0-05.md) and [F0-06 · Open Opal and recovery](reports/F0-06.md)
