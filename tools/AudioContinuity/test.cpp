// Synthetic only. No OS audio, video, USB or permission APIs.
#include "continuity.hpp"
#include <cassert>
#include <cmath>
#include <iostream>

using namespace audio;

static Block block(double time, double start) {
    return {time, start, 480, Signal::tone};
}

int main() {
    float stereo[960]{};
    assert(checkTone(stereo, 480) == Signal::silent);
    for (int i = 0; i < 480; ++i) stereo[2*i] = .1 * sin(i * 2 * M_PI / 48);
    assert(checkTone(stereo, 480) == Signal::tone);
    for (int i = 0; i < 480; ++i) stereo[2*i] = .1 * sin(i * 2 * M_PI / 24);
    assert(checkTone(stereo, 480) == Signal::absent);
    stereo[1] = NAN;
    assert(checkTone(stereo, 480) == Signal::unknown);
    assert(checkTone(nullptr, 480) == Signal::unknown);

    assert(!accepts("closed", "launch", false));
    assert(!accepts("closed", "on", true));
    assert(accepts("closed", "launch", true));
    assert(accepts("launch", "auto", false));
    assert(!accepts("pause", "tail", false));
    assert(!accepts("quit", "resume", false));
    assert(accepts("quit", "tail", false));
    assert(!accepts("tail", "launch", true));

    // Closed baseline regression. Recreate only the aggregate frame and silence
    // counts with synthetic positions and times. Later tone cannot erase a failure.
    Timeline startup(0);
    float zeros[512 * 2]{};
    for (int i = 0; i < 3; ++i)
        startup.receive({100 + i * 512.0 / 48, i * 512.0, 512, checkTone(zeros, 512)});
    assert(startup.row.frames == 1536 && startup.row.silent == 3);
    assert(startup.row.missing == 0 && startup.row.resets == 0);
    assert(startup.row.outcome() == Outcome::failed);
    for (int i = 0; i <= 1000; ++i) startup.receive(block(132 + 10*i, 1536 + 480*i));
    assert(!accepts("closed", "launch", startup.tenSeconds()));

    Startup onset;
    for (int i = 0; i < 3; ++i)
        onset.receive({100 + i*11.0, i*512.0, 512, Signal::silent, 512});
    assert(onset.zeroFrames == 1536 && onset.tones == 0 && !onset.lost);
    assert(std::isnan(onset.firstTone) && onset.maxInterval == 11);
    float partial[1024]{};
    for (int i = 60; i < 512; ++i) partial[2*i+1] = .0001 * sin((i-59) * 2 * M_PI / 48);
    auto weak = analyze(partial, 512, 133, 1536);
    assert(weak.signal == Signal::absent && weak.leading == 60 && weak.dominant);
    onset.receive(weak);
    onset.receive(block(144, 2048));
    assert(onset.zeroFrames == 1596 && onset.firstTone == 44 && onset.tones == 1);
    assert(onset.weak == 1 && !onset.lost);
    onset.receive({154, 2528, 512, Signal::silent, 512});
    assert(onset.lost && onset.zeroFrames == 1596);
    Startup immediate;
    immediate.receive(block(500, 0));
    assert(immediate.firstTone == 0 && immediate.zeroFrames == 0 && !immediate.lost);

    // Synthetic 48 kHz trial with the measured aggregate duration of the zero prefix.
    // The first qualifying buffer contains both zeros and the onset of the tone.
    Startup delayed;
    Timeline closed(0);
    for (unsigned i = 0; i < 1118; ++i) {
        float samples[1024]{};
        unsigned start = 512 * i;
        for (unsigned j = 0; j < 512; ++j) {
            if (start + j >= 18756)
                samples[2*j] = .05 * cos((start + j - 18756) * 2 * M_PI / 48);
        }
        auto b = analyze(samples, 512, 100 + start / 48.0, start);
        delayed.receive(b);
        closed.receive(b);
    }
    assert(delayed.zeroFrames == 18756 && delayed.firstTone == 384);
    assert(delayed.tones == 1082 && !delayed.lost && !delayed.weak);
    assert(closed.row.frames == 572416 && closed.row.silent == 36 && !closed.row.missing);
    assert(closed.row.outcome() == Outcome::failed && !closed.tenSeconds());

    // A single sample clock spans startup, stable baseline and launch.
    Timeline stream(0);
    Baseline gate;
    for (unsigned i = 0; i < 36; ++i)
        gate.receive(stream, {100 + i*11.0, i*512.0, 512, Signal::silent, 512});
    gate.receive(stream, {496, 18432, 512, Signal::tone, 324});
    assert(gate.started && gate.onset.zeroFrames == 18756);
    assert(gate.initial.silent == 36 && gate.initial.frames == 18944 && !stream.row.buffers);
    for (int i = 0; i < 1000; ++i) gate.receive(stream, block(507 + 10*i, 18944 + 480*i));
    assert(!stream.tenSeconds() && stream.row.frames == 480000);
    gate.receive(stream, block(10507, 498944));
    assert(stream.tenSeconds() && accepts("closed", "launch", stream.tenSeconds()));
    stream.mark(10508);
    gate.receive(stream, block(10517, 499425));
    assert(stream.row.missing == 1);

    for (auto fault : {Fault::route, Fault::format, Fault::overload}) {
        Timeline bad(0);
        Baseline rejected;
        bad.row.note(fault);
        rejected.receive(bad, block(10, 0));
        assert(!rejected.started && bad.row.has(fault));
    }
    Timeline broken(0);
    Baseline rejected;
    rejected.receive(broken, {10, 0, 480, Signal::silent, 480});
    rejected.receive(broken, block(20, 481));
    assert(!rejected.started && broken.row.missing == 1);
    Timeline unstable(0);
    Baseline fixed;
    fixed.receive(unstable, block(10, 0));
    fixed.receive(unstable, {20, 480, 480, Signal::silent, 480});
    for (int i = 0; i <= 1000; ++i) fixed.receive(unstable, block(30 + 10*i, 960 + 480*i));
    assert(fixed.started && unstable.row.silent == 1 && !unstable.tenSeconds());

    Timeline trace(0);
    for (int i = 0; i < 1000; ++i) trace.receive(block(10*i, 480*i));
    assert(!trace.tenSeconds());
    trace.receive(block(10000, 480000));
    assert(trace.tenSeconds() && trace.row.frames == 480480);
    trace.mark(10005);
    trace.receive(block(10040, 480480));
    assert(trace.row.maxGap == 40 && trace.row.missing == 0);
    trace.receive(block(10041, 480960)); // queued, contiguous
    assert(trace.row.outcome() == Outcome::clean);
    assert(trace.snapshot(10091).maxGap == 50);
    assert(trace.snapshot(11042).outcome() == Outcome::unknown);
    assert(trace.snapshot(11042).missing == 0);
    trace.mark(10045);
    trace.receive(block(10051, 481447));
    assert(trace.row.missing == 7 && trace.row.outcome() == Outcome::failed);
    trace.receive(block(10061, 481447)); // duplicate
    trace.receive(block(10071, 0));      // reset
    assert(trace.row.resets == 2 && trace.row.missing == 7);

    Timeline tail(0);
    tail.receive(block(0, 0));
    tail.mark(10);
    assert(tail.snapshot(10010).outcome() == Outcome::unknown && !tail.tenSeconds());
    tail.receive(block(10020, 480));
    assert(!tail.tenSeconds() && tail.row.maxGap == 10020 && tail.row.missing == 0);
    for (int i = 1; i <= 1000; ++i) tail.receive(block(10020+10*i, 480+480*i));
    assert(tail.tenSeconds());

    USB pinned{1, 2, 3, 4, 5};
    FirstStart cold{pinned[0]};
    assert(!cold.returned(pinned, 0) && !cold.removed);
    assert(!cold.returned({}, 25) && cold.removed);
    assert(!cold.returned({6, 0, 0, 0, 0}, 100));
    assert(cold.returned({6, 7, 8, 9, 10}, 200) && cold.seen == 100);
    assert(cold.video(false, 220) && cold.video(false, 250));
    assert(!cold.launch(300));
    assert(cold.video(false, 10220) && cold.ready());
    assert(cold.launch(11000));
    assert(cold.video(true, 11500) && cold.video(true, 11600));
    assert(cold.starts == 1 && cold.firstRun == 11500);
    assert(cold.video(false, 12000) && cold.video(true, 12100) && cold.starts == 2);
    FirstStart absent{0};
    assert(!absent.returned({}, 0) && absent.removed);
    assert(absent.returned(pinned, 50) && !absent.invalid);
    FirstStart pending = absent;
    assert(pending.unavailable(100) && !pending.ready());
    assert(pending.video(false, 350) && pending.video(false, 10349));
    assert(!pending.ready() && pending.video(false, 10350) && pending.ready());
    assert(!pending.unavailable(10400) && !pending.launch(10400));
    FirstStart late = absent;
    assert(!late.video(false, 5050) && !late.ready());
    FirstStart timeout = absent;
    assert(timeout.unavailable(5049) && !timeout.unavailable(5050));
    assert(!timeout.video(false, 5060) && !timeout.ready());
    FirstStart stale{1};
    stale.returned({}, 0);
    assert(!stale.returned(pinned, 1) && stale.invalid);
    FirstStart interrupted{1};
    interrupted.returned({}, 0);
    interrupted.returned({6}, 20);
    assert(!interrupted.returned({}, 50) && interrupted.invalid);
    FirstStart premature{1};
    assert(!premature.launch(0));
    assert(!premature.video(true, 1) && !premature.video(false, 2));
    assert(!premature.launch(3));

    Row route;
    route.checkUSB(pinned, pinned);
    route.checkRoute(true);
    route.checkFormat(48000, 2);
    assert(!route.flags);
    route.checkUSB(pinned, {1, 2, 0, 4, 5});
    assert(route.has(Fault::removed));
    route.checkUSB(pinned, {6, 7, 8, 9, 10});
    assert(route.has(Fault::usb));
    route.checkRoute(false);
    assert(route.has(Fault::route));
    for (auto rate : {44100, 48000}) {
        Row format;
        format.checkFormat(rate, rate == 48000 ? 1 : 2);
        assert(format.has(Fault::format));
    }
    for (auto fault : {Fault::stopped, Fault::route, Fault::usb, Fault::format, Fault::removed,
                       Fault::overflow, Fault::overload, Fault::uncertain}) {
        Timeline run(0);
        run.receive(block(10, 0));
        run.row.note(fault);
        run.receive(block(20, 480)); // even if the same name returns
        auto result = fault == Fault::overflow || fault == Fault::overload ||
                      fault == Fault::uncertain ? Outcome::unknown : Outcome::failed;
        assert(run.row.outcome() == result);
    }
    for (auto signal : {Signal::silent, Signal::absent, Signal::unknown}) {
        Timeline run(0);
        run.receive({10, 0, 480, signal});
        assert(run.row.outcome() == (signal == Signal::unknown ? Outcome::unknown : Outcome::failed));
    }
    Timeline invalid(0);
    invalid.receive(block(0, 0));
    invalid.receive(block(10, NAN));
    invalid.receive(block(20, 960));
    invalid.receive(block(19, 1440));
    assert(invalid.row.outcome() == Outcome::unknown && invalid.row.missing == 0);

    Timeline cycle(0);
    int pos = 0;
    for (auto stage : {"closed", "launch", "idle", "on", "change", "restore",
                       "pause", "resume", "off", "quit", "tail"}) {
        cycle.mark(pos * 10);
        int count = std::string_view(stage) == "closed" || std::string_view(stage) == "tail" ? 1001 : 50;
        for (int i = 0; i < count; ++i, ++pos) cycle.receive(block(pos * 10, pos * 480));
        auto row = cycle.snapshot(pos * 10);
        assert(row.outcome() == Outcome::clean && row.frames == 480u * count && row.maxGap == 10);
        assert(cycle.tenSeconds() == (count == 1001));
    }

    Queue<3> queue;
    Block item{};
    assert(!queue.pop(item));
    assert(queue.push(block(1, 0)) && queue.push(block(2, 480)));
    assert(!queue.push(block(3, 960)));
    assert(queue.pop(item) && item.start == 0);
    assert(queue.push(block(4, 1440)));
    assert(queue.pop(item) && item.start == 480);
    assert(queue.pop(item) && item.start == 1440 && !queue.pop(item));
    std::cout << "Audio continuity fixtures passed\n";
}
