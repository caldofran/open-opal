// Reserved, consented sessions only. Never opens video or changes the default input.
#import <AVFoundation/AVFoundation.h>
#include "first.hpp"
#include <chrono>
#include <csignal>
#include <iostream>
#include <poll.h>
#include <set>
#include <unistd.h>

using namespace audio;

static double now() {
    using namespace std::chrono;
    return duration<double, std::milli>(steady_clock::now().time_since_epoch()).count();
}

static Stock stock;
static Queue<256> queue;
static std::atomic<unsigned> alerts{0};
static_assert(decltype(alerts)::is_always_lock_free);
static volatile sig_atomic_t cancelled = 0;

static OSStatus receive(AudioDeviceID id, const AudioTimeStamp *, const AudioBufferList *data,
                        const AudioTimeStamp *time, AudioBufferList *, const AudioTimeStamp *, void *) {
    double ms = now();
    if (alerts.load() & unsigned(Fault::overflow)) return noErr; // never bridge dropped metadata
    if (id != stock.device) alerts |= unsigned(Fault::route);
    else if (!data || data->mNumberBuffers != 1 || data->mBuffers[0].mNumberChannels != 2 ||
             data->mBuffers[0].mDataByteSize % 8) alerts |= unsigned(Fault::format);
    else {
        const auto &buffer = data->mBuffers[0];
        unsigned frames = buffer.mDataByteSize / 8;
        double start = time && (time->mFlags & kAudioTimeStampSampleTimeValid) ? time->mSampleTime : NAN;
        if (!queue.push(analyze(static_cast<const float *>(buffer.mData), frames, ms, start)))
            alerts |= unsigned(Fault::overflow);
    }
    return noErr;
}

static OSStatus changed(AudioObjectID, UInt32 count, const AudioObjectPropertyAddress *addresses, void *) {
    for (UInt32 i = 0; i < count; ++i) {
        auto key = addresses[i].mSelector;
        if (key == kAudioDeviceProcessorOverload) alerts |= unsigned(Fault::overload);
        else if (key == kAudioDevicePropertyIOStoppedAbnormally) alerts |= unsigned(Fault::stopped);
        else alerts |= unsigned(Fault::uncertain); // recheck current route and formats
    }
    return noErr;
}

struct Session {
    AudioDeviceIOProcID proc = nullptr;
    std::vector<std::pair<AudioObjectID, AudioObjectPropertyAddress>> listeners;
    bool watch(AudioObjectID object, AudioObjectPropertySelector key, AudioObjectPropertyScope scope = global) {
        AudioObjectPropertyAddress addr{key, scope, kAudioObjectPropertyElementMain};
        if (AudioObjectAddPropertyListener(object, &addr, changed, nullptr)) return false;
        listeners.emplace_back(object, addr);
        return true;
    }
    bool start() {
        return watch(stock.device, kAudioDeviceProcessorOverload) &&
               watch(stock.device, kAudioDevicePropertyIOStoppedAbnormally) &&
               watch(stock.device, kAudioDevicePropertyDeviceIsAlive) &&
               watch(stock.device, kAudioDevicePropertyStreams, input) &&
               watch(stock.stream, kAudioStreamPropertyPhysicalFormat) &&
               watch(stock.stream, kAudioStreamPropertyVirtualFormat) &&
               !AudioDeviceCreateIOProcID(stock.device, receive, nullptr, &proc) &&
               !AudioDeviceStart(stock.device, proc);
    }
    ~Session() {
        if (proc) AudioDeviceDestroyIOProcID(stock.device, proc);
        for (auto &[object, addr] : listeners)
            AudioObjectRemovePropertyListener(object, &addr, changed, nullptr);
    }
};

static void print(const std::string &phase, Row row) {
    std::cout << phase << " buffers=" << row.buffers << " frames=" << row.frames
              << " missing=" << row.missing << " reset_or_overlap=" << row.resets
              << " max_ms=" << row.maxGap << " silent=" << row.silent << " no_tone=" << row.absent
              << " route_change=" << row.has(Fault::route) << " removed=" << row.has(Fault::removed)
              << " abnormal_stop=" << row.has(Fault::stopped)
              << " usb_change=" << row.has(Fault::usb) << " format_change=" << row.has(Fault::format)
              << " overload=" << row.has(Fault::overload) << " queue_loss=" << row.has(Fault::overflow)
              << " uncertain=" << row.has(Fault::uncertain) << " result="
              << (row.outcome() == Outcome::failed ? "failed" :
                  row.outcome() == Outcome::unknown ? "unmeasured" : "clean") << std::endl;
}

static bool authorized() {
    return [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] == AVAuthorizationStatusAuthorized;
}

