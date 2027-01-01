# Physical C1 audio observer

Standalone diagnostic for [F0-09](https://github.com/caldofran/open-opal/issues/37). The application and its extensions do not use this code. Build from the repository root on macOS. Only the first executable below is safe to run offline.

```sh
rtk mkdir -p build/audio
rtk clang++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined tools/AudioContinuity/test.cpp -o build/audio/test
rtk ./build/audio/test
rtk plutil -lint tools/AudioContinuity/Info.plist
rtk clang++ -std=c++17 -Wall -Wextra -Werror -O2 -fmodules-cache-path=build/audio/cache -fmodules tools/AudioContinuity/main.mm -framework CoreAudio -framework IOKit -framework CoreMediaIO -framework AVFoundation -framework Foundation -Wl,-sectcreate,__TEXT,__info_plist,tools/AudioContinuity/Info.plist -o build/audio/AudioContinuity
```

## Reserved sessions only

1. Obtain explicit consent for the observer, microphone, USB/HAL metadata, Composer video and the specific transitions. Check global reservations in the fork, claim a single exclusive slot and confirm with the operator that no call or recording is active. Follow the [workflow](../../docs/roadmap/workflow.md) and [permission matrix](../../docs/roadmap/permissions.md). Stop if consent, coverage or setup is unclear. Never use a second controller.
2. Start with Composer and other capture apps closed. Confirm one stock C1, fixed connection, lighting, non-personal moving target and a steady external 1 kHz tone at a comfortable level. Keep the sound source fixed throughout. Verify its actual deadline spans the trial and record its stop reason. A source outage invalidates attribution of a missing tone. Record selection, profile and pause for restoration. Do not warm up video, even for discovery. In ordinary trials leave USB and power untouched. An operator-led reconnect requires a separate explicit request and the procedure below.
3. Classify the next physical video start since USB enumeration as `first`, `subsequent` or `unknown`, and the input history as `held` since near enumeration, opened `later` or `unknown`. Use known history only. Record relative timing if available. Keep unknowns if automatic activation or hidden state makes order ambiguous. A preview or virtual client opening does not prove a new physical stream.
4. Only then run `rtk bypass ./build/audio/AudioContinuity --reserved-c1 unknown unknown` in a terminal, replacing each classification when supported. The tool requires existing microphone authorization and never requests it. Stop on any prompt, loss, ambiguity, refusal or setup request. Never change permissions or install a utility to continue. Type `stop` or interrupt to abandon the observation.
5. Keep Composer closed while the observer counts the initial zero prefix and reports the startup row through the first qualifying tone buffer. This buffer can contain both silence and tone. The first qualifying buffer must arrive within the initial observation window (12 s). Only subsequent buffers count toward the baseline. The same IOProc, expected sample position and receipt clock continue throughout. Any subsequent tone loss or any transport, timing or format fault stops the trial.
6. Wait for **Baseline ready**. Enter each marker on its own line, wait for the **Measuring** acknowledgment, then perform the named action manually. Leave several seconds of observation per action, especially after first video. The tool has no control over Composer or video. Do not queue markers. Keep watching for errors before continuing.

| Marker | Operator action or observation |
|---|---|
| `launch` | Open Composer once. Include setup time in this interval. |
| `idle`, `auto` | Mark observed idle or automatic activation as applicable. Record skipped states. |
| `on`, `physical` | Explicitly activate video if needed. Separately mark independent evidence of physical streaming if available. |
| `attach`, `detach` | Optional virtual viewer changes only with separate client consent. Never select direct video for discovery. |
| `change`, `restore` | Apply one approved reversible setting, then restore it on its own edge. |
| `pause`, `resume` | Manually pause. Check for unintended restart. Resume only on explicit operator action. |
| `off`, `quit` | Switch video off, then exit Composer. |
| `tail` | Enter after confirmed exit. Let the observer finish automatically after at least ten more seconds of signal. |

Stop at the first failure. Restore selections, setting, profile, manual pause and app state. Confirm stock recovery only within consent and without overriding pause. Record unavailable checks. Release the slot in the issue even after an aborted trial. Never reopen or switch the observer to mask a failure. Keep only sanitized aggregates. Note the video evidence, skipped actions, requester and dialogs separately. A clean row covers only the observed interval. The operator must verify action coverage.

## Operator-led first start after USB enumeration

Only when specifically requested, reserve the C1 after confirming the idle window and operator consent for one disconnect and reconnect, passive USB/HAL and Core Media I/O metadata, microphone, tone and local Composer video. The operator handles the cable. Keep the same C1 and port. Never open video to check its state.

1. With Composer closed and the C1 still attached, run `rtk bypass ./build/audio/AudioContinuity --reserved-first` in a terminal. Require the initial USB present and physical video idle message before asking for removal.
2. Wait for the operator to disconnect the C1 alone. Require the USB absent message. Start the controlled tone and confirm it is active. Type `arm` while the C1 is absent. Only after acknowledgment ask the operator to reconnect. The passive wait expires after three minutes, or two minutes from arming. An input line other than the expected command aborts the wait.
3. The tool polls for a different USB generation, waits up to ten seconds from detection for one matching audio input, and opens it once. It reports relative times from first USB observation. No audio stream spans deliberate removal. Do not retry if setup fails.
4. Allow up to five seconds from observed USB return for the first readable physical video status. Missing status never counts as idle. Require ten seconds of sampled idle status as well as the ten-second tone gate before launch. Any later unreadable status stops the trial. Use the manual markers above. If video starts before the launch marker, stop. Check that the selected physical device reports running during the trial. A missing transition leaves first start unverified even if the UI indicates activity. Stop, restore and release as above.

If the passive process ended during the coordinated removal **before any input opened**, the operator can keep the C1 unplugged. Within the same reservation, `rtk bypass ./build/audio/AudioContinuity --reserved-absent` verifies absence and resumes at step 2. The old registry ID is unavailable in this case. Report the observed absence and return without claiming a direct generation comparison. Never use this to reopen an input after an audio fault.

The observer reads `kCMIODevicePropertyDeviceIsRunningSomewhere` for the physical C1 model or exact USB name. It creates no video input. Polling begins after audio opens, roughly every 100 ms plus marker checks. Short activity or activity before the first sample may be missed. Report the first observed running edge, the scope of any blind interval and the launch marker separately. These values do not identify a process or prove fresh video.

## Optional Mac speaker stimulus

For reproducibility on macOS 27, build the local 1 kHz source offline with the following command.

```sh
rtk clang++ -std=c++17 -Wall -Wextra -Werror -fobjc-arc -fmodules -fmodules-cache-path=build/audio/cache tools/AudioContinuity/tone.mm -framework CoreAudio -framework AVFAudio -framework Foundation -o build/audio/tone
```

Only with explicit speaker consent during the same reserved slot, run `rtk bypass ./build/audio/tone --approved-tone` in a separate terminal. This uses a low digital amplitude and leaves system volume and mute unchanged. It requires the internal speakers as the current default output and checks the route during playback. Stop on any unexpected output. Wait for the active message before starting the observer. Press Enter to stop immediately after observation and check the elapsed time and stop reason. The five-minute upper bound uses a monotonic clock. Playback status alone cannot verify acoustic delivery.

## Separate startup diagnostic with Composer closed

For an explicitly authorized audio-only trial, use the same exclusive reservation, idle check, single C1, existing mic grant, passive metadata and controlled tone prerequisites. Confirm the generator is active before opening the input. Leave video and Composer closed throughout. Run only `rtk bypass ./build/audio/AudioContinuity --reserved-startup`. Any input line stops the diagnostic. Stop the tone and release the slot on exit.

This mode observes initial silence or below-threshold signal for up to 12 seconds. It stops early on loss after tone detection, input or timing faults, or cancellation. It accepts no transition markers. A failed signal check stays failed even if the tone later appears. Never use this mode to precondition a Composer trial.

- `leading_zero_frames` counts consecutive frames with both channels zero from the first sample, including partial buffers. Divide by 48 for milliseconds at 48 kHz. A nonzero sample alone does not establish a tone.
- `first_callback_ms` includes listener setup. `first_tone_from_first_callback_ms` measures receipt of the first qualifying buffer relative to first receipt. `callback_max_ms` excludes setup and teardown. `stop_tail_ms` measures final receipt to stop. These are host intervals, separate from sample duration.
- `weak_buffers` counts nonqualifying buffers with at least 25% of a channel’s energy at 1 kHz below the absolute threshold. An unavailable first tone is printed as `nan`.

## Reading the counters

- Selection requires one stock registry match with the four UAC/UVC interfaces and one USB HAL model match with a single input stream, following [F0-08](../../docs/roadmap/reports/F0-08.md). This assumes a single known C1. There is no serial correlation. The IOProc binds once to that device. The default route is never followed or changed. Registry generations and stream identity stay local. HAL listeners supplement checks roughly every 100 ms and at markers. Polling can miss transient changes. A changed generation fails even with the same name. An ambiguous notification alone leaves continuity unmeasured.
- The accepted format is physical 48 kHz stereo 24-bit PCM and HAL interleaved stereo float32 at the same rate. No negotiation or conversion by this tool. Each callback needs at least 192 frames. At least one channel must contain a 1 kHz component with estimated power ≥ −50 dBFS relative to unit mean square and ≥ 25% of that channel's energy. This is a fixed diagnostic threshold, uncalibrated on hardware. Check the source independently. Silence and a missing tone fail the signal check. A short buffer, nonfinite value or invalid clock leaves evidence incomplete. The detector cannot certify both channels, sub-buffer continuity or sound provenance.
- Frame counts are per stereo frame. Sample positions span markers. A forward jump counts missing frames, an overlap or backward jump counts a reset candidate. The maximum monotonic receipt interval includes the tail to the marker and the full interval spanning the marker in the following row. A delayed callback alone does not count as lost frames. A pending gap over one second stops observation as unmeasured. Baseline and tail each require ≥ 480000 frames and ≥ 10 seconds between the first and last receipts. A failed startup signal check remains visible separately even when a later baseline is clean. No later phase can reset a failed baseline.
- Only timing, frame counts and signal classifications enter the bounded queue. No audio leaves the callback. Queue loss, processor overload and absent evidence stop the trial as unmeasured unless a failure was independently established. Abnormal I/O stop is a delivery failure. No process attribution is attempted. Observer activity says nothing about Composer's own use of audio.
