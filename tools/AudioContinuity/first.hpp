#pragma once
#include "stock.hpp"
#include <CoreMediaIO/CMIOHardware.h>

namespace audio {

// Public DAL metadata only. Never open a stream or select a default camera.
template<class T>
bool cameraProperty(CMIODeviceID id, CMIOObjectPropertySelector key, T &value) {
    CMIOObjectPropertyAddress addr{key, kCMIOObjectPropertyScopeGlobal, kCMIOObjectPropertyElementMain};
    UInt32 used = 0;
    return !CMIOObjectGetPropertyData(id, &addr, 0, nullptr, sizeof(T), &used, &value) && used == sizeof(T);
}

inline bool cameraString(CMIODeviceID id, CMIOObjectPropertySelector key, CFStringRef expected) {
    CFStringRef text = nullptr;
    if (!cameraProperty(id, key, text) || !text) return false;
    bool match = CFEqual(text, expected);
    CFRelease(text);
    return match;
}

struct VideoMonitor {
    CMIODeviceID id = 0;
    bool find() {
        CMIOObjectPropertyAddress addr{kCMIOHardwarePropertyDevices, kCMIOObjectPropertyScopeGlobal,
                                       kCMIOObjectPropertyElementMain};
        UInt32 size = 0, used = 0;
        if (CMIOObjectGetPropertyDataSize(kCMIOObjectSystemObject, &addr, 0, nullptr, &size) ||
            !size || size % sizeof(CMIODeviceID)) return false;
        std::vector<CMIODeviceID> devices(size / sizeof(CMIODeviceID));
        if (CMIOObjectGetPropertyData(kCMIOObjectSystemObject, &addr, 0, nullptr, size, &used,
                                      devices.data()) || used != size) return false;
        CMIODeviceID found = 0;
        for (auto device : devices) {
            UInt32 transport = 0;
            if (!cameraString(device, kCMIODevicePropertyModelUID, CFSTR("UVC Camera VendorID_999 ProductID_63037")) &&
                !(cameraProperty(device, kCMIODevicePropertyTransportType, transport) &&
                  transport == kAudioDeviceTransportTypeUSB &&
                  cameraString(device, kCMIOObjectPropertyName, CFSTR("Opal C1")))) continue;
            if (found) return false;
            found = device;
        }
        id = found;
        return id != 0;
    }
    bool read(bool &active) const {
        UInt32 alive = 0, value = 0;
        if (!id || !cameraProperty(id, kCMIODevicePropertyDeviceIsAlive, alive) || !alive ||
            !cameraProperty(id, kCMIODevicePropertyDeviceIsRunningSomewhere, value)) return false;
        active = value != 0;
        return true;
    }
};

} // namespace audio
