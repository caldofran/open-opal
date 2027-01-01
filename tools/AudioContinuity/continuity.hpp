#pragma once
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <string_view>

namespace audio {

enum class Signal { tone, silent, absent, unknown };
enum class Outcome { clean, failed, unknown };
enum class Fault : unsigned {
    route = 1, usb = 2, format = 4, removed = 8,
    overflow = 16, overload = 32, uncertain = 64, stopped = 128
};

// Goertzel at 1 kHz, interleaved stereo float at 48 kHz. No retained audio.
inline Signal checkTone(const float *samples, unsigned frames, bool *dominant = nullptr) {
    if (!samples || frames < 192) return Signal::unknown;
    constexpr double coefficient = 1.9828897227476208; // 2 cos(2 pi / 48)
    bool present = false, silent = true;
    for (unsigned channel = 0; channel < 2; ++channel) {
        double a = 0, b = 0, energy = 0;
        for (unsigned i = 0; i < frames; ++i) {
            double x = samples[2*i + channel];
            if (!std::isfinite(x)) return Signal::unknown;
            energy += x*x;
            double next = x + coefficient*a - b;
            b = a;
            a = next;
        }
        double power = 2 * (a*a + b*b - coefficient*a*b) / frames;
        silent &= energy == 0;
        if (dominant && energy > 0 && power >= .25 * energy) *dominant = true;
        present |= power >= frames * 1e-5 && power >= .25 * energy;
    }
    return present ? Signal::tone : silent ? Signal::silent : Signal::absent;
}

struct Block {
    double ms, start; // monotonic callback receipt and independent HAL sample position
    unsigned frames;
    Signal signal;
    unsigned leading = 0;
    bool dominant = false;
};

inline Block analyze(const float *samples, unsigned frames, double ms, double start) {
    Block b{ms, start, frames, Signal::unknown};
    b.signal = checkTone(samples, frames, &b.dominant);
    if (b.signal != Signal::unknown) {
        while (b.leading < frames && samples[2*b.leading] == 0 && samples[2*b.leading+1] == 0)
            ++b.leading;
    }
    return b;
}

// Aggregate startup observations without retaining samples.
struct Startup {
    double first = NAN, last = NAN, firstTone = NAN, maxInterval = 0;
    uint64_t zeroFrames = 0;
    unsigned tones = 0, weak = 0;
    bool lost = false, leading = true;

    void receive(Block b) {
        if (std::isnan(first)) first = b.ms;
        else maxInterval = std::max(maxInterval, b.ms - last);
        last = b.ms;
        if (leading) {
            zeroFrames += b.leading;
            leading = b.leading == b.frames;
        }
        if (b.signal == Signal::tone) {
            if (!tones) firstTone = b.ms - first;
            ++tones;
        } else {
            if (tones) lost = true;
            if (b.signal == Signal::absent && b.dominant) ++weak;
        }
    }
};

// One IOProc producer, one control thread. A full queue invalidates the run.
template<size_t N> class Queue {
    static_assert(std::atomic<size_t>::is_always_lock_free);
    std::array<Block, N> data{};
    std::atomic<size_t> read{0}, write{0};
public:
    bool push(Block block) {
        auto slot = write.load(), next = (slot + 1) % N;
        if (next == read.load()) return false;
        data[slot] = block;
        write.store(next);
        return true;
    }
    bool pop(Block &block) {
        auto slot = read.load();
        if (slot == write.load()) return false;
        block = data[slot];
        read.store((slot + 1) % N);
        return true;
    }
};

using USB = std::array<uint64_t, 5>; // parent, UAC control/stream, UVC control/stream

// Only an operator-coordinated trial can establish a new USB generation.
// Keep the evidence of early video or a second USB interruption sticky.
struct FirstStart {
    uint64_t original, current = 0;
    bool removed = false, invalid = false, running = false;
    unsigned idle = 0, starts = 0;
    double seen = NAN, launched = NAN, firstRun = NAN, firstIdle = NAN, lastIdle = NAN;

