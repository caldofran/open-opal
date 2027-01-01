# Open Opal contribution roadmap

This fork extends [alii/open-opal](https://github.com/alii/open-opal) on Apple silicon. The existing Swift interface, C++ DepthAI bridge, Vision and Metal renderer, launcher and Core Media I/O extension are the starting point. The roadmap describes proposals for this fork. It does not imply upstream acceptance or a new release.

[Open issues](https://github.com/caldofran/open-opal/issues?q=is%3Aissue+is%3Aopen+label%3Aplan) · [Milestones](https://github.com/caldofran/open-opal/milestones) · [Technical study](study.md) · [Permission tests](permissions.md) · [Workflow](workflow.md) · [Report template](reports/template.md)

## First priority: Composer interoperability

The daily camera must keep the physical C1 microphone available to the calling app while video starts, changes settings, pauses and stops. Find out which controls work with the original firmware before choosing a default. See the [interoperability protocol](interoperability.md) for measurements and decision criteria.

1. Start the passive stock inventory [#36](https://github.com/caldofran/open-opal/issues/36) and offline component and permission review [#38](https://github.com/caldofran/open-opal/issues/38) independently. Reserve the C1 before hardware work.
2. Trace audio through Composer transitions [#37](https://github.com/caldofran/open-opal/issues/37), verify physical controls [#39](https://github.com/caldofran/open-opal/issues/39) and prototype independent stock capture [#40](https://github.com/caldofran/open-opal/issues/40). Keep the observer on the same input throughout.
3. Complete DepthAI recovery [#6](https://github.com/caldofran/open-opal/issues/6) separately. Combine both sets of results in [#7](https://github.com/caldofran/open-opal/issues/7) before integrating capture. Failed or missing microphone evidence blocks daily qualification.
4. The synthetic build [#8](https://github.com/caldofran/open-opal/issues/8) can proceed in parallel. Keep [digital zoom](https://github.com/caldofran/open-opal/issues/18) and [Face Lock](https://github.com/caldofran/open-opal/issues/19) separate from the capture decision and from each other.

## Tracking

GitHub issues hold live status, assignees and blockers. Stable F-series IDs identify tasks. Follow dependencies and priority across the five milestones. All issue numbers here refer to the fork. The first 35 retain their IDs. The five new M0 investigations precede the capture decision.

Run `python3 tools/plan.py --local` for offline link checks, `python3 tools/plan.py` for progress and available work, or `python3 tools/plan.py --brief F0-10` to prepare a handoff. Live queries require GitHub CLI with the blockedBy field and Python 3.9 or later. Each issue contributes one unit of progress.

## [M0 · Evidence and capture policy](phases/m0.md)

[Milestone](https://github.com/caldofran/open-opal/milestone/1) · Prioritize Composer interoperability. Verify stock sensor controls and continuous physical C1 audio before choosing a capture policy. Complete DepthAI recovery tests separately.

| ID | Issue | Deliverable |
|---|---|---|
| [F0-01](phases/m0.md#f0-01) | [#1](https://github.com/caldofran/open-opal/issues/1) | Inventory the stock C1 without starting capture |
| [F0-02](phases/m0.md#f0-02) | [#2](https://github.com/caldofran/open-opal/issues/2) | Define the call workflow and permission regressions |
| [F0-03](phases/m0.md#f0-03) | [#3](https://github.com/caldofran/open-opal/issues/3) | Audit Open Opal, signing and distribution constraints |
| [F0-04](phases/m0.md#f0-04) | [#4](https://github.com/caldofran/open-opal/issues/4) | Define comparable measurements for paths A through D |
| [F0-05](phases/m0.md#f0-05) | [#5](https://github.com/caldofran/open-opal/issues/5) | Compare direct UVC and Composer in a local client |
| [F0-06](phases/m0.md#f0-06) | [#6](https://github.com/caldofran/open-opal/issues/6) | Verify Open Opal output and physical recovery |
| [F0-08](phases/m0.md#f0-08) | [#36](https://github.com/caldofran/open-opal/issues/36) | Inventory stock C1 USB video, audio and sensor controls |
| [F0-10](phases/m0.md#f0-10) | [#38](https://github.com/caldofran/open-opal/issues/38) | Map Composer components and permission ownership without hardware |
| [F0-09](phases/m0.md#f0-09) | [#37](https://github.com/caldofran/open-opal/issues/37) | Trace C1 microphone continuity across Composer video changes |
| [F0-11](phases/m0.md#f0-11) | [#39](https://github.com/caldofran/open-opal/issues/39) | Verify which sensor controls work with stock firmware and live audio |
| [F0-12](phases/m0.md#f0-12) | [#40](https://github.com/caldofran/open-opal/issues/40) | Prototype stock C1 video and sensor control with uninterrupted microphone input |
| [F0-07](phases/m0.md#f0-07) | [#7](https://github.com/caldofran/open-opal/issues/7) | Decide capture policy from stock control and microphone evidence |

## [M1 · Reliable capture and first contributions](phases/m1.md)

[Milestone](https://github.com/caldofran/open-opal/milestone/2) · Integrate the verified stock path with client-owned microphone access. Qualify permissions, recovery, low light and uninterrupted audio. Keep zoom and Face Lock independent.

| ID | Issue | Deliverable |
|---|---|---|
| [F1-01](phases/m1.md#f1-01) | [#8](https://github.com/caldofran/open-opal/issues/8) | Reproduce the upstream build and add a synthetic source |
| [F1-08](phases/m1.md#f1-08) | [#9](https://github.com/caldofran/open-opal/issues/9) | Serialize permission requests without blocking the interface |
| [F1-02](phases/m1.md#f1-02) | [#10](https://github.com/caldofran/open-opal/issues/10) | Integrate stock UVC capture with continuous C1 microphone availability |
| [F1-03](phases/m1.md#f1-03) | [#11](https://github.com/caldofran/open-opal/issues/11) | Validate fork signing and extension activation |
| [F1-04](phases/m1.md#f1-04) | [#12](https://github.com/caldofran/open-opal/issues/12) | Separate opening the panel from starting or pausing capture |
| [F1-05](phases/m1.md#f1-05) | [#13](https://github.com/caldofran/open-opal/issues/13) | Expose verified stock sensor controls and explain mode limits |
| [F1-06](phases/m1.md#f1-06) | [#14](https://github.com/caldofran/open-opal/issues/14) | Recover video and the physical C1 microphone after interruptions |
| [F1-09](phases/m1.md#f1-09) | [#15](https://github.com/caldofran/open-opal/issues/15) | Test signed permissions and C1 audio across three full reboots |
| [F1-07](phases/m1.md#f1-07) | [#16](https://github.com/caldofran/open-opal/issues/16) | Qualify daily video with uninterrupted physical C1 audio |
| [F2-02](phases/m1.md#f2-02) | [#18](https://github.com/caldofran/open-opal/issues/18) | Add digital zoom, pan and reset |
| [F2-03](phases/m1.md#f2-03) | [#19](https://github.com/caldofran/open-opal/issues/19) | Add smooth Face Lock framing |
| [F1-10](phases/m1.md#f1-10) | [#35](https://github.com/caldofran/open-opal/issues/35) | Investigate near-black output under low light |

## [M2 · Presets and daily use](phases/m2.md)

[Milestone](https://github.com/caldofran/open-opal/milestone/3) · Validate shortcuts, profiles and launch on demand with the signed build.

| ID | Issue | Deliverable |
|---|---|---|
| [F2-01](phases/m2.md#f2-01) | [#17](https://github.com/caldofran/open-opal/issues/17) | Add versioned local presets |
| [F2-04](phases/m2.md#f2-04) | [#20](https://github.com/caldofran/open-opal/issues/20) | Integrate shortcuts, presets and launch on demand |
| [F2-05](phases/m2.md#f2-05) | [#21](https://github.com/caldofran/open-opal/issues/21) | Qualify tracking and profiles for daily use |

## [M3 · Image quality and privacy](phases/m3.md)

[Milestone](https://github.com/caldofran/open-opal/milestone/4) · Extend the existing Metal and Vision pipeline. Validate neutral output and private backgrounds under failure.

| ID | Issue | Deliverable |
|---|---|---|
| [F3-01](phases/m3.md#f3-01) | [#22](https://github.com/caldofran/open-opal/issues/22) | Test the existing Metal pipeline end to end |
| [F3-02](phases/m3.md#f3-02) | [#23](https://github.com/caldofran/open-opal/issues/23) | Add color tuning, histogram and exposure guides |
| [F3-03](phases/m3.md#f3-03) | [#24](https://github.com/caldofran/open-opal/issues/24) | Extend segmentation to private backgrounds and pixelation |
| [F3-04](phases/m3.md#f3-04) | [#25](https://github.com/caldofran/open-opal/issues/25) | Develop adjustable filters and portrait retouching |
| [F3-05](phases/m3.md#f3-05) | [#26](https://github.com/caldofran/open-opal/issues/26) | Compose overlays and foreground layers |
| [F3-06](phases/m3.md#f3-06) | [#27](https://github.com/caldofran/open-opal/issues/27) | Set visual regression and performance budgets |

## [M4 · Recording and release readiness](phases/m4.md)

[Milestone](https://github.com/caldofran/open-opal/milestone/5) · Evaluate optional recording features, distribution requirements, upgrade safety and final parity.

| ID | Issue | Deliverable |
|---|---|---|
| [F4-01](phases/m4.md#f4-01) | [#28](https://github.com/caldofran/open-opal/issues/28) | Record processed video independently of the virtual stream |
| [F4-02](phases/m4.md#f4-02) | [#29](https://github.com/caldofran/open-opal/issues/29) | Select and synchronize microphone audio |
| [F4-03](phases/m4.md#f4-03) | [#30](https://github.com/caldofran/open-opal/issues/30) | Record selected screens and picture in picture |
| [F4-04](phases/m4.md#f4-04) | [#31](https://github.com/caldofran/open-opal/issues/31) | Implement a bounded in-memory video loop |
| [F4-05](phases/m4.md#f4-05) | [#32](https://github.com/caldofran/open-opal/issues/32) | Audit distribution and rehearse install, upgrade and removal |
| [F4-07](phases/m4.md#f4-07) | [#33](https://github.com/caldofran/open-opal/issues/33) | Verify permissions after an in-place update |
| [F4-06](phases/m4.md#f4-06) | [#34](https://github.com/caldofran/open-opal/issues/34) | Publish the parity matrix and release decision |
