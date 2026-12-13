import AppKit

extension Controller {
  @objc func screenAsleep() { sleeping = true }
  @objc func screenAwake() { sleeping = false }

  var viewerAway: Bool {
    guard let viewer, !waiting, viewer.surface.buttons.isEmpty else { return false }
    if sleeping || hiddenViewer || viewer.win.isMiniaturized { return true }
    return !viewer.win.isOnActiveSpace || !viewer.win.occlusionState.contains(.visible)
  }

  var safeToRestart: Bool {
    guard !waiting, !blocked, !choosing, !configuring, reconnectWindow == nil,
      !window.isKeyWindow, NSEvent.pressedMouseButtons == 0
    else { return false }
    if let host {
      return host.control.keys.isEmpty && host.control.buttons.isEmpty
        && host.viewerActivity.isAway(at: ProcessInfo.processInfo.systemUptime)
    }
    if let viewer {
      guard viewerAway else { return false }
      if hiddenViewer || viewer.win.isMiniaturized || sleeping { return true }
      // Recreating a full-screen Space can switch desktops. Leave the
      // main Mac alone while the user is working in another app.
      let events: [CGEventType] = [.keyDown, .mouseMoved, .leftMouseDown, .scrollWheel]
      return events.allSatisfy {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) > 120
      }
    }
    return idle
  }

  func prepareForUpdate() {
    let win = viewer?.win ?? reconnectWindow
    RelaunchState(
      time: Date(), hidden: hiddenViewer || win?.isMiniaturized == true,
      fullscreen: hiddenViewer ? restoreFullscreen : (win?.styleMask.contains(.fullScreen) ?? true),
      background: !NSApp.isActive
    ).save()
  }

  // Keep the viewer's existing Space during a brief restart of the host.
  // Cover the last desktop and remove the input monitor immediately.
  func keepWindow(_ old: Viewer) {
    let win = old.win
    old.stop(keepingWindow: true)
    let cover = NSView(frame: win.contentLayoutRect)
    cover.wantsLayer = true
    cover.layer?.backgroundColor = NSColor.black.cgColor
    let label = NSTextField(labelWithString: "Reconnecting…")
    label.textColor = .lightGray
    label.font = .systemFont(ofSize: 17, weight: .medium)
    label.translatesAutoresizingMaskIntoConstraints = false
    cover.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
    ])
    win.contentView = cover
    win.delegate = self
    reconnectWindow = win
    reconnectDeadline = ProcessInfo.processInfo.systemUptime + 30
  }

  func expireReconnectState() {
    let now = ProcessInfo.processInfo.systemUptime
    if let deadline = reconnectDeadline, now >= deadline {
      releaseWindow()
    }
    if let deadline = displayDeadline, now >= deadline {
      releaseDisplay()
      displayDeadline = nil
    }
  }

  private func releaseWindow() {
    reconnectWindow?.delegate = nil
    reconnectWindow?.close()
    reconnectWindow = nil
    reconnectDeadline = nil
  }

  func discardReconnectState() {
    releaseWindow()
    if displayDeadline != nil {
      releaseDisplay()
      displayDeadline = nil
    }
  }
}
