// Decode one USB configuration in memory. Emit only structural and capability data.
#pragma once
#include <cstdint>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace stock {
inline void require(bool valid) {
    if (!valid) throw std::invalid_argument("malformed USB configuration");
}

struct Descriptor {
    const uint8_t *bytes;
    size_t length;

    unsigned operator[](size_t i) const {
        require(i < length);
        return bytes[i];
    }
    unsigned le(size_t offset, size_t count = 2) const {
        require(count <= sizeof(unsigned));
        unsigned value = 0;
        for (size_t i = 0; i < count; ++i)
            value |= (*this)[offset + i] << (8 * i);
        return value;
    }
};

// UVC 1.5 section 3.7.2. Bitmap positions are not control selector values.
inline void controls(std::ostream &out, Descriptor d, size_t sizeOffset,
                     const std::vector<const char *> &names) {
    unsigned count = 0;
    for (unsigned bit = 0; bit < 8 * d[sizeOffset]; ++bit) {
        if (!(d[sizeOffset + 1 + bit / 8] & (1u << (bit % 8)))) continue;
        ++count;
        if (names.empty()) continue; // Never infer vendor control meanings.
        if (bit < names.size() && names[bit]) out << " | " << names[bit];
        else out << " | unknown bit " << bit;
    }
    out << " (" << count << " set)\n";
}

inline void videoControl(std::ostream &out, Descriptor d) {
    switch (d[2]) {
    case 1:
        out << "  UVC BCD 0x" << std::hex << d.le(3) << std::dec << '\n';
        break;
    case 2:
        if (d.le(4) != 0x0201) break;
        out << "  camera terminal " << d[3];
        controls(out, d, 14, {
            "scanning", "AE mode", "AE priority", "exposure absolute", "exposure relative",
            "focus absolute", "focus relative", "iris absolute", "iris relative",
            "zoom absolute", "zoom relative", "pan/tilt absolute", "pan/tilt relative",
            "roll absolute", "roll relative", nullptr, nullptr, "focus auto",
            "privacy", "focus simple", "window", "ROI"
        });
        break;
    case 3:
        out << "  output terminal " << d[3] << " from " << d[7] << '\n';
        break;
    case 5:
        require(d.length >= 9 + d[7]); // Includes iProcessing, even on UVC 1.0.
        out << "  processing unit " << d[3] << " from " << d[4];
        controls(out, d, 7, {
            "brightness", "contrast", "hue", "saturation", "sharpness", "gamma",
            "WB temperature", "WB component", "backlight compensation", "gain",
            "power line", "hue auto", "WB temperature auto", "WB component auto",
            "digital multiplier", "multiplier limit", "analog standard", "analog lock",
            "contrast auto"
        });
        break;
    case 6: {
        size_t sizeOffset = 22 + d[21]; // Skip GUID and variable source list.
        require(d.length >= sizeOffset + 2 + d[sizeOffset]);
        out << "  extension unit " << d[3] << " declared " << d[20]
            << ", bitmap bits " << 8 * d[sizeOffset] << ", opaque";
        if (d[20] > 8 * d[sizeOffset]) out << " (count exceeds bitmap)";
        for (size_t i = 0; i < d[21]; ++i) out << " from " << d[22 + i];
        controls(out, d, sizeOffset, {});
        break;
    }
    default:
        out << "  other VC subtype " << d[2] << '\n';
    }
}

inline void videoStreaming(std::ostream &out, Descriptor d) {
    if (d[2] == 4 || d[2] == 6 || d[2] == 16)
        out << "  format " << d[3] << " VS subtype " << d[2] << '\n';
    if (d[2] == 4) {
        require(d.length >= 27);
        // Recognize only standard video GUIDs. Never print arbitrary bytes.
        const char *layout = "unknown";
        if (d.le(9, 4) == 0x00100000 && d.le(13, 4) == 0xaa000080 &&
            d.le(17, 4) == 0x719b3800) {
            if (d.le(5, 4) == 0x3231564e) layout = "NV12";
            if (d.le(5, 4) == 0x32595559) layout = "YUY2";
            if (d.le(5, 4) == 0x30323449) layout = "I420";
        }
        out << "  uncompressed " << layout << " " << d[21] << " bpp\n";
    }
    if (d[2] == 5 || d[2] == 7 || d[2] == 17) {
        unsigned count = d[d[2] == 17 ? 21 : 25];
        out << "  frame " << d.le(5) << "x" << d.le(7)
            << " default interval (100 ns) " << d.le(d[2] == 17 ? 17 : 21, 4)
            << (count ? " discrete" : " min/max/step");
        for (unsigned i = 0; i < (count ? count : 3); ++i)
            out << " " << d.le(26 + 4 * i, 4);
        out << '\n';
    }
}

