# Permission and restart acceptance criteria

A previously authorized feature must keep working after reboot or a compatible update, with zero redundant grants and zero forced quits. A pending, rejected or delayed decision must leave independent controls usable. These are fork requirements. The [reported Composer regressions](reports/F0-02.md) have no confirmed root cause.

## Resource ownership

| Resource | Requester and trigger | Recovery |
|---|---|---|
| USB accessory | macOS may ask when connecting or changing USB mode. | Explain accessory approval separately. Respect the current device policy. |
| Camera | The host checks authorization on explicit video activation before creating AVFoundation inputs. The DepthAI path uses direct USB and needs its own intent check. | Never switch routes to circumvent denial. Offer Settings when appropriate. Keep the panel usable. |
| Camera extension | Host requests installation or replacement when needed. Extension receives processed frames. | Check version and actual availability. Distinguish pending approval, reboot required and failure. Do not reinstall on every launch. |
| Video consumption | Conferencing app or browser, including any site permission. | Identify the requesting process. Client consent does not grant capture to the host. |
| Microphone | Recording host only after a deliberate audio choice. A conferencing client manages its own audio. | Continue without sound or offer explicit input selection. No silent replacement if the C1 microphone disappears. |
| Display or window | Recorder presents the system picker when requested. | Cancel only that operation. Stop if revoked. Keep screen data out of the camera stream. |
| Login item | Host enables the launcher only after opt-in. The launcher observes demand. | Allow manual launch. A login helper never asks for media permissions. |
| Files and models | Import, save or download only after an explicit action. | Respect cancellation and scoped destinations. No blanket disk access. |

For [stock interoperability](interoperability.md), keep the video host's microphone permission undetermined or denied in a test scenario. Verify camera-only operation with zero host audio requests while a separately authorized client or diagnostic observer receives actual C1 samples. Record the requester per dialog. Losing a USB audio interface does not justify requesting access again.

## State transitions

1. Maintain stable signing requirements, identifiers, capabilities and usage descriptions across releases. Separate development builds from the daily installation. Compare signatures and installed paths before and after updates.
2. Query current status without prompting on launch, on returning to the foreground and before use. For AVFoundation, request only on explicit action while undetermined. Proceed when authorized, explain denial and respect restriction. Use resource-specific system states elsewhere. Preferences and presets cannot supply consent.
3. Serialize dialogs across resources. Coalesce clicks from multiple windows. Keep the main thread responsive. A missing device, busy camera, lack of frames or USB transition is a device state. Avoid permission retries on these events.
4. Show what is pending. A timer may offer help but cannot infer denial or trigger another prompt. Allow cancellation when interaction is possible. Recheck on return from Settings or explicit retry. Match callbacks to the current operation and discard stale replies. An abandoned operation cannot start capture, audio or recording.
5. On revocation stop the affected path and discard queued data. Preserve pause and independent functions. If macOS explicitly requires a restart, explain the step and preserve settings. Do not edit the privacy database or enter relaunch loops.

## Required tests

| Case | Method | Pass condition |
|---|---|---|
| P1 First use | Start idle. Activate from two surfaces and click ten times. Request optional features separately. | No initial prompt. At most one request per undecided resource, one active operation and no unrelated access. |
| P2 Interrupted request | Delay a fake response 60 s, omit it, duplicate it and reorder replies. Cancel, close the panel and return from Settings. | UI remains interactive, the flow can be abandoned and the next valid state works without duplicate work, unintended activation or relaunch. |
| P3 Denial and changes | Deny, restrict, return without changes, grant later and revoke during use. Simulate unsafe cases. | No automatic repeat requests. Only affected features stop or recover. |
| P4 Full reboots | Use the same account and signed installation for three consecutive full reboots. Exercise each authorized function every time. Check manual and enabled automatic launch. | Camera and authorized audio deliver data. Zero redundant grants, unnecessary installs, hangs or forced quits. Sleep, logout and app relaunch do not count. |
| P5 Upgrade | Install a compatible signed update in place. Compare identity and authorization, test functions and repeat P4 on the updated build. | No avoidable loss of decisions or new request for unchanged functionality. Document required system interventions separately. |
| P6 Missing resources | Launch absent or busy, with extension approval pending and client churn. Reconnect while paused. | Correct state, usable panel and no camera prompts, reinstall loops or unintended activation. |

F1-08 automates P1–P3 and P6. F1-09 includes P4 for supported signed features. F2-04 and F2-05 cover the launcher and reboot with opt-in. F4-07 covers all resources and P1–P6. The three post-update reboots also satisfy P4 on that exact build. A simulation cannot qualify a real reboot.

Use one [report row](reports/template.md) per resource and cycle. Count host requests separately from OS dialogs and content selection. Classify required platform confirmations. Any unexplained duplicate, stall or unrun mandatory test blocks acceptance.

References include Apple's [media authorization](https://developer.apple.com/documentation/bundleresources/requesting-authorization-for-media-capture-on-macos), [code signing](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/), [camera extensions](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o) and [screen content picker](https://developer.apple.com/documentation/screencapturekit/sccontentsharingpicker).
