import CoreMedia
import CoreVideo
import Foundation

@main
struct SyntheticFrameTests {
    static func expect(_ error: FrameSourceError, _ operation: () throws -> Void) throws {
        do {
            try operation()
            fatalError("Expected \(error)")
        } catch let actual as FrameSourceError {
            precondition(actual == error, "Expected \(error), got \(actual)")
        }
    }

    static func plane(_ frame: VideoFrame, _ index: Int = 0) -> [UInt8] {
        let buffer = frame.pixelBuffer
        precondition(CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let bytes = CVPixelBufferGetBaseAddressOfPlane(buffer, index)!.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, index)
        return (0..<CVPixelBufferGetHeightOfPlane(buffer, index)).flatMap {
            Array(UnsafeBufferPointer(start: bytes + $0 * stride, count: CVPixelBufferGetWidth(buffer)))
        }
    }

    static func checkChartAndClock() throws {
        // Non-aligned width exercises row padding. Each glyph cell is two pixels.
        let source = try SyntheticFrameSource(width: 66, height: 40)
        try expect(.stopped) { _ = try source.nextFrame() }
        source.start()
        let first = try source.nextFrame()
        let buffer = first.pixelBuffer
        precondition(CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        precondition(CVPixelBufferGetIOSurface(buffer) != nil)
        precondition(plane(first, 1) == Array(repeating: 128, count: 66 * 20))
        let y = plane(first)
        precondition([y[0], y[65], y[39 * 66], y.last!] == [16, 100, 160, 210])

        func glyph(_ pixels: [UInt8], x: Int) -> [String] {
            (0..<5).map { row in
                (0..<3).map { pixels[(15 + row * 2) * 66 + x + $0 * 2] == 235 ? "#" : "." }.joined()
            }
        }
        let zero = ["###", "#.#", "#.#", "#.#", "###"]
        let one = [".#.", "##.", ".#.", ".#.", "###"]
        precondition(glyph(y, x: 6) == ["###", "#..", "##.", "#..", "#.."])
        precondition(glyph(y, x: 54) == zero)
        precondition(first.sequence == 0 && first.presentationTime == .zero)
        source.pause()
        source.start()
        try expect(.paused) { _ = try source.nextFrame() }
        source.resume()
        var last = first.presentationTime
        for i in 1...300 {
            let frame = try source.nextFrame()
            precondition(frame.sessionID == first.sessionID && frame.sequence == Int64(i))
            precondition(frame.duration == CMTime(value: 1, timescale: 30))
            precondition(frame.presentationTime > last && frame.presentationTime == last + frame.duration)
            last = frame.presentationTime
            if i == 1 { precondition(glyph(plane(frame), x: 54) == one) }
            if i == 10 {
                precondition(glyph(plane(frame), x: 46) == one && glyph(plane(frame), x: 54) == zero)
            }
        }
        precondition(last == CMTime(seconds: 10, preferredTimescale: 30))
        source.stop()
        source.resume()
        try expect(.stopped) { _ = try source.nextFrame() }
        source.start()
        let restart = try source.nextFrame()
        precondition(restart.sessionID != first.sessionID && restart.sequence == 0)
        precondition(restart.presentationTime == .zero && plane(restart) == y && plane(first) == y)
        print("PASS: upright F and decimal carry, corners, NV12, exact clock, pause and new session")
    }

    static func checkOwnership() throws {
        let source = try SyntheticFrameSource(width: 320, height: 180)
        source.start()
        var readers = try (0..<3).map { _ in try source.nextFrame() }
        let retained = plane(readers[0])
        try expect(.backpressure) { _ = try source.nextFrame() }
        readers.removeLast()
        let recovered = try source.nextFrame()
        precondition(recovered.sequence == 3 && plane(recovered) != retained)
        precondition(plane(readers[0]) == retained)
        withExtendedLifetime(recovered) {
            source.stop()
            precondition(plane(readers[0]) == retained)
        }
        print("PASS: bounded input, backpressure, release, reuse and retained pixels after stop")
    }

    static func checkScenes() throws {
        try expect(.unsupportedFormat) { _ = try SyntheticFrameSource(width: 321) }
        try expect(.unsupportedFormat) { _ = try SyntheticFrameSource(height: 16) }
        for scene in [SyntheticFrameSource.Scene.dark, .staticDark] {
            let source = try SyntheticFrameSource(width: 320, height: 180, scene: scene)
            source.start()
            let first = try source.nextFrame()
            let second = try source.nextFrame()
            precondition(plane(first).allSatisfy { (16...28).contains($0) })
            precondition((plane(first) == plane(second)) == (scene == .staticDark))
            precondition(second.presentationTime > first.presentationTime)
        }
        for width in [1920, 3840] {
            let source = try SyntheticFrameSource(width: width, height: width * 9 / 16)
            source.start()
            let frame = try source.nextFrame()
            precondition(CVPixelBufferGetWidth(frame.pixelBuffer) == width)
            precondition(CVPixelBufferGetHeight(frame.pixelBuffer) == width * 9 / 16)
        }
        print("PASS: invalid formats, changing and static dark scenes, 1080p and 4K")
    }

    static func main() throws {
        try checkChartAndClock()
        try checkOwnership()
        try checkScenes()
    }
}
