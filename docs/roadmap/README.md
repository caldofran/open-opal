# Open Opal contribution roadmap

This fork extends [alii/open-opal](https://github.com/alii/open-opal) on Apple silicon. The existing Swift interface, C++ DepthAI bridge, Vision and Metal renderer, launcher and Core Media I/O extension are the starting point. The roadmap describes proposals for this fork. It does not imply upstream acceptance or a new release.

[Open issues](https://github.com/caldofran/open-opal/issues?q=is%3Aissue+is%3Aopen+label%3Aplan) · [Milestones](https://github.com/caldofran/open-opal/milestones) · [Technical study](study.md) · [Permission tests](permissions.md) · [Workflow](workflow.md) · [Report template](reports/template.md)

## Where to start

1. Reproduce the upstream build and add a synthetic source in [F1-01](https://github.com/caldofran/open-opal/issues/8). This work can start while QA arranges the physical recovery session in [F0-06](https://github.com/caldofran/open-opal/issues/6).
2. Prepare digital zoom and Face Lock as two reviewable contributions. See the [upstream feature request](https://github.com/alii/open-opal/issues/22). Keep independent fixes to permissions, low light and recovery small enough to test and review individually.
3. Keep the UVC experiment, signing identity and optional recording work separate from upstream patches. Release readiness depends on the [common tests](reports/F0-04.md) and signed reboot and update checks.

## Tracking

GitHub issues hold live status, assignees and blockers. The five design sheets below preserve the English task definitions. Stable F-series IDs identify work across revisions. The milestone determines delivery order. The upstream project has a different issue namespace.

The original 34 tasks retain their numbers. The 35th investigates the dark signal observed during testing. The build now depends on the platform and measurement audits. The capture decision gates hardware integration instead of the synthetic build. Zoom and Face Lock move into M1. The first daily build also depends on the low-light investigation.

Run `python3 tools/plan.py --local` for offline link checks, `python3 tools/plan.py` for progress and available work, or `python3 tools/plan.py --brief F1-01` to prepare a handoff. Live queries require GitHub CLI with the blockedBy field and Python 3.9 or later. Each issue contributes one unit of progress.

## [M0 · Evidence and capture policy](phases/m0.md)

[Milestone](https://github.com/caldofran/open-opal/milestone/1) · Complete physical recovery tests and decide when to use UVC or DepthAI.

| ID | Issue | Deliverable |
|---|---|---|
| [F0-01](phases/m0.md#f0-01) | [#1](https://github.com/caldofran/open-opal/issues/1) | Inventory the stock C1 without starting capture |
| [F0-02](phases/m0.md#f0-02) | [#2](https://github.com/caldofran/open-opal/issues/2) | Define the call workflow and permission regressions |
| [F0-03](phases/m0.md#f0-03) | [#3](https://github.com/caldofran/open-opal/issues/3) | Audit Open Opal, signing and distribution constraints |
| [F0-04](phases/m0.md#f0-04) | [#4](https://github.com/caldofran/open-opal/issues/4) | Define comparable measurements for paths A through D |
| [F0-05](phases/m0.md#f0-05) | [#5](https://github.com/caldofran/open-opal/issues/5) | Compare direct UVC and Composer in a local client |
| [F0-06](phases/m0.md#f0-06) | [#6](https://github.com/caldofran/open-opal/issues/6) | Verify Open Opal output and physical recovery |
| [F0-07](phases/m0.md#f0-07) | [#7](https://github.com/caldofran/open-opal/issues/7) | Decide capture policy and recovery for the fork |

## [M1 · Reliable capture and first contributions](phases/m1.md)

[Milestone](https://github.com/caldofran/open-opal/milestone/2) · Reproduce the build, harden permissions, test low light and prepare digital zoom and Face Lock as independent contributions.

| ID | Issue | Deliverable |
|---|---|---|
| [F1-01](phases/m1.md#f1-01) | [#8](https://github.com/caldofran/open-opal/issues/8) | Reproduce the upstream build and add a synthetic source |
| [F1-08](phases/m1.md#f1-08) | [#9](https://github.com/caldofran/open-opal/issues/9) | Serialize permission requests without blocking the interface |
| [F1-02](phases/m1.md#f1-02) | [#10](https://github.com/caldofran/open-opal/issues/10) | Add a stock UVC path alongside DepthAI |
| [F1-03](phases/m1.md#f1-03) | [#11](https://github.com/caldofran/open-opal/issues/11) | Validate fork signing and extension activation |
| [F1-04](phases/m1.md#f1-04) | [#12](https://github.com/caldofran/open-opal/issues/12) | Separate opening the panel from starting or pausing capture |
| [F1-05](phases/m1.md#f1-05) | [#13](https://github.com/caldofran/open-opal/issues/13) | Expose only controls supported by the selected path |
| [F1-06](phases/m1.md#f1-06) | [#14](https://github.com/caldofran/open-opal/issues/14) | Recover safely from interruptions and stale callbacks |
| [F1-09](phases/m1.md#f1-09) | [#15](https://github.com/caldofran/open-opal/issues/15) | Test signed permissions across three full reboots |
| [F1-07](phases/m1.md#f1-07) | [#16](https://github.com/caldofran/open-opal/issues/16) | Qualify a stable daily camera build |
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
