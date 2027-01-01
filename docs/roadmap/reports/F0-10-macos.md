# F0-10 · Can a hybrid C1 controller work on macOS?

**Composer Research · [#38](https://github.com/caldofran/open-opal/issues/38) · [Main report](F0-10.md) · [Linux behavior](F0-10-hybrid.md)**

**Decision for [#7](https://github.com/caldofran/open-opal/issues/7).** Keep the daily candidate on stock AVFoundation video, verified public controls and client-owned physical audio. A macOS host prototype using fakes is feasible now. A real hybrid session with advanced controls and recovered sound is plausible but unverified. The reviewed restart-based architecture cannot meet continuous audio across activation and exit. It also depends on device components for which redistribution rights were not established.

| Candidate | What the evidence supports | Decision |
|---|---|---|
| Stock video and standard UVC controls | [#36](https://github.com/caldofran/open-opal/blob/81f7c1b049c9c27df40d9ba36061ad945ea5a79d/docs/roadmap/reports/F0-08.md) saw UVC, audio and a vendor interface. [Advertised controls](F0-10-revive.md) still need physical verification. | Prioritize #37, #39 and #40. Expose a verified subset. No host-supplied vendor firmware required. |
| Additional control channel while the original USB session survives | A vendor interface exists. The [Linux authors](https://github.com/fidecastro/opal-controller/blob/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc/README.md#L28-L46) report no usable advanced channel in the normal stored runtime. No supported macOS contract identified. | Reconsider if an authorized public interface becomes available. Do not equate bulk endpoints with an active protocol. |
| Host-managed hybrid session | Linux can run USB video, device-generated USB audio and host controls together **after** a restart. | Separate research candidate only if the product explicitly accepts interrupted audio in an opt-in mode and all other gates below pass. Never a fallback. |
| Existing Open Opal DepthAI path | [F0-06](F0-06.md) measured loss of both stock functions and later recovery. | Preserve as a distinct advanced option. Adding host microphone permission cannot recreate a missing UAC function. |

## Technical feasibility

**The portable part is the control logic.** The controller's [CMake split](https://github.com/fidecastro/opal-controller/blob/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc/CMakeLists.txt#L13-L48) separates C++17 policy and abstract ports from the hardware and operating-system adapters. Five host translation units passed an arm64 syntax check below. This says nothing about ABI compatibility, linking the device SDK, obtaining USB access, or successful operation.

| Linux responsibility | macOS boundary for an original implementation | Limit or test |
|---|---|---|
| [sysfs discovery and V4L2](https://github.com/fidecastro/opal-controller/blob/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc/adapters/src/system.cpp#L62-L136) | Use IOKit notifications and descriptors for topology. Bind exactly one physical AVFoundation video input to a connection generation and deliver timestamped pixel buffers to the renderer. | No Linux video device files on macOS. Reject ambiguous matches and virtual feedback. A name match after enumeration cannot preserve identity or continuity. |
| XLink commands and telemetry | Keep an optional controller separate from frame transport. The Swift host owns authorization and pause. A narrow, versioned interface carries capabilities, requests, outcomes and telemetry. | The existing [bridge](../../../Sources/OpalBridge/include/OpalBridge.h) opens a different runtime. Do not run that opener alongside stock video. Distinguish acknowledgement, fresh readback and optical effect. |
| [Linux socket service](https://github.com/fidecastro/opal-controller/blob/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc/adapters/src/system.cpp#L251-L303) | Simulate in process first. If two SDK generations eventually need to coexist, evaluate one signed, unprivileged XPC worker per active backend with a verified host and bounded queues. | A separate process isolates symbols and crashes. It does not grant USB rights or keep a camera alive after worker failure. No automatic reconnect across pause or generation changes. |
| [PipeWire and WirePlumber policy](https://github.com/fidecastro/decomposer/blob/950830fda8a8c93e01a8d0dc5aca035e155e2c58/src/opal_c1/daemon.py#L938-L989) | Leave Apple USB audio and Core Audio ownership with the client. A separately consented diagnostic observer measures actual sample delivery. | The host cannot promise that another program will refrain from opening the mic. Do not disable, delay, reroute or reopen that program's input. No video-only host mic request. |
| Virtual publication | Reuse the fork's renderer and [Core Media I/O extension](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o). Keep hardware ownership out of the extension. | Client demand cannot override manual pause. A virtual camera can survive a source outage with an inactive frame. That does not preserve physical audio. |

### The most important USB constraint

The [2.15.1 dependency pin](https://github.com/luxonis/depthai-core/blob/b6e5f3bc9ac1473c0a91012611a6f7f9d97c384d/cmake/Hunter/config.cmake#L8-L13) resolves to XLink `b7d8e60`. Its [non-Windows USB open path](https://github.com/luxonis/XLink/blob/b7d8e6009ceb5b2278212e3f2a57f5f76e8df5d9/src/pc/PlatformDeviceControl.c#L354-L409) attempts driver detach before claiming interface zero. It does not branch on the detach result. [libusb's macOS FAQ](https://github.com/libusb/libusb/wiki/FAQ#how-can-i-run-libusb-applications-under-macos-if-there-is-already-a-kernel-extension-installed-for-the-device-and-claim-exclusive-access) warns that capture can affect drivers across a composite device. A request naming one interface does not guarantee isolation.

Check the actual linked backend. For comparison, the [fork's Darwin libusb implementation](https://github.com/luxonis/libusb/blob/b7e4548958325b18feb73977163ad44398099534/libusb/os/darwin_usb.c#L2439-L2480) ignores the interface argument for detach and can re-enumerate the device. Even its [claim path](https://github.com/luxonis/libusb/blob/b7e4548958325b18feb73977163ad44398099534/libusb/os/darwin_usb.c#L1448-L1476) can set a configuration when the interface is missing. This is a source-level risk, not an observed detach on this Mac or proof that Linux linked that libusb revision.

A candidate must leave the existing video and audio drivers bound. Reject any path that needs device capture, driver displacement, reconfiguration, elevated access or a protection change. Separate ordinary UVC class requests on the control pipe from any bulk-channel claim. A successful descriptor read in #36 proves neither. A reset-based design already fails the daily gate even if the later claim is harmless.

### Dependencies and build isolation

| Layer | Evidence and consequence |
|---|---|
| Controller | [v1.1.0](https://github.com/fidecastro/opal-controller/blob/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc/deps/build.sh#L19-L62) uses CMake 3.31.6, Ninja, patched depthai-core 2.15.1, Opal's depthai-shared `d4200a6` and extra node definitions. Positional graph compatibility is claimed by the project. Changing headers or linking a newer SDK needs independent validation. |
| Native SDK | [Dependency manifest](https://github.com/luxonis/depthai-core/blob/b6e5f3bc9ac1473c0a91012611a6f7f9d97c384d/cmake/depthaiDependencies.cmake) includes Hunter, XLink, libnop, FP16, archive/compression libraries, JSON and logging. [XLink](https://github.com/luxonis/XLink/blob/b7d8e6009ceb5b2278212e3f2a57f5f76e8df5d9/cmake/XLink.cmake#L20-L33) includes a macOS compatibility source and resolves libusb from the host. [Its build](https://github.com/luxonis/XLink/blob/b7d8e6009ceb5b2278212e3f2a57f5f76e8df5d9/CMakeLists.txt) enables a TCP/IP transport as well. Verify USB-only behavior separately. |
| Fork | [#8 build evidence](https://github.com/caldofran/open-opal/blob/5c3ef88d72c22f7e16c1e85fb8691c5c11e9e4da/docs/roadmap/reports/F1-01.md) uses depthai-core 2.30.0, shared `e8d92d4`, XLink `82839cb` and a pinned libusb fork. The [bootstrap](../../../scripts/bootstrap.sh) also applies platform, USB-only and boot safety changes. That successful build does not validate the older stack. Avoid mixing headers, global symbols, Hunter caches, generated packages or runtime search paths. |
| Hidden build inputs | [2.15.1 CMake](https://github.com/luxonis/depthai-core/blob/b6e5f3bc9ac1473c0a91012611a6f7f9d97c384d/CMakeLists.txt#L262-L349) selects local or remote device binaries and invokes a bootloader downloader **before** the resource compilation conditional. Turning off resource embedding alone is insufficient. Neither SDK bootstrap nor configuration was run for this review. A host-only build must exclude these paths before configuration. |
| Device components | [decomposer's release manifest](https://github.com/fidecastro/decomposer/blob/950830fda8a8c93e01a8d0dc5aca035e155e2c58/src/opal_c1/core/hybrid_setup.py#L13-L22) expects a vendor runtime, sensor tuning and a detection model. [The controller](https://github.com/fidecastro/opal-controller/blob/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc/README.md#L126-L141) also relies on microphone and UAC graph support. Neither the general SDK nor a host mock proves compatibility across C1 revisions. |

## Permissions and distribution on macOS

- **Host and clients.** Follow [P1–P6](../permissions.md). The [project manifest](../../../project.yml) has a hardened, unsandboxed host with camera and USB keys and a sandboxed camera extension. [Camera authorization](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media), accessory approval, raw USB availability, extension activation, client camera consent and client microphone consent are separate decisions. Never interpret a transport timeout as a reason to prompt or change mode.
- **Driver strategy.** Start in user space. Apple's [USB entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.device.usb) addresses sandbox access. It cannot confer ownership of interfaces held by other drivers. [USBDriverKit](https://developer.apple.com/documentation/usbdriverkit) would be a different driver project with [entitlement review](https://developer.apple.com/documentation/driverkit/requesting-entitlements-for-driverkit-development), matching and deployment obligations. No demonstrated need or assurance it resolves the audio problem.
- **Packaging.** Evaluate Developer ID distribution with [the fork's signing checklist](../../SIGNING.md), stable identities, individually signed nested code, hardened runtime, [notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and real extension activation. No dynamic loading of untrusted modules or relaxation of library validation. The [Mac App Store rules](https://developer.apple.com/app-store/review/guidelines/) in 2.4.5 require sandboxing. Review code delivery under 2.5.2 separately. Store eligibility of a device-runtime design is unresolved. Neither notarization nor store approval supplies intellectual property rights.

## Rights and licensing assessment

This technical review does not determine legal clearance. Spain and the EU are illustrative. US issues are included because the published terms select California law. Before relying on an exception, review the purchase channel, accepted terms, intended markets, commercial status, mandatory rules and proposed acts with counsel.

### Separate the artifacts

| Item | Evidence | Distribution action |
|---|---|---|
| Host source | MIT notices for [opal-controller](https://github.com/fidecastro/opal-controller/blob/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc/LICENSE), [decomposer](https://github.com/fidecastro/decomposer/blob/950830fda8a8c93e01a8d0dc5aca035e155e2c58/LICENSE), [depthai-core](https://github.com/luxonis/depthai-core/blob/b6e5f3bc9ac1473c0a91012611a6f7f9d97c384d/LICENSE) and [Opal's shared fork](https://github.com/Opal-Camera/depthai-shared/blob/d4200a64ff24af040dec089168377c4e9e12e020/LICENSE). [Controller notices](https://github.com/fidecastro/opal-controller/blob/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc/THIRD-PARTY-NOTICES.md) identify upstream patch material. | Preserve copyright and permission notices with covered copies or substantial portions. Audit per-file exceptions and actual transitive components. This review imports none into the fork. These grants do not establish rights to the camera's embedded image, calibration or models. |
| XLink | [Pinned source](https://github.com/luxonis/XLink/blob/b7d8e6009ceb5b2278212e3f2a57f5f76e8df5d9/src/pc/PlatformDeviceControl.c#L1-L4) declares [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0). | Retain applicable notices, include the license, identify modified files and carry any required NOTICE attribution. Verify the whole revision before shipping. |
| libusb | The [fork backend](https://github.com/luxonis/libusb/blob/b7e4548958325b18feb73977163ad44398099534/libusb/os/darwin_usb.c#L1-L18) identifies LGPL 2.1 or later. [Sections 4–6](https://github.com/luxonis/libusb/blob/b7e4548958325b18feb73977163ad44398099534/COPYING) govern source availability and combinations under 2.1. The Linux controller's actual library is host-dependent. | Inventory the exact linked builds. Plan notices, license, corresponding library source, permitted modification/debugging and a compliant replacement or relinking route. A dylib filename alone is insufficient. Test rebuild/relink feasibility with [Apple library validation](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.disable-library-validation) intact. Do not distribute signing credentials. |
| Vendor and third-party device content | [Opal terms](https://op.al/terms), dated May 22, 2023, sections 5–7 and 9. The personal software grant is limited. The restrictions expressly address embedded firmware, copying, derivatives, modification, distribution, interference and reverse engineering, subject to applicable law. Third-party licenses remain separate. | No affirmative grant identified for copying an image into a separate host distribution, preparing an alternate runtime, or supplying tuning or detection assets. Verify each item's owner, authorized acts and distribution scope. Owning the camera, keeping flash unchanged, or requiring users to provide files does not settle those questions. |

### Jurisdiction and intended acts

- **Independent behavior.** [Directive 2009/24/EC](https://eur-lex.europa.eu/legal-content/EN/TXT/?uri=CELEX%3A32009L0024), Articles 1 and 5(3), and [SAS Institute, C-406/10](https://eur-lex.europa.eu/legal-content/EN/TXT/?uri=CELEX%3A62010CJ0406) distinguish functionality from protected expression and permit specified observation during authorized use. Document public behavior separately from implementation. Do not copy expressive code, manuals or data. Independent development reduces copying risk but does not settle contract, patent, trade secret or asset rights.
- **Copies and interoperability.** Article 4 covers temporary as well as permanent reproduction. Articles 5–6 distinguish necessary use, backup and narrowly conditioned interoperability acts. Article 6 concerns indispensable information for independent program interoperability, when unavailable, obtained by eligible persons and limited to necessary portions, use and disclosure. Article 8 invalidates contrary contract terms for Article 6 and Article 5(2)–(3). A working copy for a different runtime cannot simply be classified as a backup. A dependency on the original executable for every session raises a different question from learning an interface.
- **Spain, if applicable.** [Intellectual Property Act, Articles 99–100](https://www.boe.es/buscar/act.php?id=BOE-A-1996-8930#a100) and [Trade Secrets Act, Article 2](https://www.boe.es/buscar/act.php?id=BOE-A-2019-2364#a2) require separate analysis of lawful use, purpose, necessity, availability of information and valid restrictions on observation. [Rome I, Article 6](https://eur-lex.europa.eu/legal-content/EN/TXT/?uri=CELEX%3A32008R0593) can preserve mandatory consumer protections for qualifying contracts despite a choice of law. Applicability depends on residence, directed activity and consumer status.
- **US review.** [Opal section 16.2](https://op.al/terms) names California. [17 USC §117](https://www.law.cornell.edu/uscode/text/17/117) has specific copy-ownership, essential-step and archival conditions. [§1201(f)](https://www.law.cornell.edu/uscode/text/17/1201) has a limited interoperability provision. Neither establishes broad permission for a replacement software distribution. No assessment of a specific protection mechanism was made. No circumvention or device modification is part of this proposal.

**Practical boundary.** Public standards, original mock implementations and independent behavior tests can progress now. Before any vendor-dependent experiment, identify the exact acts and materials, seek a documented supported interface or explicit rights covering local use and obtain a jurisdiction-specific assessment if relying on a statutory basis. Before distribution, separately clear reproduction, delivery and sublicensing where needed, plus all third-party notices and terms under [#32](https://github.com/caldofran/open-opal/issues/32). This report establishes neither local runtime authorization nor shipping clearance.

## Offline verification and next decisions

Tested on Apple silicon with macOS 27.3.1, SDK 27.3, Apple Clang 21, arm64 deployment target 14.0. Fork base `081e32b`. Only public host files and Apple SDK headers were used for compilation. We did not launch a camera app, run the controller, configure the device SDK, access firmware or hardware, request permissions or open streams.

| Check | Expected and observed | Scope |
|---|---|---|
| C++17 host sources | Five translation units accepted by Apple Clang. Verified all five, nine headers and the license against the GitHub object IDs for the pinned revision. | Syntax only. No linking, device adapters, device resources or third-party tests. |
| Apple interfaces | AVFoundation, Core Media I/O, Core Audio HAL observer and IOKit control/bulk declarations type-check. | Header availability only. No access, bandwidth or coexistence measurement. |
| Linux dependencies | Separate negative probes failed as expected for the V4L2 header and three Linux socket identifiers. | The adapter cannot compile unchanged with this SDK. |
| Hardware, audio, permissions and distribution | No live exercise or new timing, recovery, signing or continuity data. No hardware reservation or settings change. | Unmeasured. No rollback required. |

For the first command use an isolated source-only directory with the [MIT license](https://github.com/fidecastro/opal-controller/blob/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc/LICENSE), the five named translation units and the corresponding public headers under `core/include/opalctl/core` (control, event, focus, model, session), `app/include/opalctl/app` (autofocus, service, session_runner) and `ports/include/opalctl/ports` (ports), all with suffix `.hpp` from [058a3ac](https://github.com/fidecastro/opal-controller/tree/058a3acd0dca0043f6f8ce4b06dac6f9af94aecc). No clone, CMake step or build script is needed. The SDK probes are independent. The last two commands intentionally produce diagnostics.

```sh
rtk clang++ -std=c++17 -arch arm64 -mmacosx-version-min=14.0 -fsyntax-only -Wall -Wextra -Icore/include -Iapp/include -Iports/include core/src/core.cpp core/src/focus.cpp app/src/session_runner.cpp app/src/service.cpp app/src/autofocus.cpp

rtk clang++ -arch arm64 -mmacosx-version-min=14.0 -std=c++17 -fsyntax-only -x objective-c++ - <<'MM'
#import <AVFoundation/AVFoundation.h>
#import <CoreMediaIO/CoreMediaIO.h>
#import <CoreAudio/AudioHardware.h>
#import <IOKit/usb/IOUSBLib.h>
#if __has_include(<linux/videodev2.h>)
#error Unexpected Linux SDK
#endif
using Control = decltype(IOUSBDeviceInterface942::DeviceRequestTO);
using Bulk = decltype(IOUSBInterfaceInterface942::ReadPipeTO);
using Observer = decltype(&AudioObjectAddPropertyListenerBlock);
void boundary(AVCaptureVideoDataOutput *, CMIOExtensionProvider *, CMSampleBufferRef);
MM

rtk clang++ -arch arm64 -mmacosx-version-min=14.0 -std=c++17 -fsyntax-only -x c++ - <<'CPP'
#include <linux/videodev2.h>
CPP

rtk clang++ -arch arm64 -mmacosx-version-min=14.0 -std=c++17 -fsyntax-only -x c++ - <<'CPP'
#include <sys/socket.h>
#include <unistd.h>
#include <fcntl.h>
constexpr int options = SOCK_CLOEXEC | SOCK_NONBLOCK;
using Accept = decltype(&accept4);
CPP
```

**Handoff to integration.** Keep this decision separate from the [Linux timing observations](F0-10-hybrid.md). No new hardware slot is requested.

1. **Now, without device dependencies.** Simulate one selected camera, capabilities and an independent sample clock using [#8's synthetic contracts](https://github.com/caldofran/open-opal/blob/5c3ef88d72c22f7e16c1e85fb8691c5c11e9e4da/docs/roadmap/development.md). Inject a stale control reply, same-name replacement, silence with advancing sample positions, a worker crash and a late permission reply after pause. Reject stale generations and unexpected restarts. A simulated reset must fail continuity even when the stream returns.
2. **Before considering a separate experimental mode.** Use #37 and #39 to identify any indispensable control gap. Require product agreement on interruption, rights review, an isolated and audited dependency build, a non-displacing transport after startup, explicit opt-in and a recovery plan. Do not assume Linux timings, interfaces or graph compatibility apply to either C1 generation.
3. **Daily qualification stays independent.** #40 and [#16](https://github.com/caldofran/open-opal/issues/16) require verified control effects, continuous physical signal and samples on the same route, no host audio request, authoritative pause and signed recovery evidence. A hybrid implementation with a restart inside that interval remains ineligible regardless of its later audio quality.
