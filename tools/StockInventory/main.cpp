// Metadata only. Requires operator consent and an exclusive reservation.
#include "descriptors.hpp"
#include <CoreAudio/CoreAudio.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <iostream>

static void failure(const char *step, int32_t status) {
    const char *reason = "unavailable";
    if (status == kIOReturnNotPermitted || status == kIOReturnNotPrivileged ||
        status == kAudioDevicePermissionsError)
        reason = "access denied";
    else if (status == kIOReturnExclusiveAccess)
        reason = "busy";
    else if (status == kIOReturnNoDevice || status == kIOReturnNotAttached)
        reason = "device gone";
    std::cout << step << ": " << reason << " (status " << status << ")\n";
}

static void configurations(IOUSBDeviceInterface942 **device) {
    UInt8 count = 0;
    auto status = (*device)->GetNumberOfConfigurations(device, &count);
    if (status || !count) return failure("USB configuration count", status);
    for (unsigned i = 0; i < count; ++i) {
        IOUSBConfigurationDescriptorPtr config = nullptr;
        status = (*device)->GetConfigurationDescriptorPtr(device, i, &config);
        if (status || !config) return failure("USB configuration", status);
        // IOKit owns this complete descriptor through wTotalLength in bus order.
        const auto *start = reinterpret_cast<const uint8_t *>(config);
        size_t length = USBToHostWord(config->wTotalLength);
        try {
            std::cout << stock::describe({start, start + length});
        } catch (const std::invalid_argument &) {
            std::cout << "USB malformed configuration, capabilities unknown\n";
        }
    }
}

static void usb() {
    auto matching = IOServiceMatching(kIOUSBDeviceClassName);
    if (!matching) return failure("USB matching", kIOReturnNoMemory);
    // Same stock model as OpalInventory.swift. Never select by serial or location.
    auto matchNumber = [&](CFStringRef key, int value) {
        auto number = CFNumberCreate(nullptr, kCFNumberIntType, &value);
        CFDictionarySetValue(matching, key, number);
        CFRelease(number);
    };
    matchNumber(CFSTR(kUSBVendorID), 999);
    matchNumber(CFSTR(kUSBProductID), 63037);
    io_iterator_t iterator = 0;
    auto status = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator);
    if (status) return failure("USB discovery", status);
    auto service = IOIteratorNext(iterator);
    auto second = IOIteratorNext(iterator);
    bool valid = IOIteratorIsValid(iterator);
    IOObjectRelease(iterator);
    if (!valid || !service || second) {
        if (service) IOObjectRelease(service);
        if (second) IOObjectRelease(second);
        std::cout << (!valid ? "USB discovery interrupted" :
                     second ? "USB ambiguous" : "USB no visible stock match") << '\n';
        return;
    }
    IOCFPlugInInterface **plugin = nullptr;
    SInt32 score = 0;
    status = IOCreatePlugInInterfaceForService(service, kIOUSBDeviceUserClientTypeID,
                                               kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(service);
    if (status || !plugin) return failure("USB plugin", status);
    IOUSBDeviceInterface942 **device = nullptr;
    auto result = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID942),
                                            reinterpret_cast<LPVOID *>(&device));
    (*plugin)->Release(plugin);
    if (result || !device) return failure("USB device interface", result);
    configurations(device); // No USBDeviceOpen, interface claim, or control request.
    (*device)->Release(device);
}

template<typename T>
static std::vector<T> properties(AudioObjectID object, AudioObjectPropertySelector selector,
                                 AudioObjectPropertyScope scope, const char *step) {
    AudioObjectPropertyAddress address{selector, scope, kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    auto status = AudioObjectGetPropertyDataSize(object, &address, 0, nullptr, &size);
    if (status || size % sizeof(T)) {
        failure(step, status);
        return {};
    }
    if (!size) return {};
    std::vector<T> data(size / sizeof(T));
    status = AudioObjectGetPropertyData(object, &address, 0, nullptr, &size, data.data());
    if (status || size % sizeof(T) || size > data.size() * sizeof(T)) {
        failure(step, status);
        return {};
    }
    data.resize(size / sizeof(T));
    return data;
}

static void audio() {
    constexpr auto global = kAudioObjectPropertyScopeGlobal;
    auto devices = properties<AudioDeviceID>(kAudioObjectSystemObject,
        kAudioHardwarePropertyDevices, global, "HAL enumeration");
    if (devices.empty()) {
        std::cout << "HAL list empty or unavailable\n";
        return;
    }
    std::vector<AudioStreamID> inputs;
    unsigned matches = 0;
    for (auto id : devices) {
        auto transport = properties<UInt32>(id, kAudioDevicePropertyTransportType, global,
                                            "HAL transport");
        if (transport.empty() || transport.front() != kAudioDeviceTransportTypeUSB) continue;
        auto names = properties<CFStringRef>(id, kAudioObjectPropertyName, global, "HAL name");
        if (names.empty() || !names.front()) continue;
        auto contains = [&](CFStringRef token) {
            return CFStringFind(names.front(), token, kCFCompareCaseInsensitive).location != kCFNotFound;
        };
        bool match = contains(CFSTR("Opal")) && contains(CFSTR("C1"));
        if (!match && contains(CFSTR("Opal")))
            std::cout << "HAL USB vendor-only candidate excluded (model unknown)\n";
        CFRelease(names.front());
        if (!match) continue;
        ++matches;
        inputs = properties<AudioStreamID>(id, kAudioDevicePropertyStreams,
                                           kAudioDevicePropertyScopeInput, "HAL inputs");
    }
    if (matches != 1 || inputs.empty()) {
        std::cout << (matches > 1 ? "HAL ambiguous" : matches == 0 ? "HAL no visible stock match"
                                                                  : "HAL no visible inputs") << '\n';
        return;
    }
    for (auto stream : inputs) {
        auto formats = properties<AudioStreamBasicDescription>(stream,
            kAudioStreamPropertyPhysicalFormat, global, "HAL physical format");
        for (auto &f : formats) {
            std::cout << "HAL USB input physical format: " << f.mChannelsPerFrame << " ch, "
                      << f.mSampleRate << " Hz, " << f.mBitsPerChannel << " bits, "
                      << (f.mFormatID == kAudioFormatLinearPCM ? "linear PCM" : "other") << '\n';
        }
    }
}

int main(int argc, char **argv) {
    if (argc != 2 || std::string(argv[1]) != "--passive") {
        std::cerr << "Reserve the C1 and obtain consent before using --passive\n";
        return 2;
    }
    usb();
    audio();
}
