import CoreVideo
import Foundation

/// Supply independently verified source identity. A receipt timestamp or changing pixels
/// alone cannot identify a live picture, especially after virtual-camera retiming.
enum Origin: Equatable {
    case capture(UUID, Int64)
    case boot, noSignal, standby, unknown
}

/// One serial observer per stage, session, fixed format and trial. Keeps one luma plane
/// in memory for exact comparisons. Never stores buffers, identifiers on disk or media files.
struct LowLightWindow {
    enum Error: Swift.Error { case invalidReceipt, invalidPlane }
    let session: UUID
    private var sequence: Int64?
    private var first: Double?
    private var last: Double?
    private var maximum = 0.0
    private var longGaps = 0
    private var previous: [UInt8]?
    private var previousFresh = false
    private var sum = 0, pixels = 0, black = 0, white = 0

    private(set) var deliveries = 0, changes = 0
    private(set) var fresh = 0, stale = 0, unknown = 0, cards = 0
    private(set) var freshPairs = 0, freshChanges = 0

    init(session: UUID) { self.session = session }

    var fps: Double? {
        guard let first, let last, last > first else { return nil }
        return Double(deliveries - 1) / (last - first)
    }

    func gaps(endingAt end: Double) -> (maximum: Double?, overOneSecond: Int) {
        guard let last else { return (nil, 0) }
        precondition(end.isFinite && end >= last)
        let tail = end - last
        return (max(maximum, tail), longGaps + (tail > 1 ? 1 : 0))
    }

    var mean: Double? { fraction(sum) }
    var blackFraction: Double? { fraction(black) }
    var whiteFraction: Double? { fraction(white) }
    private func fraction(_ count: Int) -> Double? {
        pixels == 0 ? nil : Double(count) / Double(pixels)
    }

    /// Seconds on one monotonic receipt clock. Exclude cards, stale and unverified
    /// deliveries from image statistics and break adjacent pairs at every exclusion.
    mutating func receive(_ y: [UInt8], from origin: Origin, at time: Double) throws {
        guard time.isFinite, time >= 0, time >= (last ?? 0) else { throw Error.invalidReceipt }
        guard !y.isEmpty, previous == nil || previous?.count == y.count else { throw Error.invalidPlane }
        if let last {
            maximum = max(maximum, time - last)
            if time - last > 1 { longGaps += 1 }
        } else {
            first = time
        }
        last = time
        deliveries += 1
        let changed = previous != nil && previous != y
        if changed { changes += 1 }
        previous = y
        let adjacent = previousFresh
        previousFresh = false
        switch origin {
        case .boot, .noSignal, .standby: cards += 1
        case .unknown: unknown += 1
        case let .capture(id, number):
            guard id == session, number > (sequence ?? -1) else {
                stale += 1
                return
            }
            sequence = number
            fresh += 1
            previousFresh = true
            if adjacent {
                freshPairs += 1
                if changed { freshChanges += 1 }
            }
            pixels += y.count
            for value in y {
                sum += Int(value)
                if value == 0 { black += 1 }
                if value == 255 { white += 1 }
            }
        }
    }
}

/// Compare encoded Y' on a common 0...255 scale. Use only 420v and opaque BT.709 BGRA.
enum Luma {
    static func read(_ buffer: CVPixelBuffer) throws -> [UInt8] {
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
            throw LowLightWindow.Error.invalidPlane
        }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        switch CVPixelBufferGetPixelFormatType(buffer) {
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange:
            if let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) {
                return videoRange(base.assumingMemoryBound(to: UInt8.self), width: w, height: h,
                                  stride: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0))
            }
        case kCVPixelFormatType_32BGRA:
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                return bgra(base.assumingMemoryBound(to: UInt8.self), width: w, height: h,
                            stride: CVPixelBufferGetBytesPerRow(buffer))
            }
        default: break
        }
        throw LowLightWindow.Error.invalidPlane
    }

    static func videoRange(_ bytes: UnsafePointer<UInt8>, width: Int, height: Int, stride: Int) -> [UInt8] {
        var result = [UInt8]()
        result.reserveCapacity(width * height)
        for row in 0..<height {
            for x in 0..<width {
                let value = Int(bytes[row * stride + x]) - 16
                result.append(UInt8(clamping: (value * 255 + 109) / 219))
            }
        }
        return result
    }

    static func bgra(_ bytes: UnsafePointer<UInt8>, width: Int, height: Int, stride: Int) -> [UInt8] {
        var result = [UInt8]()
        result.reserveCapacity(width * height)
        for row in 0..<height {
            for x in 0..<width {
                let p = bytes + row * stride + x * 4
                let luma = 722 * Int(p[0]) + 7152 * Int(p[1]) + 2126 * Int(p[2])
                result.append(UInt8((luma + 5000) / 10000))
            }
        }
        return result
    }
}
