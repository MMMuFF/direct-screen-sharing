import AppKit
import Metal
import QuartzCore

let shader = """
  #include <metal_stdlib>
  using namespace metal;
  struct Raster { float4 position [[position]]; float2 uv; };
  vertex Raster vs(uint index [[vertex_id]]) {
   float2 uv=float2((index<<1)&2,index&2);
   return {float4(uv*float2(2,-2)+float2(-1,1),0,1),uv};
  }
  fragment float4 fs(Raster r [[stage_in]],texture2d<float> source [[texture(0)]]) {
   constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
   return float4(source.sample(s,r.uv).rgb,1);
  }
  """
final class Surface: NSView {
  let metal = CAMetalLayer()
  let gpu = MTLCreateSystemDefaultDevice()!
  let events = DispatchQueue(label: "input", qos: .userInteractive)
  var session: Session!
  var canControl = false
  var buttons = Set<Int>()
  var imageRect = CGRect.zero
  var cached: MTLTexture?
  var pipeline: MTLRenderPipelineState!
  var queue: MTLCommandQueue!
  var frames = 0
  var start: Double = 0
  var presented = 0
  var lastSize = CGSize.zero
  let decoder = Decoder()
  override var acceptsFirstResponder: Bool { true }
  func setup() throws {
    wantsLayer = true
    layer = metal
    metal.device = gpu
    metal.pixelFormat = .bgra8Unorm
    metal.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
    metal.maximumDrawableCount = 3
    queue = gpu.makeCommandQueue()!
    let lib = try gpu.makeLibrary(source: shader, options: nil)
    let d = MTLRenderPipelineDescriptor()
    d.vertexFunction = lib.makeFunction(name: "vs")
    d.fragmentFunction = lib.makeFunction(name: "fs")
    d.colorAttachments[0].pixelFormat = metal.pixelFormat
    pipeline = try gpu.makeRenderPipelineState(descriptor: d)
  }
  override func layout() {
    super.layout()
    let size = convertToBacking(bounds).size
    guard size.width > 0, size.height > 0 else { return }
    metal.contentsScale = window?.backingScaleFactor ?? 2
    metal.drawableSize = size
    let scale = min(bounds.width / CGFloat(width), bounds.height / CGFloat(height))
    let w = CGFloat(width) * scale
    let h = CGFloat(height) * scale
    imageRect = CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    if size != lastSize {
      log("Viewer backing \(size), 1:1 = \(size.width==5120 && size.height==2880)")
      lastSize = size
    }
    if let t = cached { render(t) }
  }
  func receive() {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    descriptor.storageMode = .shared
    descriptor.usage = .shaderRead
    let buffers = (0..<4).map { _ in
      gpu.makeBuffer(length: frameBytes, options: .storageModeShared)!
    }
    let textures = buffers.map {
      $0.makeTexture(descriptor: descriptor, offset: 0, bytesPerRow: strideBytes)!
    }
    let permits = (0..<4).map { _ in DispatchSemaphore(value: 1) }
    var i = 0
    while true {
      let slot = i % 4
      let gate = permits[slot]
      let tex = textures[slot]
      gate.wait()
      do {
        let frame = try session.receive(limit: frameBytes + bands * 4)
        try decoder.decode(frame, into: buffers[slot].contents())
      } catch {
        // A failed read never reaches the renderer that returns this buffer.
        gate.signal()
        report(self.session, error.localizedDescription)
        return
      }
      DispatchQueue.main.async {
        guard Controller.shared.active === self.session else {
          gate.signal()
          return
        }
        if self.cached == nil {
          Controller.shared.waiting = false
          Controller.shared.recovery.connected()
          Controller.shared.window.orderOut(nil)
          if !Controller.shared.hiddenViewer {
            self.window?.makeKeyAndOrderFront(nil)
            self.window?.makeFirstResponder(self)
            NSApp.activate(ignoringOtherApps: true)
            if !CommandLine.arguments.contains("--window") { self.window?.toggleFullScreen(nil) }
          }
        }
        self.cached = tex
        self.render(tex, gate)
      }
      i += 1
    }
  }
  func render(_ t: MTLTexture, _ gate: DispatchSemaphore? = nil) {
    guard window?.isVisible == true, let drawable = metal.nextDrawable(),
      let cmd = queue.makeCommandBuffer()
    else {
      gate?.signal()
      return
    }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = drawable.texture
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
    let enc = cmd.makeRenderCommandEncoder(descriptor: pass)!
    let r = convertToBacking(imageRect)
    enc.setViewport(
      MTLViewport(
        originX: r.minX, originY: r.minY, width: r.width, height: r.height, znear: 0, zfar: 1))
    enc.setRenderPipelineState(pipeline)
    enc.setFragmentTexture(t, index: 0)
    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    enc.endEncoding()
    cmd.addCompletedHandler { _ in gate?.signal() }
    drawable.addPresentedHandler { d in
      let at = d.presentedTime
      DispatchQueue.main.async {
        if at > 0 {
          self.presented += 1
          if self.presented == 1 { log("First 5K frame presented") }
        }
      }
    }
    cmd.present(drawable)
    cmd.commit()
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  func send(_ m: Input) {
    guard canControl else { return }
    events.async {
      do { try self.session.send(JSONEncoder().encode(m)) } catch {
        report(self.session, error.localizedDescription)
      }
    }
  }
  func input(_ e: NSEvent) -> NSEvent? {
    guard canControl, e.window == window else { return e }
    var m = Input(kind: .move)
    switch e.type {
    case .keyDown, .keyUp, .flagsChanged:
      guard window?.isKeyWindow == true else { return e }
      if e.modifierFlags.contains(.command)
        && ([12, 13].contains(e.keyCode) || (e.keyCode == 3 && e.modifierFlags.contains(.control)))
      {
        return e
      }
      m.kind = e.type == .flagsChanged ? .flags : (e.type == .keyDown ? .keyDown : .keyUp)
      m.key = e.keyCode
      if e.type == .keyDown { m.repeated = e.isARepeat }
    case .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown,
      .rightMouseUp, .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged,
      .scrollWheel:
      let p = convert(e.locationInWindow, from: nil)
      guard imageRect.width > 0, imageRect.height > 0 else { return e }
      let scrolling = e.type == .scrollWheel
      let button = scrolling ? 0 : e.buttonNumber
      guard imageRect.contains(p) || buttons.contains(button) else { return e }
      m.x = min(1, max(0, (p.x - imageRect.minX) / imageRect.width))
      m.y = min(1, max(0, 1 - (p.y - imageRect.minY) / imageRect.height))
      m.button = UInt32(clamping: button)
      if scrolling {
        m.kind = .scroll
        let scale = e.hasPreciseScrollingDeltas ? 1.0 : 12.0
        m.dx = e.scrollingDeltaX * scale
        m.dy = e.scrollingDeltaY * scale
        m.phase = e.cgEvent?.getIntegerValueField(.scrollWheelEventScrollPhase) ?? 0
        m.momentum = e.cgEvent?.getIntegerValueField(.scrollWheelEventMomentumPhase) ?? 0
      } else {
        m.dx = e.deltaX
        m.dy = e.deltaY
        switch e.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
          window?.makeKeyAndOrderFront(nil)
          buttons.insert(button)
          m.kind = .down
          m.clicks = min(32, e.clickCount)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
          buttons.remove(button)
          m.kind = .up
          m.clicks = min(32, e.clickCount)
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: m.kind = .drag
        default: break
        }
      }
    default: return e
    }
    m.flags = UInt64(e.modifierFlags.rawValue)
    if m.valid { send(m) }
    return nil
  }
}
final class Viewer: NSObject, NSWindowDelegate {
  var monitor: Any?
  let win: NSWindow
  let surface = Surface(frame: NSRect(x: 0, y: 0, width: 960, height: 540))
  init(_ session: Session, control: Bool) throws {
    win = NSWindow(
      contentRect: surface.bounds, styleMask: [.titled, .closable, .resizable, .miniaturizable],
      backing: .buffered, defer: false,
      screen: NSScreen.screens.first(where: { $0.localizedName.contains("Studio Display") })
        ?? NSScreen.main)
    super.init()
    try surface.setup()
    surface.session = session
    surface.canControl = control
    win.title = control ? "Direct Screen Sharing" : "Direct Screen Sharing — View Only"
    win.collectionBehavior = .fullScreenPrimary
    win.contentView = surface
    win.contentAspectRatio = NSSize(width: 16, height: 9)
    win.isReleasedWhenClosed = false
    win.delegate = self
    win.acceptsMouseMovedEvents = true
    win.center()
    monitor = NSEvent.addLocalMonitorForEvents(matching: .any) { [weak self] e in
      guard let self else { return e }
      return self.surface.input(e)
    }
    DispatchQueue.global(qos: .userInteractive).async { self.surface.receive() }
  }
  func windowDidResignKey(_ note: Notification) {
    surface.buttons.removeAll()
    surface.send(Input(kind: .release))
  }
  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    win.delegate = nil
    win.orderOut(nil)
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    Controller.shared.hiddenViewer = true
    sender.orderOut(nil)
    return false
  }
}
