import Foundation

// An idle timeout alone cannot distinguish watching a movie from being away.
// A foreground viewer vetoes installation on both Macs, even in view-only mode.
struct QuietPeriod {
  let duration: TimeInterval
  private var since: TimeInterval?
  init(seconds: TimeInterval = 30) { duration = seconds }

  mutating func ready(at now: TimeInterval, safe: Bool) -> Bool {
    guard safe else {
      since = nil
      return false
    }
    if since == nil { since = now }
    return now - (since ?? now) >= duration
  }
}

// A missing or stale report must not be mistaken for permission to interrupt
// a viewer. Only send these one-byte reports on the negotiated tile protocol.
struct ViewerActivity {
  static let busy = Data([1])
  static let away = Data([2])
  private var lastAway: TimeInterval?
  mutating func receive(_ message: Data, at now: TimeInterval) -> Bool {
    switch message {
    case Self.away: lastAway = now
    case Self.busy: lastAway = nil
    default: return false
    }
    return true
  }
  func isAway(at now: TimeInterval) -> Bool {
    guard let lastAway, now >= lastAway else { return false }
    return now - lastAway < 12
  }
}

// Short lived, single-use state for a Sparkle restart. Ordinary launches
// continue to use the saved pairing, paused state and normal window behavior.
struct RelaunchState: Codable, Equatable {
  let time: Date
  let hidden: Bool
  let fullscreen: Bool
  let background: Bool

  private static let key = "updateRelaunch"
  func save(to defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
  }

  static func consume(from defaults: UserDefaults = .standard, at now: Date = Date()) -> Self? {
    guard let bytes = defaults.data(forKey: key) else { return nil }
    defaults.removeObject(forKey: key)
    guard let state = try? JSONDecoder().decode(Self.self, from: bytes),
      (0..<600).contains(now.timeIntervalSince(state.time))
    else { return nil }
    return state
  }
}
