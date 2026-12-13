import AppKit
import CoreMedia
import ScreenCaptureKit

final class Host: NSObject, SCStreamOutput, SCStreamDelegate {
  let session: Session
  let controlEnabled: Bool
  let control = Control()
  let display: CGDirectDisplayID
  var stream: SCStream?
  let encoder = Encoder()
  let captureQueue = DispatchQueue(label: "capture", qos: .userInteractive)
  let packed = UnsafeMutableRawPointer.allocate(byteCount: frameBytes, alignment: 64)
  init(session: Session, control: Bool) {
    self.session = session
    controlEnabled = control
    display = makeDisplay()
    super.init()
  }
  deinit { packed.deallocate() }
  func run() {
    guard display != 0 else {
      report(self.session, "macOS could not create the virtual display.")
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
      guard Controller.shared.active === self.session else { return }
      guard let m = CGDisplayCopyDisplayMode(self.display), m.pixelWidth == width,
        m.pixelHeight == height, m.width == width / 2, m.height == height / 2
      else {
        report(
          self.session,
          "The 5K Retina mode is unavailable. Close other virtual displays and try again.")
        return
      }
      Task {
        do { try await self.start() } catch { report(self.session, error.localizedDescription) }
      }
      DispatchQueue.global(qos: .userInteractive).async { self.inputs() }
    }
  }
  @MainActor func start() async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: true)
    guard Controller.shared.active === session else { return }
    guard let screen = content.displays.first(where: { $0.displayID == display }) else {
      throw Fault.invalid
    }
    let filter = SCContentFilter(display: screen, excludingWindows: [])
    let c = SCStreamConfiguration()
    c.width = width
    c.height = height
    c.pixelFormat = kCVPixelFormatType_32BGRA
    c.colorSpaceName = CGColorSpace.displayP3
    c.showsCursor = !controlEnabled
    c.minimumFrameInterval = CMTime(value: 1, timescale: 60)
    c.queueDepth = 3
    let stream = SCStream(filter: filter, configuration: c, delegate: self)
    self.stream = stream
    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
    try await stream.startCapture()
    log("5K capture active")
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    report(self.session, "Stream stopped: \(error)")
  }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard let b = sample.imageBuffer, CVPixelBufferGetWidth(b) == width,
      CVPixelBufferGetHeight(b) == height
    else { return }
    guard
      let arr = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]], let a = arr.first, let status = a[.status] as? Int,
      status == SCFrameStatus.complete.rawValue
    else { return }
    guard CVPixelBufferLockBaseAddress(b, .readOnly) == kCVReturnSuccess else { return }
    defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    guard let p = CVPixelBufferGetBaseAddress(b) else { return }
    let pitch = CVPixelBufferGetBytesPerRow(b)

    do {
      if pitch == strideBytes {
        try session.send(encoder.encode(p))
      } else if pitch >= strideBytes {
        for y in 0..<height { memcpy(packed + y * strideBytes, p + y * pitch, strideBytes) }
        try session.send(encoder.encode(packed))
      }
    } catch { report(self.session, error.localizedDescription) }
  }
  func inputs() {
    do {
      while true {
        let packet = try session.receive(limit: 2048)
        guard controlEnabled else { continue }
        let m = try JSONDecoder().decode(Input.self, from: packet)
        guard m.valid else { throw Fault.invalid }
        DispatchQueue.main.sync {
          guard Controller.shared.active === self.session, self.stream != nil, AXIsProcessTrusted(),
            CGDisplayIsActive(self.display) != 0
          else { return }
          self.control.apply(m, to: CGDisplayBounds(self.display))
        }
      }
    } catch { report(self.session, error.localizedDescription) }
  }
  func stop() {
    session.wire.stop()
    if display != 0 { control.release(CGDisplayBounds(display)) }
    stream?.stopCapture(completionHandler: nil)
    releaseDisplay()
  }
}
