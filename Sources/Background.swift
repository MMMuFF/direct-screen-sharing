import AppKit
import CryptoKit
import OSLog
import ServiceManagement

extension Controller: NSMenuDelegate {
  func installMenu() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = NSImage(
      systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Direct Screen Sharing")
    item.button?.toolTip = "Direct Screen Sharing"
    let menu = NSMenu()
    menu.delegate = self
    item.menu = menu
    statusItem = item
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ title: String, _ selector: Selector) {
      menu.addItem(withTitle: title, action: selector, keyEquivalent: "").target = self
    }
    add(viewer == nil ? "Open Direct Screen Sharing" : "Show Remote Desktop", #selector(showApp))
    if let host, host.display != 0, let current = CGDisplayCopyDisplayMode(host.display) {
      let options = NSMenu()
      let parent = menu.addItem(withTitle: "Display Scaling", action: nil, keyEquivalent: "")
      parent.submenu = options
      let detail = "\(current.pixelWidth) × \(current.pixelHeight) pixels"
      options.addItem(withTitle: detail, action: nil, keyEquivalent: "")
      options.addItem(.separator())
      for mode in host.scaling.modes(for: host.display) {
        var title = "\(mode.width) × \(mode.height) · HiDPI 2×"
        if mode.refreshRate > 0 { title += " · \(Int(mode.refreshRate.rounded())) Hz" }
        let item = options.addItem(
          withTitle: title, action: #selector(selectScale(_:)), keyEquivalent: "")
        item.target = self
        item.tag = Int(host.display)
        item.representedObject = mode.ioDisplayModeID
        item.state = mode.ioDisplayModeID == current.ioDisplayModeID ? .on : .off
      }
    }
    if pairing != nil {
      add(recovery.paused ? "Resume" : "Pause", #selector(togglePause))
      add("Forget Mac…", #selector(forget))
    }
    menu.addItem(.separator())
    let status = SMAppService.mainApp.status
    if status == .requiresApproval {
      add("Approve Login Item…", #selector(loginSettings))
    } else {
      add("Open at Login", #selector(toggleLogin))
      menu.items.last?.state = status == .enabled ? .on : .off
    }
    if idle && !blocked { add("Change Mac Role…", #selector(choose)) }
    if let updates {
      menu.addItem(.separator())
      updates.addItems(to: menu)
    }
    menu.addItem(.separator())
    add("Quit Direct Screen Sharing", #selector(quit))
  }
  @objc func selectScale(_ item: NSMenuItem) {
    guard let host, host.display != 0, item.tag == Int(host.display),
      let id = item.representedObject as? Int32,
      let mode = host.scaling.modes(for: host.display).first(where: { $0.ioDisplayModeID == id })
    else { return }
    if CGDisplaySetDisplayMode(host.display, mode, nil) != .success { NSSound.beep() }
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func showApp() {
    NSApp.activate(ignoringOtherApps: true)
    _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
  }
  @objc func loginSettings() { SMAppService.openSystemSettingsLoginItems() }
  func registerLogin() {
    guard role != nil, !UserDefaults.standard.bool(forKey: "loginOptOut") else { return }
    let app = SMAppService.mainApp
    if app.status == .notRegistered || app.status == .notFound {
      do { try app.register() } catch {
        Logger().error(
          "Login registration failed with code \((error as NSError).code,privacy:.public)")
      }
    }
    Logger().notice("Login item status \(app.status.rawValue,privacy:.public)")
  }
  @objc func toggleLogin() {
    let app = SMAppService.mainApp
    do {
      if app.status == .enabled {
        try app.unregister()
        UserDefaults.standard.set(true, forKey: "loginOptOut")
      } else {
        UserDefaults.standard.set(false, forKey: "loginOptOut")
        try app.register()
        if app.status == .requiresApproval { loginSettings() }
      }
    } catch { loginSettings() }
  }
  @objc func togglePause() {
    setPaused(!recovery.paused)
    if !idle { end(nil) } else { home() }
  }
  func setPaused(_ paused: Bool) {
    recovery.paused = paused
    if paused { discardReconnectState() }
    UserDefaults.standard.set(paused, forKey: "paused")
    if !paused { recovery.connected() }
  }
  func restorePairing() {
    do {
      pairing = try store.load()
      if let pairing {
        discovery.identity = try Curve25519.KeyAgreement.PrivateKey(
          rawRepresentation: pairing.privateKey)
        role = pairing.role
        viewOnly = !pairing.control
        recovery.paused = UserDefaults.standard.bool(forKey: "paused")
      }
      blocked = false
    } catch { keychainError() }
  }
  func keychainError() {
    blocked = true
    discovery.reset()
    heading(
      "Unlock your pairing",
      "Direct Screen Sharing couldn’t access its key in the login Keychain. Unlock it, then try again."
    )
    row([button("Try Again", #selector(retryKey), primary: true)])
    window.makeKeyAndOrderFront(nil)
  }
  @objc func retryKey() {
    restorePairing()
    if !blocked {
      registerLogin()
      home()
    }
  }
  func savePair(_ peer: Peer, control: Bool) -> Bool {
    guard let role else { return false }
    if let pairing {
      return pairing.matches(peer.info.key, role: role) && pairing.control == control
    }
    let value = Pairing(
      role: role, privateKey: discovery.identity.rawRepresentation, remoteKey: peer.info.key,
      control: control)
    do {
      try store.save(value)
      pairing = value
      return true
    } catch {
      end(nil)
      keychainError()
      return false
    }
  }
  @objc func forget() {
    guard pairing != nil else { return }
    NSApp.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = "Forget this Mac?"
    a.informativeText =
      "Sharing will stop. Forget the pairing on both Macs before setting up again."
    a.addButton(withTitle: "Cancel")
    a.addButton(withTitle: "Forget Mac")
    guard a.runModal() == .alertSecondButtonReturn else { return }
    setPaused(true)
    if !idle { end(nil) }
    do { try store.remove() } catch {
      keychainError()
      return
    }
    pairing = nil
    discovery.reset()
    discovery.identity = Curve25519.KeyAgreement.PrivateKey()
    recovery = Recovery()
    setPaused(false)
    home()
  }
}
