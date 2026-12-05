import Foundation
import Testing
@testable import TradingWorkspace

@Test @MainActor func updatesRemainInactiveInDevelopmentBuilds() {
  let updates = AppUpdateStore(available: false)
  updates.start()
  updates.setAutomaticChecks(true)
  updates.setAutomaticDownloads(true)
  #expect(!updates.available && !updates.canCheck)
  #expect(!updates.automaticChecks && !updates.automaticDownloads)
}

@Test @MainActor func idleWorkDoesNotPostponeTheSparkleInstaller() {
  let updates = AppUpdateStore(available: false)
  var invoked = false
  #expect(!updates.postponeInstallation { invoked = true })
  #expect(!updates.waitingToInstall && !invoked)
}

@Test @MainActor func activeWorkDefersInstallationUntilTheOperationFinishes() async throws {
  let updates = AppUpdateStore(available: false)
  var busy = true
  var calls = 0
  updates.hasActiveWork = { busy }
  #expect(updates.postponeInstallation { calls += 1 })
  try await Task.sleep(for: .milliseconds(30))
  #expect(updates.waitingToInstall && calls == 0)
  busy = false
  for _ in 0..<100 {
    if calls > 0 { break }
    try await Task.sleep(for: .milliseconds(20))
  }
  #expect(calls == 1 && !updates.waitingToInstall)
}
