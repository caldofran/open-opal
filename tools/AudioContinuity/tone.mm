// Reserved, consented test stimulus only. No input, file output, default or volume changes.
#import <AVFAudio/AVFAudio.h>
#include <CoreAudio/CoreAudio.h>
#include <cstring>
#include <cmath>
#include <chrono>
#include <poll.h>
#include <unistd.h>
#include <cstdio>

static bool speakers(AudioDeviceID &id) {
    AudioObjectPropertyAddress addr{kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    UInt32 size = sizeof(id);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, nullptr, &size, &id)) return false;
    UInt32 value = 0;
    addr.mSelector = kAudioDevicePropertyTransportType;
    if (AudioObjectGetPropertyData(id, &addr, 0, nullptr, &size, &value) || value != kAudioDeviceTransportTypeBuiltIn) return false;
    addr.mSelector = kAudioDevicePropertyDataSource;
    addr.mScope = kAudioDevicePropertyScopeOutput;
    return !AudioObjectGetPropertyData(id, &addr, 0, nullptr, &size, &value) && value == 'ispk';
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2 || strcmp(argv[1], "--approved-tone") || !isatty(STDIN_FILENO)) return 1;
        AudioDeviceID id, current;
        if (!speakers(id)) { puts("Internal speaker output not confirmed. No tone."); return 2; }
        AVAudioEngine *engine = [AVAudioEngine new];
        AVAudioPlayerNode *node = [AVAudioPlayerNode new];
        AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channels:1];
        AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:4800];
        buffer.frameLength = 4800;
        for (int i = 0; i < 4800; ++i) buffer.floatChannelData[0][i] = .045 * sin(2 * M_PI * i / 48.);
        [engine attachNode:node];
        if (![engine connect:node to:engine.mainMixerNode format:format error:nil]) return 3;
        if (![engine startAndReturnError:nil] || !speakers(current) || id != current) return 3;
        [node scheduleBuffer:buffer atTime:nil options:AVAudioPlayerNodeBufferLoops completionHandler:nil];
        if (![node playAndReturnError:nil]) return 3;
        using namespace std::chrono;
        constexpr int secondsLimit = 300;
        auto start = steady_clock::now();
        printf("Tone active. Enter to stop. Limit %d s.\n", secondsLimit);
        fflush(stdout);
        pollfd console{STDIN_FILENO, POLLIN, 0};
        const char *reason = "deadline";
        while (steady_clock::now() - start < seconds(secondsLimit)) {
            int status = poll(&console, 1, 100);
            if (status != 0) { reason = status > 0 ? "operator" : "poll error"; break; }
            if (!node.playing || !engine.running) { reason = "playback stopped"; break; }
            if (!speakers(current) || current != id) { reason = "output changed"; break; }
        }
        [node stop];
        [engine stop];
        printf("Tone stopped. Reason %s, elapsed %.3f s.\n", reason,
               duration<double>(steady_clock::now() - start).count());
    }
}
