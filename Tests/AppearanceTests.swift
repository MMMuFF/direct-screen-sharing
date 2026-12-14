import AppKit

@MainActor func appearanceTests() {
  let suite = "org.directscreensharing.tests." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }

  defaults.set("main", forKey: "role")
  defaults.set(true, forKey: "loginOptOut")
  let settings = Appearance(defaults: defaults)
  precondition(settings.showInDock && settings.showInMenuBar && settings.icon == .original)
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
  precondition(Appearance(defaults: defaults).icon == .original)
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
