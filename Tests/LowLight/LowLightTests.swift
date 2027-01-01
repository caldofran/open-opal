import CoreVideo
import Foundation
import Metal

@main @MainActor
struct LowLightTests {
    static func main() throws {
        let suite = "com.openopal.low-light.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = CameraSettings(preferences: defaults)
        try testReceipts()
        try testCards()
        try OpalDevice.checkHeartbeatAndControls(settings)
        try testRendering(settings)
    }

    static func testReceipts() throws {
        // Padded rows, including legal black and white. Ignore padding and alpha.
        let y = Luma.videoRange([0, 16, 125, 235, 255, 99], width: 5, height: 1, stride: 6)
        precondition(y == [0, 0, 127, 255, 255])
        let rgb = Luma.bgra([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255],
                            width: 3, height: 1, stride: 12)
        precondition(rgb == [18, 182, 54])

        let session = UUID()
        var window = LowLightWindow(session: session)
        precondition(window.fps == nil && window.mean == nil)
        try window.receive(y, from: .capture(session, 5), at: 0)
        precondition(window.fps == nil)
        // New delivery times and changing pixels cannot rescue a repeated or old source ID.
        let different = Array(repeating: UInt8(30), count: y.count)
        try window.receive(different, from: .capture(session, 5), at: 0.25)
        try window.receive(y, from: .capture(session, 4), at: 0.50)
        try window.receive(different, from: .capture(UUID(), 100), at: 0.75)
        try window.receive(y, from: .unknown, at: 1)
        try window.receive(Array(y.reversed()), from: .capture(session, 6), at: 2)
        precondition(window.fps == 2.5 && window.deliveries == 6 && window.changes == 5)
        precondition(window.fresh == 2 && window.stale == 3 && window.unknown == 1)
        precondition(window.mean == 127.4 && window.blackFraction == 0.4 && window.whiteFraction == 0.4)
        precondition(window.freshChanges == 0 && window.freshPairs == 0)
        precondition(window.gaps(endingAt: 3).overOneSecond == 0)
        let gaps = window.gaps(endingAt: 3.25)
        precondition(gaps.maximum == 1.25 && gaps.overOneSecond == 1)
        do {
            try window.receive(y, from: .unknown, at: 1)
            fatalError("Accepted a backwards receipt")
        } catch LowLightWindow.Error.invalidReceipt {}
        precondition(window.deliveries == 6)
        print("PASS range, clipping, receipt cadence, tail, replay, old session and unknown origin")
    }

    static func testCards() throws {
        let card = BootCard()
        let standby = SplashCard.render(width: 1920, height: 1080)!
        for origin in [Origin.boot, .noSignal, .standby] {
            var window = LowLightWindow(session: UUID())
            for i in 0..<4 {
                let t = Double(i) / 30
                let content = BootCard.Content(isProblem: origin == .noSignal, lines: ["Starting"], elapsed: t)
                let buffer = origin == .standby ? standby : card.render(content, mirrored: false)!
                try window.receive(Luma.read(buffer), from: origin, at: t)
            }
            precondition(window.fps == 30 && window.cards == 4 && window.fresh == 0 && window.mean == nil)
            precondition(origin == .standby ? window.changes == 0 : window.changes > 0)
            print("PASS \(origin) changes \(window.changes)/3, zero fresh frames")
        }
    }

    static func testRendering(_ settings: CameraSettings) throws {
        let renderer = BokehRenderer()!
        let converter = VirtualCameraFrameConverter()
        precondition(settings.lowLightHelp && !settings.bokehEnabled && settings.shadowLift == 0.5)
        for scene in [SyntheticFrameSource.Scene.staticDark, .dark] {
            var baseline: (input: Double, preview: Double)?
            for iso in [400, 1600] {
                // A new fixture per trial gives both variants exactly the same chart sequence.
                let source = try SyntheticFrameSource(scene: scene)
                source.start()
                defer { source.stop() }
                let first = try source.nextFrame()
                let stats = SceneSampler.sample(first.pixelBuffer)!
                precondition(stats.luma > 0 && stats.luma < 0.06 && stats.colour == nil)
                var assist = LowLightAssist()
                for _ in 0..<24 {
                    assist.update(stats, iso: iso, reportedK: 3000, autoExposure: true, autoWhiteBalance: true)
                }
                precondition(assist.gain == (iso == 400 ? 1 : 4) && assist.whiteBalanceK == nil)
                var snapshot = RenderSettings(settings)
                snapshot.exposureGain = Float(assist.gain)
                snapshot.shadowLift /= snapshot.exposureGain
                var input = LowLightWindow(session: first.sessionID)
                var preview = input, feeder = input, replay = input
                for i in 0...30 {
                    try autoreleasepool {
                        let frame = try source.nextFrame()
                        let origin = Origin.capture(frame.sessionID, frame.sequence)
                        let t = Double(i) / 30 // Simulated receipts only.
                        let output = renderer.render(pixelBuffer: frame.pixelBuffer, settings: snapshot,
                                                     captureGeneration: renderer.captureGeneration)!
                        let converted = converter.convert(output.pixelBuffer)!
                        let texture = output.texture
                        let stride = texture.width * 4
                        var bytes = [UInt8](repeating: 0, count: stride * texture.height)
                        texture.getBytes(&bytes, bytesPerRow: stride,
                                         from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
                        let displayed = Luma.bgra(bytes, width: texture.width, height: texture.height, stride: stride)
                        let sent = try Luma.read(converted)
                        precondition(displayed == sent && texture.width == 1920 && texture.height == 1080)
                        try input.receive(Luma.read(frame.pixelBuffer), from: origin, at: t)
                        try preview.receive(displayed, from: origin, at: t)
                        try feeder.receive(sent, from: origin, at: t)
                        // A frozen source ID remains stale even with a retimed or animated output.
                        try replay.receive(sent, from: .capture(first.sessionID, 1), at: t)
                    }
                }
                for window in [input, preview, feeder] {
                    precondition(window.fresh == 31 && window.fps == 30 && window.freshPairs == 30)
                    precondition(window.freshChanges == (scene == .dark ? 30 : 0))
                    precondition(window.blackFraction == Double(135 * 135) / (1920 * 1080))
                    precondition(window.whiteFraction == 0)
                }
                precondition(replay.fps == 30 && replay.fresh == 1 && replay.stale == 30)
                precondition(replay.changes == feeder.changes && replay.freshPairs == 0)
                precondition(preview.mean! > input.mean! && preview.mean! < 30)
                if let baseline {
                    precondition(input.mean == baseline.input && preview.mean! > baseline.preview)
                } else {
                    baseline = (input.mean!, preview.mean!)
                }
                print("\(scene) gain \(assist.gain) input \(input.mean!) preview \(preview.mean!) " +
                      "feeder \(feeder.mean!) black \(preview.blackFraction!) changes \(preview.freshChanges)/30")
            }
        }
    }
}
