import AppKit
import Observation
import Sparkle

@MainActor @Observable
final class AppUpdateStore: NSObject, SPUUpdaterDelegate {
  private(set) var canCheck = false
  private(set) var automaticChecks = false
  private(set) var automaticDownloads = false
  private(set) var lastChecked: Date?
  private(set) var waitingToInstall = false
  let available: Bool

  @ObservationIgnored var hasActiveWork: () -> Bool = { false }
  @ObservationIgnored private var controller: SPUStandardUpdaterController?
  @ObservationIgnored private var observations: [NSKeyValueObservation] = []
  @ObservationIgnored private var installation: Task<Void, Never>?

  init(available: Bool = Bundle.main.object(forInfoDictionaryKey: "TRIGEnableUpdates") as? Bool == true) {
    self.available = available
    super.init()
  }

  func start() {
    guard available, controller == nil else { return }
    let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    self.controller = controller
    let updater = controller.updater
    observations = [
      updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, _ in self?.scheduleRefresh() },
      updater.observe(\.automaticallyChecksForUpdates, options: [.new]) { [weak self] _, _ in self?.scheduleRefresh() },
      updater.observe(\.automaticallyDownloadsUpdates, options: [.new]) { [weak self] _, _ in self?.scheduleRefresh() },
      updater.observe(\.lastUpdateCheckDate, options: [.new]) { [weak self] _, _ in self?.scheduleRefresh() }
    ]
    refresh()
  }

  nonisolated private func scheduleRefresh() {
    Task { @MainActor [weak self] in self?.refresh() }
  }

  private func refresh() {
    guard let updater = controller?.updater else { return }
    canCheck = updater.canCheckForUpdates
    automaticChecks = updater.automaticallyChecksForUpdates
    automaticDownloads = updater.automaticallyDownloadsUpdates
    lastChecked = updater.lastUpdateCheckDate
  }

  func check() {
    guard canCheck else { return }
    controller?.checkForUpdates(nil)
  }

  func setAutomaticChecks(_ enabled: Bool) {
    controller?.updater.automaticallyChecksForUpdates = enabled
    refresh()
  }

  func setAutomaticDownloads(_ enabled: Bool) {
    controller?.updater.automaticallyDownloadsUpdates = enabled
    refresh()
  }

  func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
    untilInvokingBlock installHandler: @escaping () -> Void) -> Bool
  {
    postponeInstallation(installHandler)
  }

  func postponeInstallation(_ installHandler: @escaping () -> Void) -> Bool {
    guard hasActiveWork() else { return false }
    waitingToInstall = true
    installation = Task { [weak self] in
      while let self, self.hasActiveWork() {
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
      }
      self?.waitingToInstall = false
      installHandler()
      self?.installation = nil
    }
    return true
  }
}
