import AppKit

private func familyTests() throws {
  for name in ["MacBook Pro (14-inch, 2023)", "MacBook Air", "MacBookPro18,2", "MacBook"] {
    precondition(MacFamily(product: name) == .macBook)
  }
  for name in ["Mac mini (2024)", "Macmini9,1", "MAC MINI"] {
    precondition(MacFamily(product: name) == .macMini)
  }
  for name in ["iMac (24-inch, 2024)", "iMacPro1,1"] {
    precondition(MacFamily(product: name) == .iMac)
  }
  for name in ["Mac Studio", "Mac Pro", "Studio Display", "Virtual Machine", "", "Mac99,1"] {
    precondition(MacFamily(product: name) == .other)
  }

  // Check both directions of compatibility with the pre-0.5 discovery packet.
  struct OldBeacon: Codable {
    let role: Role
    let ready: Bool
    let service, name, model: String
    let key: Data
    let tiles: Int?
  }
  let encoder = JSONEncoder()
  let decoder = JSONDecoder()
  let current = Beacon.local(randomData(32), role: .secondary, ready: true)
  let packet = try encoder.encode(current)
  let old = try decoder.decode(OldBeacon.self, from: packet)
  precondition(current.valid && packet.count < 1024 && current.macFamily == MacFamily.current)
  precondition(old.model == MacFamily.current.symbol && old.tiles == 1 && old.key == current.key)
  for (symbol, family) in [
    ("laptopcomputer", MacFamily.macBook), ("macmini", .macMini), ("desktopcomputer", .other),
  ] {
    let legacy = OldBeacon(
      role: .main, ready: true, service: "DSS4", name: "Renamed Mac mini", model: symbol,
      key: current.key, tiles: 1)
    let received = try decoder.decode(Beacon.self, from: encoder.encode(legacy))
    precondition(received.valid && received.family == nil && received.macFamily == family)
  }
  var future = current
  future.family = "Future Mac"
  precondition(future.valid && future.macFamily == .other)
}

@MainActor private func pairedIconTests(_ defaults: UserDefaults) {
  let remote = randomData(32)
  let pairing = Pairing(role: .main, privateKey: randomData(32), remoteKey: remote, control: true)
  func beacon(_ family: MacFamily, role: Role = .secondary, key: Data? = nil) -> Beacon {
    Beacon(
      role: role, ready: true, service: "DSS4", name: "Office", model: family.symbol,
      key: key ?? remote, tiles: 1, family: family.rawValue)
  }
  let settings = Appearance(defaults: defaults)
  var refreshes = 0
  settings.didChange = { refreshes += 1 }
  precondition(settings.automatic && settings.resolvedIcon == .original)
  settings.connected(to: beacon(.macBook), pairing: nil)
  settings.connected(to: beacon(.macBook, role: .main), pairing: pairing)
  settings.connected(to: beacon(.macBook, key: randomData(32)), pairing: pairing)
  precondition(refreshes == 0 && settings.resolvedIcon == .original)
  settings.connected(to: beacon(.macMini), pairing: pairing)
  settings.connected(to: beacon(.macMini), pairing: pairing)
  precondition(refreshes == 1 && settings.resolvedIcon == .macMini)
  precondition(defaults.string(forKey: "dockIcon") == nil)
  let reopened = Appearance(defaults: defaults)
  precondition(reopened.automatic && reopened.resolvedIcon == .macMini)
  reopened.automatic = false
  reopened.connected(to: beacon(.iMac), pairing: pairing)
  precondition(!reopened.automatic && reopened.resolvedIcon == .macMini)
  reopened.automatic = true
  precondition(reopened.resolvedIcon == .iMac && defaults.string(forKey: "dockIcon") == nil)
  reopened.icon = .studioDisplay
  reopened.connected(to: beacon(.macBook), pairing: pairing)
  precondition(reopened.resolvedIcon == .studioDisplay)
  reopened.forgetPairedMac()
  precondition(reopened.resolvedIcon == .studioDisplay)
  reopened.automatic = true
  precondition(reopened.resolvedIcon == .original && Appearance(defaults: defaults).automatic)
  let secondary = Pairing(
    role: .secondary, privateKey: randomData(32), remoteKey: remote, control: false)
  reopened.connected(to: beacon(.macBook, role: .main), pairing: secondary)
  precondition(reopened.resolvedIcon == .macBook)
  reopened.connected(to: beacon(.other, role: .main), pairing: secondary)
  precondition(reopened.resolvedIcon == .original)
  reopened.forgetPairedMac()
  precondition(defaults.object(forKey: "pairedMacFamily") == nil)
  for icon in DockIcon.allCases {
    defaults.set(icon.rawValue, forKey: "dockIcon")
    let upgraded = Appearance(defaults: defaults)
    upgraded.connected(to: beacon(.macMini), pairing: pairing)
    precondition(!upgraded.automatic && upgraded.resolvedIcon == icon)
  }
  defaults.removeObject(forKey: "dockIcon")
  defaults.removeObject(forKey: "pairedMacFamily")
  print(
    "PASS device recognition, legacy discovery, pairing, reconnect, offline icons and overrides")
}

@MainActor func appearanceTests() throws {
  let suite = "org.directscreensharing.tests." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }

  defaults.set("main", forKey: "role")
  defaults.set(true, forKey: "loginOptOut")
  try familyTests()
  pairedIconTests(defaults)
  let settings = Appearance(defaults: defaults)
  precondition(settings.showInDock && settings.showInMenuBar && settings.automatic)
  var notified = false
  settings.didChange = { notified = true }
  for dock in [false, true] {
    for menu in [false, true] {
      settings.showInDock = dock
      settings.showInMenuBar = menu
      for icon in DockIcon.allCases {
        settings.icon = icon
        let restored = Appearance(defaults: defaults)
        precondition(restored.showInDock == dock && restored.showInMenuBar == menu)
        precondition(restored.bothHidden == (!dock && !menu))
        precondition(restored.icon == icon)
      }
    }
  }
  precondition(notified)
  notified = false
  settings.showInMenuBar = true
  precondition(!notified)
  defaults.set("UnknownIcon", forKey: "dockIcon")
  precondition(Appearance(defaults: defaults).automatic)
  precondition(defaults.string(forKey: "role") == "main" && defaults.bool(forKey: "loginOptOut"))

  for icon in DockIcon.allCases where icon != .original {
    let file = "Art/\(icon.rawValue).png"
    guard let data = FileManager.default.contents(atPath: file),
      let bitmap = NSBitmapImageRep(data: data)
    else {
      preconditionFailure("Missing Dock icon \(file)")
    }
    precondition(bitmap.pixelsWide == 1024 && bitmap.pixelsHigh == 1024 && bitmap.hasAlpha)
  }

  func local(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags, _ character: String) -> Bool
  {
    let event = NSEvent.keyEvent(
      with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
      context: nil, characters: character, charactersIgnoringModifiers: character,
      isARepeat: false, keyCode: 43)!
    return Appearance.isSettingsShortcut(event)
  }
  precondition(local(.keyDown, .command, ",") && local(.keyUp, .command, ","))
  precondition(!local(.keyDown, [.command, .option], ","))
  precondition(!local(.keyDown, .command, ".") && !local(.keyDown, [], ","))
  print("PASS default visibility, four Dock and menu bar modes, five icons and Settings shortcut")
}
