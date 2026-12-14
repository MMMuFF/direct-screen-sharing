import AppKit
import Observation

enum DockIcon: String, CaseIterable {
  case original = "App"
  case studioDisplay = "StudioDisplay"
  case macMini = "MacMini"
  case iMac
  case macBook = "MacBook"

  var title: String {
    switch self {
    case .original: "Default"
    case .studioDisplay: "Studio Display"
    case .macMini: "Mac mini"
    case .iMac, .macBook: rawValue
    }
  }

  // Always load the original from the signed bundle. The running app's
  // applicationIconImage may already be one of the alternate designs.
  var image: NSImage? { NSImage(named: rawValue) }
}

// Appearance belongs to this Mac, independently of its role or paired device.
@MainActor @Observable final class Appearance {
  private let defaults: UserDefaults
  @ObservationIgnored var didChange: (() -> Void)?

  var showInDock: Bool {
    didSet {
      guard showInDock != oldValue else { return }
      defaults.set(showInDock, forKey: "showInDock")
      didChange?()
    }
  }
  var showInMenuBar: Bool {
    didSet {
      guard showInMenuBar != oldValue else { return }
      defaults.set(showInMenuBar, forKey: "showInMenuBar")
      didChange?()
    }
  }
  var icon: DockIcon {
    didSet {
      guard icon != oldValue else { return }
      defaults.set(icon.rawValue, forKey: "dockIcon")
      didChange?()
    }
  }

  var bothHidden: Bool { !showInDock && !showInMenuBar }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    showInDock = defaults.object(forKey: "showInDock") as? Bool ?? true
    showInMenuBar = defaults.object(forKey: "showInMenuBar") as? Bool ?? true
    icon = defaults.string(forKey: "dockIcon").flatMap(DockIcon.init(rawValue:)) ?? .original
  }

  static func isSettingsShortcut(_ event: NSEvent) -> Bool {
    (event.type == .keyDown || event.type == .keyUp)
      && event.modifierFlags.intersection([.command, .shift, .control, .option]) == .command
      && event.charactersIgnoringModifiers == ","
  }
}
