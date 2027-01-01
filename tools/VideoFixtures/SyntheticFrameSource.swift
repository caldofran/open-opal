import CoreMedia
import CoreVideo
import Foundation

/// Deterministic, upright 420v input. No timer, device discovery or app dependency.
final class SyntheticFrameSource: TestFrameSource {
    enum Scene { case chart, dark, staticDark }

    let format: VideoFormat
    private let scene: Scene
    private let pool: CVPixelBufferPool
    private let limits = [kCVPixelBufferPoolAllocationThresholdKey as String: 3] as CFDictionary
    private var sessionID: UUID?
    private var paused = false
    private var sequence: Int64 = 0

    init(width: Int = 1920, height: Int = 1080, scene: Scene = .chart) throws {
        guard (64...3840).contains(width), (32...2160).contains(height),
              width.isMultiple(of: 2), height.isMultiple(of: 2) else {
            throw FrameSourceError.unsupportedFormat
        }
        self.scene = scene
        format = VideoFormat(width: width, height: height,
                             pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                             frameDuration: CMTime(value: 1, timescale: 30))
        let attributes: [String: Any] = [
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferPixelFormatTypeKey as String: format.pixelFormat,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        var result: CVPixelBufferPool?
        let status = CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &result)
        guard status == kCVReturnSuccess, let result else { throw FrameSourceError.coreVideo(status) }
        pool = result
    }

    func start() {
        guard sessionID == nil else { return }
        sessionID = UUID()
        sequence = 0
        paused = false
    }

    func pause() { paused = true }
    func resume() { paused = false }

    func stop() {
        sessionID = nil
        CVPixelBufferPoolFlush(pool, .excessBuffers)
    }

    func nextFrame() throws -> VideoFrame {
        guard let sessionID else { throw FrameSourceError.stopped }
        guard !paused else { throw FrameSourceError.paused }
        var result: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limits, &result)
        if status == kCVReturnWouldExceedAllocationThreshold { throw FrameSourceError.backpressure }
        guard status == kCVReturnSuccess, let result else { throw FrameSourceError.coreVideo(status) }
        try draw(into: result)
        let frame = VideoFrame(sessionID: sessionID, sequence: sequence,
                               presentationTime: CMTime(value: sequence, timescale: format.frameDuration.timescale),
                               duration: format.frameDuration, pixelBuffer: result)
        sequence += 1
        return frame
    }

    private func draw(into buffer: CVPixelBuffer) throws {
        let status = CVPixelBufferLockBaseAddress(buffer, [])
        guard status == kCVReturnSuccess else { throw FrameSourceError.coreVideo(status) }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let uv = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else {
            throw FrameSourceError.coreVideo(kCVReturnInvalidPixelBufferAttributes)
        }
        let width = format.width, height = format.height
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        memset(uv, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * (height / 2))
        memset(y, scene == .chart ? 64 : 18, stride * height)

        func square(_ x: Int, _ row: Int, _ size: Int, _ level: Int32) {
            for line in row..<(row + size) {
                memset(y + line * stride + x, level, size)
            }
        }

        let side = min(width, height) / 8
        let dark = scene != .chart
        square(0, 0, side, 16)
        square(width - side, 0, side, dark ? 20 : 100)
        square(0, height - side, side, dark ? 22 : 160)
        square(width - side, height - side, side, dark ? 24 : 210)

        // 3×5 bitmap cells avoid font, locale and Core Graphics transform differences.
        let cell = min(width / 32, height / 10)
        let left = (width - 27 * cell) / 2
        let top = (height - 5 * cell) / 2
        func glyph(_ rows: [Int], at index: Int) {
            for (row, bits) in rows.enumerated() {
                for column in 0..<3 where bits & (4 >> column) != 0 {
                    square(left + (4 * index + column) * cell, top + row * cell, cell, dark ? 28 : 235)
                }
            }
        }
        glyph([7, 4, 6, 4, 4], at: 0) // F
        var counter = scene == .staticDark ? 0 : Int(sequence % 1_000_000)
        for index in (1...6).reversed() {
            glyph(Self.digits[counter % 10], at: index)
            counter /= 10
        }
    }

    private static let digits = [
        [7, 5, 5, 5, 7], [2, 6, 2, 2, 7], [7, 1, 7, 4, 7], [7, 1, 7, 1, 7],
        [5, 5, 7, 1, 1], [7, 4, 7, 1, 7], [7, 4, 7, 5, 7], [7, 1, 1, 1, 1],
        [7, 5, 7, 5, 7], [7, 5, 7, 1, 7],
    ]
}
