// Compiled in the same file as OpalDevice so production access levels stay private.
// This standalone executable calls ingestion and watchdog synchronously on MainActor.
private func CFAbsoluteTimeGetCurrent() -> CFAbsoluteTime {
    MainActor.assumeIsolated { OpalDevice.testTime }
}

extension OpalDevice {
    fileprivate static var testTime = 1.0

    static func checkHeartbeatAndControls(_ settings: CameraSettings) throws {
        let device = OpalDevice()
        device.handle = OpaquePointer(bitPattern: 1) // Only the test double can receive this.
        defer { device.handle = nil }
        precondition(settings.evCompensation == 0 && settings.brightness == 0)
        for (ev, brightness) in [(0, 0), (2, 0), (0, 0), (0, 1), (0, 0)] {
            settings.evCompensation = ev
            settings.brightness = brightness
            device.apply(settings)
            let sent = recorded_controls()
            precondition(sent.autoExposure && !sent.aeLock)
            precondition(sent.evCompensation == ev && sent.brightness == brightness && !settings.coldDirty)
        }

        let source = try SyntheticFrameSource(width: 66, height: 40, scene: .staticDark)
        source.start()
        defer { source.stop() }
        device.state = .streaming
        var copies = 0
        device.sink = FrameSink { _, _ in copies += 1 }
        device.sink.stampFrame()
        for tick in 0...1800 {
            let frame = try source.nextFrame()
            testTime = 1 + frame.presentationTime.seconds
            device.watchdog()
            precondition(!device.watchdogRebooting)
            let buffer = frame.pixelBuffer
            precondition(CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            device.sink.ingest(y: CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!.assumingMemoryBound(to: UInt8.self),
                               yStride: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0),
                               uv: CVPixelBufferGetBaseAddressOfPlane(buffer, 1)!.assumingMemoryBound(to: UInt8.self),
                               uvStride: CVPixelBufferGetBytesPerRowOfPlane(buffer, 1),
                               width: 66, height: 40, latencyMs: 0)
            precondition(copies == tick + 1 && device.sink.lastFrameAt == testTime)
        }
        precondition(testTime == 61)
        testTime += 3
        device.watchdog()
        precondition(!device.watchdogRebooting)
        // Positive control. No lastSettings, so the scheduled task cannot reconnect.
        testTime += 0.01
        device.watchdog()
        precondition(device.watchdogRebooting)
        print("PASS independent bridge fields, 1801 static frames, timeout only after >3 s silence")
    }
}