static void drain(Timeline &trace, Startup *startup, Baseline &gate) {
    Block b;
    while (queue.pop(b)) {
        if (startup) {
            trace.receive(b);
            startup->receive(b);
        } else {
            gate.receive(trace, b);
        }
    }
    trace.row.flags |= alerts.load();
}

// First wait for removal, then require an explicit arm command while absent.
// No IOProc exists yet. The single audio open follows confirmed re-enumeration.
static bool waitForReturn(FirstStart &first, bool disconnected) {
    USB before{};
    VideoMonitor original;
    bool active = false;
    if (!inventory(before)) return false;
    if (disconnected) {
        // Resume only the passive wait after operator-confirmed removal.
        // No previous registry ID survives a process restart.
        if (before[0]) return false;
        first.removed = true;
        std::cout << "USB absent. Previous generation comparison unavailable. Wait for arm." << std::endl;
    } else {
        if (std::find(before.begin(), before.end(), 0) != before.end() ||
            !original.find() || !original.read(active) || active) {
            std::cerr << "Initial USB or physical video idle check failed. Do not disconnect.\n";
            return false;
        }
        first.original = before[0];
        std::cout << "USB present, physical video idle. Waiting for operator removal." << std::endl;
    }
    bool armed = false;
    double deadline = now() + 180000;
    while (!cancelled && now() < deadline) {
        pollfd console{STDIN_FILENO, POLLIN, 0};
        int status = poll(&console, 1, 25);
        if (status < 0 || (status && !(console.revents & POLLIN))) return false;
        USB current{};
        // Passive snapshots can be incomplete while USB interfaces are torn down
        // or published. Never infer absence or open an input from an invalid read.
        if (!inventory(current)) {
            if (status || first.current) return false;
            continue;
        }
        bool wasPresent = !first.removed;
        bool complete = first.returned(current, now());
        if (first.invalid || (first.current && !armed)) return false;
        if (wasPresent && first.removed)
            std::cout << "USB absent. Wait for arm before reconnecting." << std::endl;
        if (status) {
            std::string command;
            if (!std::getline(std::cin, command) || command != "arm" || !first.removed ||
                armed || current[0] || !authorized()) return false;
            armed = true;
            deadline = now() + 120000;
            std::cout << "Armed for one return." << std::endl;
        }
        if (first.current && now() - first.seen > 10000) return false;
        if (!complete) continue;
        Stock candidate;
        if (!candidate.select()) continue;
        if (candidate.ids != current) return false;
        stock = candidate;
        std::cout << "USB return. HAL ready after_ms=" << now() - first.seen << std::endl;
        return true;
    }
    return false;
}

