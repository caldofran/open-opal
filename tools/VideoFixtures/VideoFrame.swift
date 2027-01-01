import CoreMedia
import CoreVideo
import Foundation

/// A reader owns the pixels until it releases the last strong reference.
/// Treat both planes as immutable. Time is relative to this session only.
struct VideoFrame {
    let sessionID: UUID
    let sequence: Int64
    let presentationTime: CMTime
    let duration: CMTime
    let pixelBuffer: CVPixelBuffer
}

struct VideoFormat {
    let width: Int
    let height: Int
    let pixelFormat: OSType
    let frameDuration: CMTime
}

/// Pull interface for serial test drivers. Live callbacks need no polling adapter.
protocol TestFrameSource: AnyObject {
    var format: VideoFormat { get }
    func start()
    func pause()
    func resume()
    func stop()
    func nextFrame() throws -> VideoFrame
}

enum FrameSourceError: Error, Equatable {
    case unsupportedFormat
    case stopped
    case paused
    case backpressure
    case coreVideo(CVReturn)
}
