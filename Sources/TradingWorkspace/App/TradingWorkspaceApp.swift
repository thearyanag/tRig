import AppKit
import SwiftUI

@main
struct TradingWorkspaceApp: App {
  @NSApplicationDelegateAdaptor(WorkspaceAppDelegate.self) private var delegate
  @State private var connections: ConnectionStore
  @State private var portfolio: PortfolioStore
  @State private var telegram = TelegramSession.shared
  @State private var research = ResearchConversationStore()
  @State private var wallet = WalletStore()
  init() {
    AppTypography.registerFonts()
    let connections = ConnectionStore()
    let portfolio = PortfolioStore()
    portfolio.bind(connections)
    _connections = State(initialValue: connections)
    _portfolio = State(initialValue: portfolio)
  }
  var body: some Scene {
    WindowGroup("Trading Workspace", id: "workspace") {
      WorkspaceView()
        .environment(connections)
        .environment(portfolio)
        .environment(telegram)
        .environment(research)
        .environment(wallet)
        .environment(delegate.updates)
        .task {
          delegate.updates.hasActiveWork = { [weak wallet, weak research] in
            wallet?.authorizing == true || wallet?.submitting == true || wallet?.savingWallet == true
              || research?.isResponding == true
          }
          await wallet.observeLocks()
        }
        .font(AppTypography.body)
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1400, height: 900)
    .commands {
      WorkspaceCommands(updates: delegate.updates)
    }

    Window("Component Gallery", id: "components") {
      ComponentGalleryView()
        .font(AppTypography.body)
    }
    .defaultSize(width: 760, height: 860)

  }
}

@MainActor
private final class WorkspaceAppDelegate: NSObject, NSApplicationDelegate {
  let updates = AppUpdateStore()
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    updates.start()
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    let telegram = TelegramSession.shared
    guard telegram.needsGracefulClose else { return .terminateNow }
    Task {
      await telegram.prepareToQuit()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
  func applicationWillTerminate(_ notification: Notification) {
    (LocalDataService.shared as? LocalDataService)?.stop()
  }
}

private struct WorkspaceCommands: Commands {
  let updates: AppUpdateStore
  @Environment(\.openWindow) private var openWindow
  @FocusedValue(\.openAssetSearch) private var search
  @FocusedValue(\.openWorkspaceSettings) private var settings
  @FocusedValue(\.workspaceStore) private var workspace

  var body: some Commands {
    CommandGroup(after: .appInfo) {
      Button("Check for Updates…") { updates.check() }.disabled(!updates.canCheck)
    }
    CommandGroup(replacing: .appSettings) {
      Button("Settings…") { settings?() }
        .keyboardShortcut(",").disabled(settings == nil)
    }
    CommandMenu("Workspace") {
      Button("Search Assets…") { search?() }
        .keyboardShortcut("k").disabled(search == nil)
      Divider()
      Button("Next Watched Asset") { workspace?.step(1) }
        .keyboardShortcut(.downArrow, modifiers: [.command, .option])
        .disabled(workspace?.watchlist.isEmpty != false)
      Button("Previous Watched Asset") { workspace?.step(-1) }
        .keyboardShortcut(.upArrow, modifiers: [.command, .option])
        .disabled(workspace?.watchlist.isEmpty != false)
      Divider()
      Button("Component Gallery") {
        openWindow(id: "components")
      }
      .keyboardShortcut("g", modifiers: [.command, .shift])
    }
  }
}
