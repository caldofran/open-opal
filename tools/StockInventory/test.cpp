// Synthetic USB configurations only. No IOKit or Core Audio linkage.
#include "descriptors.hpp"
#include <cassert>
#include <iostream>

using stock::describe;
using Bytes = std::vector<uint8_t>;

static Bytes config(uint8_t interfaces, std::initializer_list<Bytes> records) {
    Bytes b{9, 2, 0, 0, interfaces, 1, 0, 128, 50};
    for (auto record : records) {
        b.push_back(record.size() + 1);
        b.insert(b.end(), record.begin(), record.end());
    }
    b[2] = b.size() & 255;
    b[3] = b.size() >> 8;
    return b;
}

static void invalid(const Bytes &bytes) {
    try {
        describe(bytes);
        assert(false && "accepted malformed descriptors");
    } catch (const std::invalid_argument &) {}
}

int main() {
    const Bytes vc{4, 0, 0, 0, 14, 1, 0, 0};
    const Bytes ct{36, 2, 1, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0x2a, 0, 2};
    const Bytes pu{36, 5, 2, 1, 0, 0, 3, 0x50, 0x12, 0, 0, 0};
    const Bytes xu{36, 6, 3, 'P','R','I','V','A','T','E',0,0,0,0,0,0,0,0,0,
                   2, 1, 2, 1, 3, 0};
    auto video = config(2, {vc, ct, pu, xu, {4, 1, 0, 1, 14, 2, 0, 0},
                            {5, 0x81, 2, 0, 2, 0}});
    auto v = describe(video);
    for (auto s : {"AE mode", "exposure absolute", "focus absolute", "focus auto",
                   "sharpness", "WB temperature", "gain", "WB temperature auto",
                   "extension unit", "2 set", "VideoStreaming", "IN bulk"})
        assert(v.find(s) != std::string::npos);
    for (auto s : {"PRIVATE", "focus relative", "brightness", "WB component"})
        assert(v.find(s) == std::string::npos);

    auto inconsistent = xu;
    inconsistent[19] = 12; // Twelve declared controls, one byte of bitmap.
    auto opaque = describe(config(1, {vc, inconsistent}));
    assert(opaque.find("count exceeds bitmap") != std::string::npos);
    assert(opaque.find("2 set") != std::string::npos);
    assert(opaque.find("PRIVATE") == std::string::npos);

    const Bytes vs{4, 0, 0, 0, 14, 2, 0, 0};
    const Bytes format{36, 4, 1, 1, 'N','V','1','2', 0,0,16,0,128,0,0,170,0,56,155,113,
                       12, 1, 0, 0, 0, 0};
    Bytes frame{36, 5, 1, 0, 128,2,224,1, 0,0,0,0, 0,0,0,0, 0,0,0,0,
                0x80,0x1a,6,0, 1, 0x80,0x1a,6,0};
    auto modes = describe(config(1, {vs, format, frame}));
    assert(modes.find("NV12 12 bpp") != std::string::npos);
    assert(modes.find("640x480 default interval (100 ns) 400000 discrete 400000") != std::string::npos);
    frame.pop_back();
    invalid(config(1, {vs, format, frame}));
    assert(describe(config(1, {vs, ct})).find("focus") == std::string::npos);

    const Bytes as{4, 1, 1, 1, 1, 2, 0, 0};
    auto audio = describe(config(2, {
        {4, 0, 0, 0, 1, 1, 0, 0}, {36, 1, 0, 1, 9, 0, 1, 1},
        {4, 1, 0, 0, 1, 2, 0, 0}, as, {36, 1, 2, 1, 1, 0},
        {36, 2, 1, 2, 3, 24, 2, 0x44, 0xac, 0, 0x80, 0xbb, 0},
        {5, 0x82, 5, 0, 3, 1, 0, 0}}));
    for (auto s : {"AudioControl", "AudioStreaming", "PCM", "2 ch", "24 bits",
                   "44100", "48000", "IN isochronous"})
        assert(audio.find(s) != std::string::npos);
    assert(audio.find("camera terminal") == std::string::npos);
    auto range = describe(config(1, {as, {36, 2, 1, 1, 2, 16, 0, 0x40, 0x1f, 0,
                                         0x80, 0xbb, 0}, {5, 1, 1, 0, 1, 1}}));
    assert(range.find("8000..48000") != std::string::npos);
    assert(range.find("OUT isochronous") != std::string::npos);
    auto uac2 = describe(config(1, {{4, 0, 1, 1, 1, 2, 32, 0},
        {36, 1, 2, 0, 1, 1, 0, 0, 0, 2, 3, 0, 0, 0, 0},
        {36, 2, 1, 4, 24}, {5, 0x81, 1, 0, 2, 1}}));
    assert(uac2.find("2 ch") != std::string::npos);
    assert(uac2.find("rate unknown") != std::string::npos);
    const Bytes ac{4, 0, 0, 0, 1, 1, 32, 0};
    auto feature = describe(config(1, {ac, {36, 6, 3, 1, 7,0,0,0, 0,0,0,0, 0}}));
    assert(feature.find("channel 0 mute read/write volume read\n") != std::string::npos);
    assert(feature.find("channel 1 mute absent volume absent") != std::string::npos);
    invalid(config(1, {ac, {36, 6, 3, 1, 7, 0}}));
    invalid(config(1, {as})); // Missing endpoint.
    invalid(config(1, {vc, {5, 1, 1, 0, 1, 1}})); // Unexpected endpoint.
    invalid(config(1, {vc, {36, 6}}));
    invalid(config(1, {vc, {36, 2, 1, 1, 2}}));

    for (size_t i = 0; i < video.size(); ++i)
        invalid(Bytes(video.begin(), video.begin() + i));
    for (auto record : {ct, pu, xu}) {
        record.pop_back();
        record.pop_back();
        invalid(config(1, {vc, record}));
    }
    invalid(config(1, {as, {36, 2, 1, 2, 2, 16, 4}, {5, 1, 1, 0, 1, 1}}));
    invalid(config(2, {vc}));
    video[9] = 0;
    invalid(video);
    std::cout << "Synthetic USB checks passed\n";
}
