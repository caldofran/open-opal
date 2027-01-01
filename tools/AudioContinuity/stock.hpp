#pragma once
#include "continuity.hpp"
#include <CoreAudio/CoreAudio.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/USBSpec.h>
#include <vector>

namespace audio {

// Same stock model as F0-08. Keep registry generations local to this process.
// No USB open, interface claim, descriptor request or video discovery.
inline int number(io_object_t node, CFStringRef key) {
    auto value = IORegistryEntryCreateCFProperty(node, key, nullptr, 0);
    int result = -1;
    if (value) {
        if (CFGetTypeID(value) == CFNumberGetTypeID())
            CFNumberGetValue((CFNumberRef)value, kCFNumberIntType, &result);
        CFRelease(value);
    }
    return result;
}

inline bool inventory(USB &ids) {
    auto match = IOServiceMatching(kIOUSBHostDeviceClassName);
    if (!match) return false;
    for (auto [key, value] : {std::pair{CFSTR(kUSBVendorID), 999},
                              std::pair{CFSTR(kUSBProductID), 63037}}) {
        auto n = CFNumberCreate(nullptr, kCFNumberIntType, &value);
        CFDictionarySetValue(match, key, n);
        CFRelease(n);
    }
    io_iterator_t devices = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &devices)) return false;
    // IOKit can report a successful empty match without an iterator.
    if (!devices) return true;
    bool valid = true;
    while (auto device = IOIteratorNext(devices)) {
        io_iterator_t children;
        if (ids[0] || IORegistryEntryGetRegistryEntryID(device, &ids[0]) ||
            IORegistryEntryGetChildIterator(device, kIOServicePlane, &children)) {
            valid = false;
        } else {
            while (auto child = IOIteratorNext(children)) {
                if (IOObjectConformsTo(child, kIOUSBHostInterfaceClassName)) {
                    int cls = number(child, CFSTR(kUSBInterfaceClass));
                    int sub = number(child, CFSTR(kUSBInterfaceSubClass));
                    if (cls < 0 || sub < 0) valid = false;
                    if ((cls == 1 || cls == 14) && (sub == 1 || sub == 2)) {
                        auto &id = ids[(cls == 1 ? 0 : 2) + sub];
                        if (id || IORegistryEntryGetRegistryEntryID(child, &id)) valid = false;
                    }
                }
                IOObjectRelease(child);
            }
            valid &= IOIteratorIsValid(children);
            IOObjectRelease(children);
        }
        IOObjectRelease(device);
    }
    valid &= IOIteratorIsValid(devices);
    IOObjectRelease(devices);
    return valid;
}

constexpr auto global = kAudioObjectPropertyScopeGlobal;
constexpr auto input = kAudioDevicePropertyScopeInput;

template<typename T>
bool readOne(AudioObjectID object, AudioObjectPropertySelector key, T &value,
             AudioObjectPropertyScope scope = global) {
    AudioObjectPropertyAddress addr{key, scope, kAudioObjectPropertyElementMain};
    UInt32 size = sizeof(T);
    return !AudioObjectGetPropertyData(object, &addr, 0, nullptr, &size, &value) && size == sizeof(T);
}

struct Stock {
    USB ids{};
    AudioDeviceID device = 0;
    AudioStreamID stream = 0;

    bool select() {
        if (!inventory(ids) || std::find(ids.begin(), ids.end(), 0) != ids.end()) return false;
        AudioObjectPropertyAddress addr{kAudioHardwarePropertyDevices, global, kAudioObjectPropertyElementMain};
        UInt32 size = 0;
        if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &addr, 0, nullptr, &size) ||
            !size || size % sizeof(AudioDeviceID)) return false;
        std::vector<AudioDeviceID> devices(size / sizeof(AudioDeviceID));
        if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, nullptr, &size, devices.data()) ||
            size != devices.size() * sizeof(AudioDeviceID)) return false;
        for (auto id : devices) {
            UInt32 transport;
            if (!readOne(id, kAudioDevicePropertyTransportType, transport)) return false;
            if (transport != kAudioDeviceTransportTypeUSB) continue;
            CFStringRef name = nullptr;
            if (!readOne(id, kAudioObjectPropertyName, name) || !name) return false;
            bool match = CFStringFind(name, CFSTR("Opal"), kCFCompareCaseInsensitive).location != kCFNotFound &&
                         CFStringFind(name, CFSTR("C1"), kCFCompareCaseInsensitive).location != kCFNotFound;
            CFRelease(name);
            if (!match) continue;
            if (device) return false;
            device = id;
        }
        return device && singleInput(stream) && stream;
    }

    bool singleInput(AudioStreamID &id) const {
        AudioObjectPropertyAddress addr{kAudioDevicePropertyStreams, input, kAudioObjectPropertyElementMain};
        UInt32 size = 0;
        return !AudioObjectGetPropertyDataSize(device, &addr, 0, nullptr, &size) &&
               size == sizeof(id) && readOne(device, kAudioDevicePropertyStreams, id, input);
    }

    void check(Row &row) const {
        USB current{};
        if (!inventory(current)) row.note(Fault::uncertain);
        else row.checkUSB(ids, current);
        UInt32 alive;
        AudioStreamID active;
        AudioStreamBasicDescription physical{}, callback{};
        if (!readOne(device, kAudioDevicePropertyDeviceIsAlive, alive)) row.note(Fault::uncertain);
        else if (!alive) row.note(Fault::removed);
        if (!singleInput(active)) row.note(Fault::uncertain);
        else row.checkRoute(active == stream);
        if (!readOne(stream, kAudioStreamPropertyPhysicalFormat, physical) ||
            !readOne(stream, kAudioStreamPropertyVirtualFormat, callback)) {
            row.note(Fault::uncertain);
            return;
        }
        for (auto f : {physical, callback}) {
            row.checkFormat(f.mSampleRate, f.mChannelsPerFrame);
            if (f.mFormatID != kAudioFormatLinearPCM) row.note(Fault::format);
        }
        if (physical.mBitsPerChannel != 24 || callback.mBitsPerChannel != 32 ||
            callback.mBytesPerFrame != 8 || !(callback.mFormatFlags & kAudioFormatFlagIsFloat) ||
            callback.mFormatFlags & (kAudioFormatFlagIsNonInterleaved | kAudioFormatFlagIsBigEndian))
            row.note(Fault::format);
    }
};
} // namespace audio
