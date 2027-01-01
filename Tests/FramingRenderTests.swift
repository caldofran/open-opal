import CoreVideo
import Foundation

extension RenderChecks {
    @MainActor
    static func checkFraming(settings: CameraSettings) throws {
        defer { settings.framing = ManualFraming() }
        let renderer = BokehRenderer()!
        let converter = VirtualCameraFrameConverter()
        for (width, height) in [(1920, 1080), (3840, 2160), (640, 480)] {
            let source = try SyntheticFrameSource(width: width, height: height)
            source.start()
            defer { source.stop() }
            let frame = try source.nextFrame()
            let rotated = width == 640
            let input = rotated ? rotateChart(frame.pixelBuffer) : frame.pixelBuffer
            let image = CGSize(width: width, height: height)

            func render() -> RenderedFrame {
                guard let output = renderer.render(pixelBuffer: input, settings: RenderSettings(settings),
                                                   captureGeneration: renderer.captureGeneration) else {
                    fatalError("Render failed at \(width) with \(settings.framing)")
                }
                return output
            }
            func check(_ output: RenderedFrame, points: [(Double, Double, Int)]) {
                let sink = converter.convert(output.pixelBuffer)!
                require(CVPixelBufferGetWidth(sink) == 1920 && CVPixelBufferGetHeight(sink) == 1080 &&
                        CVPixelBufferGetPixelFormatType(sink) == kCVPixelFormatType_32BGRA, "1080p BGRA")
                let preview = texturePixels(output.texture)
                let converted = pixels(sink)
                if rotated { require(converted[540 * 1920 * 4] == 0, "4:3 pillarbox") }
                for (u, v, y) in points {
                    let level = Int((Double(y - 16) * 255 / 219).rounded())
                    let x = rotated ? 240 + Int(u * 1440) : Int(u * 1920)
                    let a = preview[(Int(v * Double(height)) * width + Int(u * Double(width))) * 4]
                    let b = converted[(Int(v * 1080) * 1920 + x) * 4]
                    require(abs(Int(a) - level) <= 1 && abs(Int(b) - level) <= 2,
                            "\(width) crop \(output.crop) at \(u), \(v): \(a), \(b), expected \(level)")
                }
            }

            settings.framing = ManualFraming()
            let full = render()
            let corners = rotated ? [210, 160, 100, 16] : [16, 100, 160, 210]
            check(full, points: [(0.03, 0.05, corners[0]), (0.97, 0.05, corners[1]),
                                 (0.03, 0.95, corners[2]), (0.97, 0.95, corners[3]), (0.5, 0.5, 64)])
            settings.framing.zoom = 2
            let center = render()
            check(center, points: [(0.03, 0.05, 64), (0.5, rotated ? 0.66 : 0.28, 235)])
            for i in 0..<4 {
                autoreleasepool {
                    let right = i % 2 == 1, bottom = i >= 2
                    settings.framing.zoom = bottom ? 4 : 2
                    settings.framing.panX = right ? 1 : -1
                    settings.framing.panY = bottom ? 1 : -1
                    let output = render()
                    let dx = bottom ? 0.20 : 0.10
                    check(output, points: [(right ? 1 - dx : dx, bottom ? 0.64 : 0.18, corners[i]),
                                           (0.5, 0.5, 64)])
                    for mirror in [false, true] {
                        let mapping = PreviewMapping(crop: output.crop, mirrored: mirror, image: image, view: image)
                        let tap = CGPoint(x: right != mirror ? 1 : 0, y: bottom ? 1 : 0)
                        require(mapping.sensorPoint(tap) == CGPoint(x: right ? 1 : 0, y: bottom ? 1 : 0),
                                "corner tap")
                        let half = bottom ? 0.125 : 0.25
                        require(mapping.sensorPoint(CGPoint(x: 0.5, y: 0.5)) ==
                                CGPoint(x: right ? 1 - half : half, y: bottom ? 1 - half : half), "center tap")
                    }
                }
            }
            let square = PreviewMapping(crop: center.crop, mirrored: true, image: image,
                                        view: CGSize(width: height, height: height))
            require(abs(square.sensorPoint(.zero).x - (0.5 + 0.25 * image.height / image.width)) < 1e-6,
                    "narrow preview must use the retained crop")
            let wide = PreviewMapping(crop: center.crop, mirrored: false, image: image,
                                      view: CGSize(width: width * 2, height: height))
            require(wide.sensorPoint(.zero) == CGPoint(x: 0.25, y: 0.375), "wide preview")
            settings.framing = ManualFraming()
            require(pixels(render().pixelBuffer) == pixels(full.pixelBuffer), "reset must restore all pixels")
        }
        print("PASS: framing, pan, reset, mirror, rotated 4:3 input, focus and 1080p output from HD and 4K")
    }

    /// Simulate ISP rotation without modifying the shared fixture. Chroma is neutral throughout.
    private static func rotateChart(_ source: CVPixelBuffer) -> CVPixelBuffer {
        let w = CVPixelBufferGetWidth(source), h = CVPixelBufferGetHeight(source)
        let result = nv12(width: w, height: h)
        require(CVPixelBufferLockBaseAddress(source, .readOnly) == kCVReturnSuccess, "read chart")
        defer { CVPixelBufferUnlockBaseAddress(source, .readOnly) }
        require(CVPixelBufferLockBaseAddress(result, []) == kCVReturnSuccess, "write chart")
        defer { CVPixelBufferUnlockBaseAddress(result, []) }
        let src = CVPixelBufferGetBaseAddressOfPlane(source, 0)!.assumingMemoryBound(to: UInt8.self)
        let dst = CVPixelBufferGetBaseAddressOfPlane(result, 0)!.assumingMemoryBound(to: UInt8.self)
        let a = CVPixelBufferGetBytesPerRowOfPlane(source, 0), b = CVPixelBufferGetBytesPerRowOfPlane(result, 0)
        for y in 0..<h {
            for x in 0..<w { dst[y * b + x] = src[(h - 1 - y) * a + w - 1 - x] }
        }
        return result
    }
}