static int observe(bool diagnostic, bool cold, bool disconnected) {
    FirstStart first{0};
    VideoMonitor video;
    Row initial;
    if (cold ? !waitForReturn(first, disconnected) : !stock.select()) {
        std::cerr << "Cannot isolate one stock USB C1 and HAL input. Stop.\n";
        return 2;
    }
    stock.check(initial);
    Session session;
    Startup startup;
    Baseline gate;
    double begin = now();
    Timeline trace(begin);
    if (initial.flags || cancelled || !authorized() || !session.start()) {
        std::cerr << "Preflight or start failed. Stop.\n";
        return 2;
    }
    std::string phase = diagnostic ? "startup-only" : "closed";
    bool complete = false;
    std::cout << "48000 Hz stereo, physical 24-bit PCM, callback float32. "
              << (diagnostic ? "Startup only. Keep Composer closed." : "Wait for baseline.") << std::endl;
    if (cold) std::cout << "Audio started after_usb_ms=" << now() - first.seen << std::endl;
    double nextCheck = 0;
    bool ready = false, reported = false;
    while (!cancelled) {
        pollfd console{STDIN_FILENO, POLLIN, 0};
        int status = poll(&console, 1, 20);
        if (status < 0 || (status && !(console.revents & POLLIN))) break;
        std::string command;
        if (status && (!std::getline(std::cin, command) || command == "stop")) break;
        if (now() >= nextCheck || status || alerts.load()) {
            if (!authorized()) {
                trace.row.note(Fault::uncertain);
                break;
            }
            stock.check(trace.row);
            if (cold) {
                bool active = false;
                bool previous = first.running;
                if ((!video.id && !video.find()) || !video.read(active)) {
                    video.id = 0;
                    if (!first.unavailable(now())) {
                        std::cerr << "Physical video status unavailable. Stop." << std::endl;
                        trace.row.note(Fault::uncertain);
                    }
                } else if (!first.video(active, now())) {
                    std::cerr << "Physical video active before launch. Stop." << std::endl;
                    trace.row.note(Fault::uncertain);
                } else if (active != previous || first.idle == 1) {
                    std::cout << "Video running=" << active << " phase=" << phase
                              << " after_usb_ms=" << now() - first.seen << std::endl;
                }
            }
            nextCheck = now() + 100;
        }
        drain(trace, diagnostic ? &startup : nullptr, gate);
        double edge = now();
        auto row = trace.snapshot(edge);
        if (row.flags || row.missing || row.resets) break;
        if (diagnostic) {
            // Initial lack of signal is the measurement. Stop on any subsequent loss.
            if (startup.lost || status) break;
            if (edge - begin >= 12000) {
                complete = true;
                break;
            }
            continue;
        }
        if (!gate.started) {
            if (edge - begin >= 12000) break;
            if (status) std::cout << "Waiting for signal. Marker rejected." << std::endl;
            continue;
        }
        if (!reported) {
            print("startup", gate.initial);
            std::cout << "leading_zero_frames=" << gate.onset.zeroFrames
                      << " first_tone_ms=" << gate.onset.firstTone
                      << " Waiting for ten seconds of stable tone." << std::endl;
            reported = true;
        }
        if (row.outcome() == Outcome::failed) break;
        if (!ready && trace.tenSeconds() &&
            ((phase == "closed" && (!cold || first.ready())) || phase == "tail")) {
            ready = true;
            if (phase == "tail") {
                complete = true;
                break;
            }
            std::cout << "Baseline ready. Mark launch before opening Composer." << std::endl;
        }
        if (!status) continue;
        if (!row.buffers || !accepts(phase, command, ready)) {
            std::cout << "Marker rejected. Wait or stop." << std::endl;
            continue;
        }
        if (cold && command == "launch" && !first.launch(edge)) break;
        print(phase, row);
        trace.mark(edge);
        phase = command;
        ready = false;
        std::cout << "Measuring " << phase << std::endl;
    }
    if (AudioDeviceStop(stock.device, session.proc)) trace.row.note(Fault::uncertain);
    double stopped = now();
    if (authorized()) {
        stock.check(trace.row);
        drain(trace, diagnostic ? &startup : nullptr, gate);
    }
    else trace.row.note(Fault::uncertain);
    if ((!complete || cancelled) && trace.row.outcome() != Outcome::failed) trace.row.note(Fault::uncertain);
    auto final = trace.snapshot(stopped);
    if (diagnostic) {
        std::cout << "first_callback_ms=" << startup.first - begin
                  << " leading_zero_frames=" << startup.zeroFrames
                  << " first_tone_from_first_callback_ms=" << startup.firstTone
                  << " tone_buffers=" << startup.tones << " weak_buffers=" << startup.weak
                  << " lost_after_tone=" << startup.lost << " callback_max_ms=" << startup.maxInterval
                  << " stop_tail_ms=" << stopped - startup.last << std::endl;
    }
    if (cold) {
        std::cout << "prelaunch_idle_checks=" << first.idle << " video_starts=" << first.starts
                  << " first_video_after_launch_ms=" << first.firstRun - first.launched
                  << " first_audio_after_usb_ms=" << gate.onset.first - first.seen << std::endl;
    }
    if (!diagnostic && !reported && gate.started) print("startup", gate.initial);
    print(!diagnostic && !gate.started ? "startup" : phase, final);
    return final.outcome() == Outcome::clean ? 0 : 1;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        bool diagnostic = argc == 2 && std::string(argv[1]) == "--reserved-startup";
        bool disconnected = argc == 2 && std::string(argv[1]) == "--reserved-absent";
        bool cold = disconnected || (argc == 2 && std::string(argv[1]) == "--reserved-first");
        if (!isatty(STDIN_FILENO) || (!cold && !diagnostic && (argc != 4 || std::string(argv[1]) != "--reserved-c1" ||
            !std::set<std::string>{"first", "subsequent", "unknown"}.count(argv[2]) ||
            !std::set<std::string>{"held", "later", "unknown"}.count(argv[3])))) {
            std::cerr << "Requires consent, exclusive reservation and an interactive terminal. See README.\n";
            return 2;
        }
        if (!authorized()) {
            std::cerr << "No existing microphone authorization. Stop.\n";
            return 2;
        }
        if (!diagnostic && !cold) std::cout << "Video start=" << argv[2] << " input since enumeration=" << argv[3] << std::endl;
        std::signal(SIGINT, [](int) { cancelled = 1; });
        std::signal(SIGTERM, [](int) { cancelled = 1; });
        return observe(diagnostic, cold, disconnected);
    }
}