inline void audioControl(std::ostream &out, Descriptor d, unsigned protocol) {
    if (d[2] == 1)
        out << "  UAC BCD 0x" << std::hex << d.le(3) << std::dec << '\n';
    if (protocol == 0x20) {
        if (d[2] == 2)
            out << "  input terminal " << d[3] << " type " << d.le(4)
                << " clock " << d[7] << " channels " << d[8] << '\n';
        if (d[2] == 3)
            out << "  output terminal " << d[3] << " type " << d.le(4)
                << " from " << d[7] << " clock " << d[8] << '\n';
        if (d[2] == 6) {
            require(d.length >= 10 && (d.length - 6) % 4 == 0);
            out << "  feature unit " << d[3] << " from " << d[4] << '\n';
            static const char *access[] = {"absent", "read", "reserved", "read/write"};
            for (size_t i = 5; i + 4 < d.length; i += 4)
                out << "    channel " << (i - 5) / 4 << " mute " << access[d[i] & 3]
                    << " volume " << access[(d[i] >> 2) & 3] << '\n';
        }
        if (d[2] == 10) out << "  clock source " << d[3] << '\n';
    }
}

inline void audioStreaming(std::ostream &out, Descriptor d, unsigned protocol) {
    // UAC1 Type I rates are 24-bit Hz. UAC2 uses a separate clock entity.
    if (protocol == 0 && d[2] == 1) {
        out << "  format tag " << d.le(5) << (d.le(5) == 1 ? " PCM" : "") << '\n';
    } else if (protocol == 0 && d[2] == 2 && d[3] == 1) {
        out << "  Type I " << d[4] << " ch, " << d[5] << " bytes, " << d[6] << " bits, ";
        unsigned rates = d[7];
        for (unsigned i = 0; i < (rates ? rates : 2); ++i) {
            if (i) out << (rates ? ", " : "..");
            out << d.le(8 + 3 * i, 3);
        }
        out << " Hz\n";
    } else if (protocol == 0x20 && d[2] == 1) {
        require(d.length >= 16);
        out << "  " << d[10] << " ch, rate unknown (clock)";
        if (d[5] == 1 && (d[6] & 1)) out << ", PCM";
        out << '\n';
    } else if (protocol == 0x20 && d[2] == 2 && d[3] == 1) {
        out << "  Type I " << d[4] << " bytes, " << d[5] << " bits\n";
    } else {
        out << "  undecoded AS subtype " << d[2] << '\n';
    }
}

inline std::string describe(const std::vector<uint8_t> &bytes) {
    Descriptor config{bytes.data(), bytes.size()};
    require(config[0] == 9 && config[1] == 2 && config.le(2) == bytes.size());
    std::ostringstream out;
    out << "USB configuration " << config[5] << '\n';
    std::set<unsigned> interfaces;
    unsigned cls = 0, sub = 0, protocol = 0, endpoints = 0;
    for (size_t pos = 9; pos < bytes.size();) {
        Descriptor d{bytes.data() + pos, bytes[pos]};
        require(d.length >= 2 && d.length <= bytes.size() - pos);
        pos += d.length;
        if (d[1] == 4) {
            require(endpoints == 0 && d.length >= 9);
            interfaces.insert(d[2]);
            endpoints = d[4];
            cls = d[5];
            sub = d[6];
            protocol = d[7];
            out << "interface " << d[2] << " alt " << d[3] << " class/subclass/protocol "
                << cls << "/" << sub << "/" << protocol;
            if (cls == 14 && sub == 1) out << " VideoControl";
            if (cls == 14 && sub == 2) out << " VideoStreaming";
            if (cls == 1 && sub == 1) out << " AudioControl";
            if (cls == 1 && sub == 2) out << " AudioStreaming";
            out << '\n';
        } else if (d[1] == 5) {
            require(endpoints > 0 && d.length >= 7);
            --endpoints;
            static const char *types[] = {"control", "isochronous", "bulk", "interrupt"};
            out << "  " << (d[2] & 128 ? "IN " : "OUT ") << types[d[3] & 3]
                << " wMaxPacketSize " << d.le(4) << " bInterval " << d[6] << '\n';
        } else if (d[1] == 0x24) {
            require(!interfaces.empty() && d.length >= 3);
            if (cls == 14 && sub == 1) videoControl(out, d);
            if (cls == 14 && sub == 2) videoStreaming(out, d);
            if (cls == 1 && sub == 1) audioControl(out, d, protocol);
            if (cls == 1 && sub == 2) audioStreaming(out, d, protocol);
        }
    }
    require(endpoints == 0 && interfaces.size() == config[4]);
    return out.str();
}
} // namespace stock