    bool returned(const USB &ids, double ms) {
        if (!ids[0]) {
            if (current) invalid = true;
            removed = true;
            return false;
        }
        if (!removed) {
            if (ids[0] != original) invalid = true;
            return false;
        }
        if (ids[0] == original || (current && ids[0] != current)) invalid = true;
        if (!current) {
            current = ids[0];
            seen = ms;
        }
        return !invalid && std::find(ids.begin(), ids.end(), 0) == ids.end();
    }
    bool unavailable(double ms) {
        // A newly published CMIO object may precede its readable properties.
        // Never bridge a gap after the first valid check.
        if (idle || running || !current || ms - seen >= 5000) invalid = true;
        return !invalid;
    }
    bool video(bool active, double ms) {
        if (!idle && ms - seen >= 5000) invalid = true;
        if (active && std::isnan(launched)) invalid = true;
        if (active && !running) {
            if (!starts) firstRun = ms;
            ++starts;
        }
        running = active;
        if (!active && std::isnan(launched)) {
            if (!idle) firstIdle = ms;
            lastIdle = ms;
            ++idle;
        }
        return !invalid;
    }
    bool ready() const {
        return !invalid && current && !running && std::isnan(launched) && lastIdle - firstIdle >= 10000;
    }
    bool launch(double ms) {
        if (!ready() || ms < lastIdle) return false;
        launched = ms;
        return true;
    }
};

struct Row {
    uint64_t frames = 0, missing = 0;
    unsigned buffers = 0, resets = 0, silent = 0, absent = 0, flags = 0;
    double maxGap = 0;

    void note(Fault fault) { flags |= unsigned(fault); }
    bool has(Fault fault) const { return flags & unsigned(fault); }
    void checkUSB(const USB &initial, const USB &current) {
        if (initial == current) return;
        note(std::find(current.begin(), current.end(), 0) != current.end() ? Fault::removed : Fault::usb);
    }
    void checkRoute(bool same) { if (!same) note(Fault::route); }
    void checkFormat(double rate, unsigned channels) {
        if (rate != 48000 || channels != 2) note(Fault::format);
    }
    Outcome outcome() const {
        if (missing || resets || silent || absent || has(Fault::route) ||
            has(Fault::usb) || has(Fault::format) || has(Fault::removed) || has(Fault::stopped))
            return Outcome::failed;
        return !buffers || flags ? Outcome::unknown : Outcome::clean;
    }
};

// These are operator annotations, never instructions to control video.
inline bool accepts(std::string_view phase, std::string_view marker, bool baselineReady) {
    if (phase == "closed") return baselineReady && marker == "launch";
    if (phase == "tail") return false;
    if (phase == "quit") return marker == "tail";
    constexpr std::string_view markers[]{"idle", "auto", "on", "physical", "attach",
        "detach", "change", "restore", "pause", "resume", "off", "quit"};
    return std::find(std::begin(markers), std::end(markers), marker) != std::end(markers);
}

class Timeline {
    double last, first = NAN, expected = NAN;
public:
    Row row;
    explicit Timeline(double now) : last(now) {}

    void receive(Block b) {
        if (!std::isfinite(b.ms) || b.ms < last || !b.frames) {
            row.note(Fault::uncertain);
            return;
        }
        row.maxGap = std::max(row.maxGap, b.ms - last);
        if (!row.buffers) first = b.ms;
        ++row.buffers;
        last = b.ms;
        row.frames += b.frames;
        if (!std::isfinite(b.start) || std::abs(b.start) > 1e15 || std::trunc(b.start) != b.start) {
            row.note(Fault::uncertain);
            expected = NAN;
        } else {
            if (b.start > expected) row.missing += uint64_t(b.start - expected);
            if (b.start < expected) ++row.resets;
            expected = b.start + b.frames;
        }
        if (b.signal == Signal::silent) ++row.silent;
        if (b.signal == Signal::absent) ++row.absent;
        if (b.signal == Signal::unknown) row.note(Fault::uncertain);
    }

    Row snapshot(double now) const {
        Row copy = row;
        copy.maxGap = std::max(copy.maxGap, now - last);
        // No next position to bridge a stalled tail. Do not invent lost samples.
        if (now - last > 1000 || now < last || !std::isfinite(now)) copy.note(Fault::uncertain);
        return copy;
    }
    bool tenSeconds() const {
        return row.outcome() == Outcome::clean && row.frames >= 480000 && last - first >= 10000;
    }
    void mark(double now) {
        row = {};
        first = NAN;
        // Preserve the last receipt and expected sample position across every edge.
        if (now < last) row.note(Fault::uncertain);
    }
};
// End startup after the first qualifying buffer, which may contain a zero prefix.
// Only subsequent complete buffers count toward the stable ten-second baseline.
struct Baseline {
    Startup onset;
    Row initial;
    bool started = false;

    void receive(Timeline &trace, Block b) {
        trace.receive(b);
        if (started) return;
        onset.receive(b);
        if (b.signal != Signal::tone || trace.row.flags || trace.row.resets || trace.row.missing)
            return;
        initial = trace.row;
        trace.mark(b.ms); // preserve next expected position and last receipt
        started = true;
    }
};
} // namespace audio
