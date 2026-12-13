// A throwaway app that runs the production updater without enabling
// discovery, screen recording, login registration or the real Keychain.
import AppKit

@main @MainActor final class Probe: NSObject, NSApplicationDelegate {
  static let shared = Probe()
  var updates: Updates?
  let root = Bundle.main.bundleURL.deletingLastPathComponent()
  func mark(_ event: String) {
    FileManager.default.createFile(
      atPath: root.appendingPathComponent(event).path, contents: Data())
  }
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.delegate = shared
    app.run()
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as! String
    mark("launched-" + version)
    if version == "2" {
      if let state = RelaunchState.consume(), state.hidden && !state.fullscreen && state.background
      {
        mark("restored")
      }
      NSApp.terminate(nil)
      return
    }
    updates = Updates(
      quietSeconds: 1,
      canRestart: { [self] in
        mark("staged")
        return FileManager.default.fileExists(atPath: root.appendingPathComponent("quiet").path)
      },
      saveState: { [self] in
        RelaunchState(time: Date(), hidden: true, fullscreen: false, background: true).save()
        mark("restarting")
      })
    if updates == nil { mark("failed") }
    let timer = Timer(timeInterval: 0.25, repeats: true) { [self] _ in
      if FileManager.default.fileExists(atPath: root.appendingPathComponent("finish").path) {
        NSApp.terminate(nil)
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { NSApp.terminate(nil) }
  }
}
