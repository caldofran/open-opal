# Composer interoperability on the stock C1

Can an independent macOS app adjust the C1's physical controls and deliver video while the same integrated microphone keeps supplying audio to another client? This is the first investigation in [M0](phases/m0.md). The default capture policy remains undecided. This protocol defines future tests.

## Starting evidence

- [F0-01](reports/F0-01.md) found stock USB video and a two-channel 48 kHz microphone. AVFoundation advertised continuous focus and exposure plus locks. Missing API capabilities leave lower-level USB support unknown.
- [F0-05](reports/F0-05.md) measured signal in separate ten-second windows with direct video and Composer. Transitions and control changes still need continuous observation. [Opal's audio guidance](https://support.opalcamera.com/faqs/uDDK4A1Tm7ShrLx98tHYAe/what-happened-to-the-audio-controls/5BuqnVpCyEbuM5RaznGqwW) describes system audio settings. It does not establish how Composer implements video controls.
- [F0-06](reports/F0-06.md) observed loss of stock video and audio during DepthAI takeover. USB recovery took about 13–14 seconds on normal exit. Cable and wake recovery are separate open tests.
- Integrated microphone continuity is now required for daily qualification. This resolves the audio choice left open in [F0-02](reports/F0-02.md). Optional recording in [#29](https://github.com/caldofran/open-opal/issues/29) is a separate feature.

## Work order

| Issue | Input | Evidence to hand off |
|---|---|---|
| [#36](https://github.com/caldofran/open-opal/issues/36) | #1, #3 | Passive stock USB, AVFoundation and Core Audio inventory |
| [#38](https://github.com/caldofran/open-opal/issues/38) | #2, #3, #5 | Offline component and permission map with hypotheses |
| [#37](https://github.com/caldofran/open-opal/issues/37) | #36, #38 | Audio samples and route stability across Composer transitions |
| [#39](https://github.com/caldofran/open-opal/issues/39) | #36, #37 | Verified stock controls, limits and independent interface specification |
| [#40](https://github.com/caldofran/open-opal/issues/40) | #37, #39 | Isolated prototype results with Composer closed |
| [#7](https://github.com/caldofran/open-opal/issues/7) | #6, #40 | Decision, remaining gaps, recovery policy and integration scope |

## Boundaries for contributors

Use public documentation and observable behavior during ordinary authorized operation. Keep hypotheses separate from measured results. Record the source of each finding. Implement from a behavioral specification using original code and public interfaces. Keep vendor code, binaries, assets, firmware, raw traces, personal media and identifiers out of issues and commits.

Start with synthetic data. Reserve the C1 through the [workflow](workflow.md) and obtain explicit consent for each resource. Keep one camera controller active. Avoid meetings and recordings. Do not invoke private services, install helpers, change firmware, bypass access controls or reset permissions. A blocked interface is a result to document. Stop and record the missing evidence if further analysis would require a different scope.

## Measure continuity across the entire session

1. Use fixed lighting, a non-personal test target and a controlled, non-speech sound. Keep the port, OS, client, app versions and requested format constant. Use the [common clock and measurement definitions](reports/F0-04.md).
2. In an independently authorized observer, select the physical C1 input explicitly. Disable automatic fallback where possible. Verify the route locally throughout the test. Publish only whether the same physical input remained selected. The video host must function without microphone access. Count its authorization requests separately from the observer's.
3. Establish ten seconds of audio before opening video. Keep the observer running across open, one setting change at a time, pause, resume, close and ten seconds after exit. Repeat the prototype cycle three times in addition to five minutes of steady 1080p30 capture. Record negotiated format, delivered cadence and fresh frames separately.
4. For each transition record sample rate, channels, audio frames, discontinuity or overrun flags, maximum callback interval including the tail, signal presence and route changes. Compare consecutive audio sample positions to the previous buffer end. Count missing frames and timestamp resets. A late callback alone does not establish lost audio. If timing or signal cannot be verified, mark continuity unmeasured.
5. Fail continuity on removal, an unexpected route or format change, lost samples, a stream reset or loss of the controlled signal. Stop on failure, restore controls, check stock video and sound and release the device. Record deliberate unplug and sleep separately with time to first fresh video and same-device audio after each interruption.

## Verify each control

Use the same chart and change one variable at a time. Try AVFoundation first, then accessible documented UVC operations within advertised ranges. Keep Composer and independent trials separate. Compare baseline, change and restore. Test rejection and cancellation with fakes before hardware. Check a near/far focus target, motion or exposure telemetry, and a neutral patch for color. A change in the virtual image alone cannot establish what moved the lens or changed sensor readout.

| Control and range | Advertised by USB / macOS | Read / write / reset | Independent effect and evidence | Audio continuity | Confidence and limits |
|---|---|---|---|---|---|
| One row per setting and path | Yes, no or unknown for each | Verified, denied, unsupported or untested | Lens, sensor, camera processing, host processing or unknown | Pass, fail or unmeasured | Link the sanitized report |

Cover manual and automatic focus, exposure time, gain or ISO, white balance, sharpness and noise reduction. Distinguish automatic lock from manual control. Digital compensation cannot count as physical control. Record unsupported operations and avoid speculative writes.

## Decision and release

- **Verified controls and uninterrupted audio** — nominate stock UVC for daily integration in [#10](https://github.com/caldofran/open-opal/issues/10). Recheck the virtual camera and actual client on the signed build.
- **Partial controls with uninterrupted audio** — expose only verified capabilities in [#13](https://github.com/caldofran/open-opal/issues/13). List unmet requirements, owners and follow-up checks. Keep advanced DepthAI explicit and warn about microphone loss before changing mode.
- **Failed or unmeasured audio** — withhold daily qualification. A diagnostic issue can close with a reproducible negative result. Do not substitute another input or switch to DepthAI automatically.

Use the [report template](reports/template.md) and link the evidence in each issue. The prototype cannot qualify a release. [#16](https://github.com/caldofran/open-opal/issues/16) requires the full 60-minute run, physical recovery and [signed permission tests](permissions.md).
