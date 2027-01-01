// Run swift tools/OpalInventory.swift on macOS 14 or later.
// Metadata only. No session, permission request or setting change.
import AVFoundation
import Foundation

func fourCC(_ value: FourCharCode) -> String {
    let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
    return String(bytes: bytes, encoding: .ascii) ?? String(value, radix: 16)
}

let discovery = AVCaptureDevice.DiscoverySession(
    deviceTypes: [.external], mediaType: .video, position: .unspecified
)
let cameras = discovery.devices.filter {
    $0.modelID == "UVC Camera VendorID_999 ProductID_63037"
}
print("C1 cameras with the expected UVC model: \(cameras.count)")
for camera in cameras {
    print("Opal C1 · stock UVC")
    print("In use by another application: \(camera.isInUseByAnotherApplication)")
    print("Continuous autofocus: \(camera.isFocusModeSupported(.continuousAutoFocus))")
    print("Focus lock: \(camera.isFocusModeSupported(.locked))")
    print("Focus point: \(camera.isFocusPointOfInterestSupported)")
    print("Continuous exposure: \(camera.isExposureModeSupported(.continuousAutoExposure))")
    print("Exposure lock: \(camera.isExposureModeSupported(.locked))")
    print("Custom exposure: \(camera.isExposureModeSupported(.custom))")
    print("Exposure point: \(camera.isExposurePointOfInterestSupported)")
    print("Continuous white balance: \(camera.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance))")
    print("One-shot automatic white balance: \(camera.isWhiteBalanceModeSupported(.autoWhiteBalance))")
    print("White balance lock: \(camera.isWhiteBalanceModeSupported(.locked))")
    print("AVFoundation advertised formats, capture unmeasured:")
    var lines = Set<String>()
    for format in camera.formats {
        let desc = format.formatDescription
        let size = CMVideoFormatDescriptionGetDimensions(desc)
        let pixel = fourCC(CMFormatDescriptionGetMediaSubType(desc))
        let rates = format.videoSupportedFrameRateRanges.map {
            $0.minFrameRate == $0.maxFrameRate
                ? String(format: "%.2f", $0.maxFrameRate)
                : String(format: "%.2f–%.2f", $0.minFrameRate, $0.maxFrameRate)
        }.joined(separator: ", ")
        var effects: [String] = []
        if format.isPortraitEffectSupported { effects.append("Portrait") }
        if format.isStudioLightSupported { effects.append("Studio Light") }
        if format.isCenterStageSupported { effects.append("Center Stage") }
        let label = effects.isEmpty ? "none of the three effects" : effects.joined(separator: ", ")
        lines.insert("\(size.width)×\(size.height) \(pixel) · \(rates) fps · \(label)")
    }
    for line in lines.sorted() { print(line) }
}
