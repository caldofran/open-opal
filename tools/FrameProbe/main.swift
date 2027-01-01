// Local timing probe for F0-05 and F0-06. Reserve the C1 before use.
// Print metrics only. No media files, networking, preview or audio input.

import AVFoundation
import CoreMedia
import CoreVideo
import Darwin
import Foundation

func now() -> Double { ProcessInfo.processInfo.systemUptime }
func log(_ s: String) {
  print(s)
  fflush(stdout)
}
func fail(_ s: String) -> Never {
  log(s)
  exit(1)
}
let args = CommandLine.arguments
let trace = args.count == 4 && args[3] == "--events"
guard args.count == 3 || trace, let duration = Double(args[2]), duration >= 1, duration <= 300,
  ["A", "B", "C"].contains(args[1])
else { fail("Usage: FrameProbe A|B|C seconds (1–300) [--events]") }
let candidates = AVCaptureDevice.DiscoverySession(
  deviceTypes: [.external], mediaType: .video, position: .unspecified
).devices.filter { d in
  switch args[1] {
  case "A": return d.localizedName == "Opal C1" && d.modelID == "UVC Camera VendorID_999 ProductID_63037"
  case "B": return d.localizedName == "Opal Composer"
  case "C": return d.localizedName == "Open Opal Camera"
  default: return false
  }
}
guard candidates.count == 1, let dev = candidates.first else {
  fail("Source missing or ambiguous")
}
if dev.isInUseByAnotherApplication { fail("In use") }
guard
  let fmt = dev.formats.first(where: { f in
    let size = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
    return size.width == 1920 && size.height == 1080
      && f.videoSupportedFrameRateRanges.contains { abs($0.maxFrameRate - 30) < 0.01 }
  }),
  let frame = fmt.videoSupportedFrameRateRanges.first(where: { abs($0.maxFrameRate - 30) < 0.01 })?
    .minFrameDuration
else { fail("1080p30 unavailable") }

final class Counters: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  var start = 0.0, first = 0.0, last = 0.0, maxGap = 0.0, lastNew = 0.0, maxSame = 0.0
  var count = 0, cuts = 0, drops = 0, distinct = 0
  var previous: UInt64?
  // Wall time correlates sleep and USB events. FPS uses monotonic time.
  var lastWall = 0.0, lastChangeWall = 0.0
  var pendingChange = false
  func captureOutput(
    _ output: AVCaptureOutput, didDrop sample: CMSampleBuffer, from connection: AVCaptureConnection
  ) { drops += 1 }
  func captureOutput(
    _ output: AVCaptureOutput, didOutput sample: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    let t = now()
    guard let image = CMSampleBufferGetImageBuffer(sample) else { return }
    if count == 0 {
      first = t
      lastNew = t
      log(
        "first buffer \(t-start)s, \(CVPixelBufferGetWidth(image))x\(CVPixelBufferGetHeight(image))"
      )
    } else {
      maxGap = max(maxGap, t - last)
      if t - last > 1 { cuts += 1 }
    }
    last = t
    count += 1
    let wall = trace ? Date().timeIntervalSince1970 : 0
    if trace {
      if lastWall > 0 && wall - lastWall > 1 {
        log(String(format: "buffer unix %.3f after %.3f s without delivery", wall, wall - lastWall))
      }
      lastWall = wall
    }
    guard CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { return }
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    guard CVPixelBufferGetPlaneCount(image) > 0, CVPixelBufferGetWidthOfPlane(image, 0) == 1920,
      CVPixelBufferGetHeightOfPlane(image, 0) == 1080,
      let p = CVPixelBufferGetBaseAddressOfPlane(image, 0)
    else { return }
    let ptr = p.assumingMemoryBound(to: UInt8.self)
    let stride = CVPixelBufferGetBytesPerRowOfPlane(image, 0)
    // Repeated samples on a luma grid alone cannot prove a freeze.
    var h: UInt64 = 0
    for y in 1...16 {
      for x in 1...16 { h = (h &* 131) &+ UInt64(ptr[(y * 60) * stride + x * 110]) }
    }
    if previous != h {
      maxSame = max(maxSame, t - lastNew)
      lastNew = t
      distinct += 1
      previous = h
      if trace {
        if lastChangeWall > 0 && wall - lastChangeWall > 1 {
          log(String(format: "change unix %.3f after %.3f s without changes", wall, wall - lastChangeWall))
          pendingChange = true
        } else if pendingChange {
          log(String(format: "second change unix %.3f", wall))
          pendingChange = false
        }
        lastChangeWall = wall
      }
    }
  }
  func report(_ end: Double) {
    guard count > 0 else {
      log("No buffers")
      return
    }
    guard count > 1, last > first else {
      log("No valid interval. Frame rate unavailable")
      return
    }
    let tail = max(0, end - last)
    log(
      String(
        format:
          "duration %.3f buffers %d fps %.3f changes %d maxUnchanged_ms %.2f meanInterval_ms %.2f maxGap_ms %.2f gaps %d drops %d",
        end - first, count, Double(count - 1) / (last - first), distinct,
        max(maxSame, end - lastNew) * 1000, (last - first) / Double(count - 1) * 1000,
        max(maxGap, tail) * 1000, cuts + (tail > 1 ? 1 : 0), drops))
  }
}

