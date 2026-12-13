import Foundation

func maintenanceTests() {
  var quiet = QuietPeriod()
  precondition(!quiet.ready(at: 0, safe: true))
  precondition(!quiet.ready(at: 29, safe: true))
  precondition(!quiet.ready(at: 30, safe: false))
  precondition(!quiet.ready(at: 35, safe: true))
  precondition(!quiet.ready(at: 64, safe: true))
  precondition(quiet.ready(at: 65, safe: true))

  var remote = ViewerActivity()
  precondition(!remote.isAway(at: 1))
  precondition(!remote.receive(Session.decoded, at: 1))
  precondition(remote.receive(ViewerActivity.away, at: 3))
  precondition(remote.isAway(at: 14) && !remote.isAway(at: 15))
  precondition(remote.receive(ViewerActivity.away, at: 20))
  precondition(remote.receive(ViewerActivity.busy, at: 21))
  precondition(!remote.isAway(at: 22))

  let suite = "org.directscreensharing.tests." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  let now = Date()
  let state = RelaunchState(time: now, hidden: true, fullscreen: false, background: true)
  state.save(to: defaults)
  precondition(RelaunchState.consume(from: defaults, at: now.addingTimeInterval(1)) == state)
  precondition(RelaunchState.consume(from: defaults, at: now) == nil)
  state.save(to: defaults)
  precondition(RelaunchState.consume(from: defaults, at: now.addingTimeInterval(901)) == nil)
  print("PASS update deferral, stale viewer veto, one-time relaunch and expiration")
}
