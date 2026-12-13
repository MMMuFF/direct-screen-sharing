import AppKit
import CryptoKit

func log(_ text: String) { NSLog("%@", text) }
func report(_ session: Session, _ message: String) {
  DispatchQueue.main.async {
    let c = Controller.shared
    if c.active === session { c.end(message) }
  }
}

// A restrained diagram of the two endpoints, with system colors for light and dark.
final class Devices: NSView {
  let model: String
  let linked: Bool
  init(_ model: String, linked: Bool) {
    self.model = model
    self.linked = linked
    super.init(frame: .zero)
    for (x, symbol) in [(CGFloat(2), "laptopcomputer"), (CGFloat(132), model)] {
      let v = NSImageView(frame: NSRect(x: x, y: 8, width: 76, height: 64))
      v.image =
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        ?? NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: nil)
      v.symbolConfiguration = .init(pointSize: 46, weight: .light)
      v.contentTintColor = .labelColor
      v.imageScaling = .scaleProportionallyDown
      addSubview(v)
    }
  }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 210, height: 82) }
  override func draw(_ dirtyRect: NSRect) {
    let tint = linked ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor
    let line = NSBezierPath()
    line.move(to: NSPoint(x: 79, y: 35))
    line.line(to: NSPoint(x: 131, y: 35))
    line.lineWidth = 2
    tint.withAlphaComponent(0.42).setStroke()
    line.stroke()
    let dot = NSBezierPath(ovalIn: NSRect(x: 91, y: 21, width: 28, height: 28))
    tint.setFill()
    dot.fill()
    let bolt = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)!
      .withSymbolConfiguration(.init(paletteColors: [.white]))
    bolt?.draw(in: NSRect(x: 99, y: 26, width: 12, height: 18))
  }
}

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate {
  static let shared = Controller()
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 462, height: 402),
    styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
    defer: false)
  let stack = NSStackView()
  let discovery = Discovery()
  var role = UserDefaults.standard.string(forKey: "role").flatMap(Role.init(rawValue:))
  var choosing = false
  var viewOnly = false
  var active: Session?
  var viewer: Viewer?
  var host: Host?
  var generation = 0
  var idle = true
  var previous: Peer?
  var hadLink = false
  var request: Peer?
  var approved: Data?
  var trustedControl = false
  var control = NSButton(checkboxWithTitle: "Allow keyboard and mouse", target: nil, action: nil)
  let remember = NSButton(
    checkboxWithTitle: "Allow reconnects until I quit", target: nil, action: nil)
  var alertText: String?
  var configuring = false
  var lastPermissions = ""
  var started = Date()
  var waiting = false
  func applicationDidFinishLaunching(_ notification: Notification) {
    let bar = NSMenu()
    func submenu(_ title: String) -> NSMenu {
      let menu = NSMenu(title: title)
      let root = NSMenuItem()
      root.submenu = menu
      bar.addItem(root)
      return menu
    }
    let main = submenu("Direct Screen Sharing")
    main.addItem(
      withTitle: "Change Mac Role…", action: #selector(choose), keyEquivalent: ","
    ).target = self
    main.addItem(withTitle: "Forget Trusted Mac", action: #selector(forget), keyEquivalent: "")
      .target = self
    main.addItem(.separator())
    main.addItem(
      withTitle: "Quit Direct Screen Sharing", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    let view = submenu("Window")
    view.addItem(
      withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)),
      keyEquivalent: "f"
    ).keyEquivalentModifierMask = [.command, .control]
    view.addItem(
      withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    NSApp.mainMenu = bar
    window.title = "Direct Screen Sharing"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.center()
    window.isMovableByWindowBackground = true
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 14
    stack.translatesAutoresizingMaskIntoConstraints = false
    let content = window.contentView!
    content.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: content.centerYAnchor, constant: 5),
      stack.widthAnchor.constraint(equalToConstant: 402),
    ])
    if role == nil { choose() } else { home() }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in self?.tick() }

  }
  func reset() {
    window.defaultButtonCell = nil
    for v in stack.arrangedSubviews {
      stack.removeArrangedSubview(v)
      v.removeFromSuperview()
    }
  }
  func label(_ text: String, size: CGFloat = 14, bold: Bool = false) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.preferredMaxLayoutWidth = 360
    field.alignment = .center
    field.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    field.textColor = bold ? .labelColor : .secondaryLabelColor
    field.widthAnchor.constraint(equalToConstant: 360).isActive = true
    stack.addArrangedSubview(field)
    return field
  }
  func heading(_ title: String, _ detail: String, model: String? = nil, linked: Bool = true) {
    reset()
    if let model { stack.addArrangedSubview(Devices(model, linked: linked)) }
    let h = label(title, size: 25, bold: true)
    h.maximumNumberOfLines = 2
    h.lineBreakMode = .byTruncatingTail
    stack.setCustomSpacing(7, after: h)
    let info = label(detail)
    stack.setCustomSpacing(22, after: info)
  }
  @discardableResult func button(_ title: String, _ action: Selector, primary: Bool = false)
    -> NSButton
  {
    let b = NSButton(title: title, target: self, action: action)
    b.bezelStyle = .rounded
    b.controlSize = .large
    if primary {
      b.keyEquivalent = "\r"
      b.widthAnchor.constraint(greaterThanOrEqualToConstant: 172).isActive = true
    }
    return b
  }
  func row(_ buttons: [NSButton]) {
    let r = NSStackView(views: buttons)
    r.spacing = 10
    stack.addArrangedSubview(r)
  }
  func link(_ title: String, _ action: Selector) {
    let b = button(title, action)
    b.isBordered = false
    b.contentTintColor = .linkColor
    b.font = .systemFont(ofSize: 13)
    stack.addArrangedSubview(b)
  }
  @objc func choose() {
    guard idle else { return }
    approved = nil
    discovery.reset()
    choosing = true
    configuring = false
    heading("Which Mac is this?", "Choose how you’ll use this Mac. You can change it later.")
    stack.addArrangedSubview(RoleButton(.main, target: self, action: #selector(selectRole(_:))))
    stack.addArrangedSubview(
      RoleButton(.secondary, target: self, action: #selector(selectRole(_:))))
  }
  @objc func selectRole(_ sender: RoleButton) {
    role = sender.role
    viewOnly = false
    UserDefaults.standard.set(sender.role.rawValue, forKey: "role")
    home()
  }
  @objc func home() {
    idle = true
    configuring = false
    alertText = nil
    waiting = false
    choosing = false
    guard let role else {
      choose()
      return
    }
    previous = discovery.peer
    hadLink = discovery.available
    if role == .secondary
      && (!CGPreflightScreenCaptureAccess() || (!viewOnly && !AXIsProcessTrusted()))
    {
      permissions()
      return
    }
    if let peer = previous, peer.info.role == role {
      heading(
        "Both Macs are set as " + role.title,
        "Change the role on one Mac. The Main Mac controls the Secondary Mac.",
        model: peer.info.model)
    } else if role == .main {
      if let peer = previous {
        if peer.info.ready {
          heading(peer.info.name, "Control this Mac over Thunderbolt.", model: peer.info.model)
          row([button("Connect", #selector(join), primary: true)])
        } else {
          heading(
            "Finish setup on the other Mac",
            "Allow screen sharing on " + peer.info.name
              + ". This window will update automatically.", model: peer.info.model)
        }
      } else {
        heading(
          hadLink ? "Looking for your other Mac…" : "Connect your Macs",
          hadLink
            ? "Open Direct Screen Sharing on the other Mac and choose Secondary Mac."
            : "Connect both Macs with a Thunderbolt cable.", model: "desktopcomputer", linked: false
        )
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        stack.addArrangedSubview(spinner)
      }
    } else {
      heading(
        "Ready to share",
        previous == nil
          ? "Open Direct Screen Sharing on the other Mac and choose Main Mac."
          : "Click Connect on " + previous!.info.name + " to view this screen.",
        model: previous?.info.model ?? "laptopcomputer", linked: previous != nil)
      if approved != nil { link("Forget Trusted Mac", #selector(forget)) }
      if viewOnly { link("Enable keyboard and mouse", #selector(enableControl)) }
    }
    link(role.title + "  ·  Change Role…", #selector(choose))
  }
  @objc func enableControl() {
    viewOnly = false
    permissions()
  }
  @objc func onlyView() {
    viewOnly = true
    home()
  }
  @objc func forget() {
    approved = nil
    trustedControl = false
    if idle { home() } else if host != nil { end("Trust removed.") }
  }
  @objc func permissions() {
    guard idle, role == .secondary else { return }
    configuring = true
    drawPermissions()
  }
  func drawPermissions() {
    let screen = CGPreflightScreenCaptureAccess()
    let input = AXIsProcessTrusted()
    lastPermissions = "\(screen)\(input)"
    heading(
      "Set up this Secondary Mac",
      "Allow access so your Main Mac can see and control this screen. Reopen the app if macOS asks."
    )
    for (ok, title, action) in [
      (screen, "Screen Recording", #selector(record)), (input, "Accessibility", #selector(access)),
    ] {
      let b = button((ok ? "✓  " : "Allow ") + title, action)
      b.widthAnchor.constraint(equalToConstant: 248).isActive = true
      b.isEnabled = !ok
      row([b])
    }
    _ = label("Accessibility enables keyboard and mouse control.", size: 12)
    if screen && input {
      row([button("Continue", #selector(home), primary: true)])
    } else if screen {
      link("Continue with viewing only", #selector(onlyView))
    }
    link("Change Role…", #selector(choose))
  }
  @objc func record() {
    if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
  }
  @objc func access() {
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
  }
  func tick() {
    guard !choosing, let role else { return }
    do { try discovery.poll(role, ready: !configuring) } catch {
      discovery.reset()
      if !idle {
        end("Thunderbolt disconnected.")
        return
      }
    }
    if !idle {
      if waiting && Date().timeIntervalSince(started) > 120 { end("The request timed out.") }
      return
    }
    if configuring {
      _ = discovery.incoming()
      if lastPermissions != "\(CGPreflightScreenCaptureAccess())\(AXIsProcessTrusted())" {
        drawPermissions()
      }
      return
    }
    if role == .secondary, let (wire, peer) = discovery.incoming(), peer.info.role == .main {
      begin(peer, incoming: wire)
      return
    }
    if alertText == nil && (previous != discovery.peer || hadLink != discovery.available) { home() }
  }
  @objc func join() {
    guard idle, let peer = discovery.peer, role?.canView(peer.info.role) == true, peer.info.ready
    else {
      home()
      return
    }
    begin(peer, incoming: nil)
  }
  func begin(_ peer: Peer, incoming: Wire?) {
    idle = false
    waiting = true
    started = Date()
    request = peer
    generation += 1
    let token = generation
    let identity = discovery.identity
    if incoming == nil {
      heading("Connecting…", peer.info.name, model: peer.info.model)
      row([button("Cancel", #selector(cancel))])
    }
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let wire = try incoming ?? Wire.connect(peer.ip, listen: false)
        let session = try Session(
          wire, identity: identity, peer: peer.info.key, host: incoming != nil)
        DispatchQueue.main.async {
          guard self.generation == token else {
            wire.stop()
            return
          }
          self.active = session
          if incoming != nil {
            self.ask(peer, session)
          } else {
            self.waitForApproval(peer, session)
          }
        }
      } catch {
        DispatchQueue.main.async {
          if self.generation == token { self.end("Couldn’t verify the other Mac. Try again.") }
        }
      }
    }
  }
  func ask(_ peer: Peer, _ session: Session) {
    if !viewOnly && approved == peer.info.key && CGPreflightScreenCaptureAccess()
      && (!trustedControl || AXIsProcessTrusted())
    {
      startSharing(session, control: trustedControl)
      return
    }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    heading(
      "Share with \(peer.info.name)?", "Only allow a request you just started on your Main Mac.")
    control.state = viewOnly ? .off : .on
    control.isEnabled = !viewOnly
    remember.state = .off
    stack.addArrangedSubview(control)
    stack.addArrangedSubview(remember)
    row([button("Decline", #selector(cancel)), button("Allow", #selector(allow))])
  }
  @objc func allow() {
    guard let session = active, let peer = request, waiting else { return }
    let enabled = control.state == .on
    guard CGPreflightScreenCaptureAccess(), !enabled || AXIsProcessTrusted() else {
      end("Set up permissions on this Mac, then reconnect.")
      permissions()
      return
    }
    if remember.state == .on {
      approved = peer.info.key
      trustedControl = enabled
    }
    startSharing(session, control: enabled)
  }
  func startSharing(_ session: Session, control: Bool) {
    waiting = false
    heading(
      control ? "Sharing with control" : "Sharing for viewing",
      "The other Mac is connected over Thunderbolt.", model: request?.info.model)
    row([button("Stop Sharing", #selector(cancel))])
    do { try session.send(Data([control ? 1 : 0])) } catch {
      end("The viewer disconnected.")
      return
    }
    host = Host(session: session, control: control)
    host?.run()
  }
  func waitForApproval(_ peer: Peer, _ session: Session) {
    heading(
      "Waiting for approval", "Click Allow on \(peer.info.name).", model: peer.info.model)
    row([button("Cancel", #selector(cancel))])
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let answer = try session.receive(limit: 1)
        guard answer == Data([0]) || answer == Data([1]) else { throw Fault.invalid }
        DispatchQueue.main.async {
          guard self.active === session else { return }
          self.heading("Opening display…", peer.info.name, model: peer.info.model)
          self.row([self.button("Cancel", #selector(self.cancel))])
          do { self.viewer = try Viewer(session, control: answer == Data([1])) } catch {
            self.end(error.localizedDescription)
          }
        }
      } catch {
        report(session, "The other Mac ended the request. Check sharing permissions and try again.")
      }
    }
  }
  @objc func cancel() {
    if host != nil { approved = nil }
    end(nil)
  }
  func end(_ message: String?) {
    generation += 1
    let old = active
    active = nil
    old?.wire.stop()
    host?.stop()
    host = nil
    viewer?.stop()
    viewer = nil
    request = nil
    home()
    if let message {
      alertText = message
      heading("Disconnected", message, model: "desktopcomputer", linked: false)
      row([button("Done", #selector(home), primary: true)])
    }
    window.makeKeyAndOrderFront(nil)
  }
  func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
  func applicationWillTerminate(_ note: Notification) {
    active?.wire.stop()
    host?.stop()
  }
}
@main struct App {
  static func main() {
    let app = NSApplication.shared
    app.delegate = Controller.shared
    app.run()
  }
}