func measure() {
  let session = AVCaptureSession()
  let counter = Counters()
  let queue = DispatchQueue(label: "local.stats")
  let output = AVCaptureVideoDataOutput()
  output.alwaysDiscardsLateVideoFrames = true
  output.setSampleBufferDelegate(counter, queue: queue)
  do {
    let initialFormat = dev.activeFormat
    let initialMin = dev.activeVideoMinFrameDuration
    let initialMax = dev.activeVideoMaxFrameDuration
    let input = try AVCaptureDeviceInput(device: dev)
    session.beginConfiguration()
    guard session.canAddInput(input) else { fail("Input unavailable") }
    session.addInput(input)
    guard session.canAddOutput(output) else { fail("Output unavailable") }
    session.addOutput(output)
    guard
      output.availableVideoPixelFormatTypes.contains(
        kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
    else { fail("420v unavailable") }
    output.videoSettings = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    ]
    try dev.lockForConfiguration()
    dev.activeFormat = fmt
    dev.activeVideoMinFrameDuration = frame
    dev.activeVideoMaxFrameDuration = frame
    dev.unlockForConfiguration()
    session.commitConfiguration()
    counter.start = now()
    session.startRunning()
    let start = now()
    while queue.sync(execute: { counter.count == 0 }) && now() - start < 10 {
      Thread.sleep(forTimeInterval: 0.1)
    }
    let first = queue.sync { counter.first }
    if first > 0 {
      var elapsed = 0.0
      while elapsed < duration {
        elapsed = min(elapsed + 60, duration)
        Thread.sleep(forTimeInterval: max(0, first + elapsed - now()))
        queue.sync { counter.report(now()) }
      }
    } else {
      log("No first buffer in 10 seconds")
    }
    session.stopRunning()
    log("Session stopped")
    if dev.isConnected && !dev.isInUseByAnotherApplication {
      try dev.lockForConfiguration()
      dev.activeFormat = initialFormat
      dev.activeVideoMinFrameDuration = initialMin
      dev.activeVideoMaxFrameDuration = initialMax
      dev.unlockForConfiguration()
      log("Session configuration restored")
    } else {
      fail("Device busy or disconnected. Verify settings before continuing.")
    }
    exit(first > 0 ? 0 : 2)
  } catch { fail("AVFoundation error \((error as NSError).code)") }
}

let status = AVCaptureDevice.authorizationStatus(for: .video)
log("Video authorization status \(status.rawValue)")
switch status {
case .authorized: DispatchQueue.global().async { measure() }
case .notDetermined:
  AVCaptureDevice.requestAccess(for: .video) { ok in
    if ok { DispatchQueue.global().async { measure() } } else { fail("Camera access denied") }
  }
  DispatchQueue.main.asyncAfter(deadline: .now() + 90) {
    if AVCaptureDevice.authorizationStatus(for: .video) != .authorized {
      fail("Authorization timed out")
    }
  }
default: fail("Camera access unavailable")
}
dispatchMain()
