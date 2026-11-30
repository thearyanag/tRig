import AppKit
import SwiftUI

private struct WalletBalanceTarget: Equatable {
  let network: WalletNetwork
  let account: WalletAccount

  func requestID(refresh: UUID) -> String { "\(network.id):\(account.id):\(refresh)" }
}

struct WalletControl: View {
  private enum WalletSheet { case setup, swap }

  @Environment(WalletStore.self) private var store
  @State private var showing = false
  @State private var showingSetup = false
  @State private var showingSwap = false
  @State private var sheetAfterPopover: WalletSheet?
  @State private var selectedWalletID: UUID?
  @State private var networks: [WalletNetwork] = []
  @State private var networkError: String?
  @State private var homeRead: (target: WalletBalanceTarget, result: Result<String, WalletFailure>)?
  let marketAsset: Asset

  private var wallet: TradingWallet? {
    store.wallets.first { $0.id == selectedWalletID } ?? store.wallets.first
  }

  private var walletNetworks: [WalletNetwork] {
    guard let wallet else { return [] }
    return networks.filter { network in wallet.accounts.contains { $0.family == network.family } }
  }

  private var homeNetwork: WalletNetwork? {
    walletNetworks.first { $0.id == marketAsset.chainID } ?? walletNetworks.first
  }

  private var homeTarget: WalletBalanceTarget? {
    guard let network = homeNetwork,
      let account = wallet?.accounts.first(where: { $0.family == network.family })
    else { return nil }
    return WalletBalanceTarget(network: network, account: account)
  }

  private var homeBalance: Result<String, WalletFailure>? {
    homeRead?.target == homeTarget ? homeRead?.result : nil
  }

  private var needsWalletData: Bool { showing || store.isUnlocked }

  private var toolbarBalance: (display: String, exact: String)? {
    guard store.isUnlocked, let network = homeNetwork,
      let amount = try? homeBalance?.get()
    else { return nil }
    return ("\(DisplayFormat.compactBalance(amount)) \(network.symbol)", "\(amount) \(network.symbol)")
  }

  private var toolbarStatus: String {
    if wallet == nil { return "Wallet" }
    return store.isUnlocked ? "Wallet unlocked" : "Wallet locked"
  }

  var body: some View {
    let balance = toolbarBalance
    Button {
      if store.wallets.isEmpty && store.loadError == nil {
        showingSetup = true
      } else {
        showing.toggle()
      }
    } label: {
      Label(balance?.display ?? toolbarStatus,
        systemImage: store.wallets.isEmpty ? "wallet.bifold" : store.isUnlocked ? "lock.open" : "lock")
        .font(AppTypography.caption).monospacedDigit().padding(.horizontal, 11).frame(height: 30)
    }
    .buttonStyle(TerminalControlStyle(glass: .init(cornerRadius: 15)))
    .help(balance?.exact ?? toolbarStatus)
    .accessibilityLabel("Wallet")
    .accessibilityValue(balance.map { "Unlocked, \($0.exact) available" }
      ?? (store.wallets.isEmpty ? "" : store.isUnlocked ? "Unlocked" : "Locked"))
    .task(id: needsWalletData) {
      guard needsWalletData else { return }
      do {
        let available = try await WalletNetworkClient().networks()
        guard !Task.isCancelled else { return }
        networks = available
        networkError = nil
      } catch {
        guard !Task.isCancelled else { return }
        if networks.isEmpty { networks = [.solana] }
        networkError = "Couldn’t load the wallet network list."
      }
    }
    .task(id: needsWalletData ? homeTarget?.requestID(refresh: store.balanceRefreshID) : nil) {
      guard needsWalletData, let target = homeTarget else { return }
      let result: Result<String, WalletFailure>
      do {
        let balance = try await WalletNetworkClient().balance(network: target.network, account: target.account)
        result = .success(balance.amount)
      } catch {
        result = .failure(WalletFailure(error.localizedDescription))
      }
      if !Task.isCancelled { homeRead = (target, result) }
    }
    .popover(isPresented: $showing, arrowEdge: .top) {
      WalletPanelView(marketNetwork: marketAsset.chainID, wallet: wallet, selectedWalletID: $selectedWalletID,
        walletNetworks: walletNetworks, homeNetwork: homeNetwork, homeBalance: homeBalance,
        networkError: networkError) {
        sheetAfterPopover = .setup
        showing = false
      } onSwap: {
        sheetAfterPopover = .swap
        showing = false
      }
        .preferredColorScheme(.dark)
        .onDisappear {
          guard let sheet = sheetAfterPopover else { return }
          sheetAfterPopover = nil
          Task {
            switch sheet {
            case .setup: showingSetup = true
            case .swap: showingSwap = true
            }
          }
        }
    }
    .sheet(isPresented: $showingSetup, onDismiss: {
      if !store.wallets.isEmpty { showing = true }
    }) {
      WalletSetupView(onComplete: { wallet in
        selectedWalletID = wallet.id
        showingSetup = false
      }, onCancel: { showingSetup = false })
      .id(store.lockID)
      .interactiveDismissDisabled(store.savingWallet)
      .preferredColorScheme(.dark)
    }
    .sheet(isPresented: $showingSwap) {
      ExecutionQuoteView(marketAsset: marketAsset, initialChain: homeNetwork?.id ?? marketAsset.chainID,
        initialFundingWalletID: wallet?.id)
    }
  }
}

struct WalletPanelView: View {
  let marketNetwork: String
  let wallet: TradingWallet?
  @Binding var selectedWalletID: UUID?
  let walletNetworks: [WalletNetwork]
  let homeNetwork: WalletNetwork?
  let homeBalance: Result<String, WalletFailure>?
  let networkError: String?
  let onAddWallet: () -> Void
  let onSwap: () -> Void
  @Environment(WalletStore.self) private var store

  private enum Screen { case home, receive, send, backup, activity }
  @State private var screen = Screen.home
  @State private var sendFamily = WalletFamily.solana
  @State private var networkID = "solana"
  @State private var sendRead: (target: WalletBalanceTarget, amount: String)?
  @State private var showingAddresses = false
  @State private var error: String?
  @State private var backup: WalletSecret?
  @State private var walletAction: Task<Void, Never>?

  private var network: WalletNetwork? {
    guard screen == .send else { return homeNetwork }
    return walletNetworks.first { $0.id == networkID && $0.family == sendFamily }
  }

  private var sendTarget: WalletBalanceTarget? {
    guard screen == .send, let network, network != homeNetwork,
      let account = wallet?.accounts.first(where: { $0.family == network.family })
    else { return nil }
    return WalletBalanceTarget(network: network, account: account)
  }

  private var balance: String? {
    if network == homeNetwork { return try? homeBalance?.get() }
    return sendRead?.target == sendTarget ? sendRead?.amount : nil
  }

  private var emptyBalance: Bool { balance.map { Decimal(string: $0) == .zero } == true }

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      switch screen {
      case .home: home
      case .receive: receive
      case .send:
        if let wallet, let account = wallet.addressAccounts.first(where: { $0.family == sendFamily }) {
          WalletSendView(wallet: wallet, network: network, account: account, balance: balance,
            availableNetworks: walletNetworks, family: $sendFamily, networkID: $networkID,
            onBack: { goHome() })
            .id("\(sendFamily.rawValue):\(networkID):\(account.id)")
        }
      case .backup: backupScreen
      case .activity:
        backHeader("Wallet Activity")
        WalletActivityView(store: store, wallet: wallet, networks: walletNetworks)
      }
      if let error { Text(error).font(AppTypography.caption).foregroundStyle(.orange) }
    }
    .padding(17)
    .frame(width: 380)
    .background(TerminalStyle.panel)
    .task(id: sendTarget?.requestID(refresh: store.balanceRefreshID)) {
      guard let target = sendTarget,
        let value = try? await WalletNetworkClient().balance(network: target.network, account: target.account),
        !Task.isCancelled
      else { return }
      sendRead = (target, value.amount)
    }
    .onChange(of: store.lockID) { _, _ in
      backup = nil
      walletAction?.cancel()
      if screen == .backup || screen == .send { goHome() }
    }
    .onDisappear { backup = nil; walletAction?.cancel() }
  }

  private var home: some View {
    VStack(alignment: .leading, spacing: 13) {
      if let loadError = store.loadError { Text(loadError).foregroundStyle(.orange) }
      if let wallet {
        walletHeader(wallet)
        Divider()
        balanceSummary
        if let networkError { Text(networkError).font(AppTypography.caption).foregroundStyle(.orange) }
        HStack(spacing: 8) {
          walletActionButton(
            "Receive", icon: "arrow.down.to.line", primary: emptyBalance
          ) { open(.receive) }
          .disabled(wallet.addressAccounts.isEmpty)
          walletActionButton("Send", icon: "arrow.up.right") { open(.send) }
            .disabled(network == nil || (emptyBalance && walletNetworks.count == 1))
          walletActionButton("Swap", icon: "arrow.left.arrow.right", action: onSwap)
            .disabled(wallet.addressAccounts.isEmpty)
            .help("Swap or bridge assets")
          walletActionButton("Activity", icon: "clock") { open(.activity) }
        }
      }
    }
  }

  private func walletHeader(_ wallet: TradingWallet) -> some View {
    HStack(spacing: 8) {
      Menu {
        ForEach(store.wallets) { item in
          Button {
            showingAddresses = false
            selectedWalletID = item.id
          } label: {
            if item.id == wallet.id { Label(item.label, systemImage: "checkmark") }
            else { Text(item.label) }
          }
        }
        Divider()
        Button("Add wallet", action: onAddWallet)
      } label: {
        Label(wallet.label, systemImage: "wallet.bifold")
          .font(AppTypography.bodySemibold).lineLimit(1)
      }
      .menuStyle(.borderlessButton)
      .accessibilityLabel("Switch wallet")

      Button { showingAddresses.toggle() } label: {
        Image(systemName: "document.on.document").frame(width: 27, height: 26)
          .background(showingAddresses ? TerminalStyle.accent.opacity(0.16) : .clear,
            in: RoundedRectangle(cornerRadius: 6))
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Copy wallet address")
      .help("Copy wallet address")
      .popover(isPresented: $showingAddresses, arrowEdge: .top) {
        WalletAddressPicker(accounts: wallet.addressAccounts)
      }
      Spacer(minLength: 4)
      Button(action: toggleLock) {
        Label(store.isUnlocked ? "Lock" : "Unlock",
          systemImage: store.isUnlocked ? "lock" : "lock.open")
          .font(AppTypography.caption).padding(.horizontal, 7).frame(height: 26)
          .background(TerminalStyle.field, in: RoundedRectangle(cornerRadius: 6))
          .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(TerminalStyle.border))
      }
      .buttonStyle(.plain)
      .accessibilityLabel(store.isUnlocked ? "Lock wallet" : "Unlock wallet")
      .accessibilityValue(store.isUnlocked ? "Unlocked" : "Locked")
      .help(store.isUnlocked ? "Lock wallet" : "Unlock wallet")
      .disabled(store.authorizing)
      Menu {
        Button("Show backup") { showBackup(wallet) }.disabled(store.authorizing)
      } label: {
        Image(systemName: "ellipsis").frame(width: 22, height: 26)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .accessibilityLabel("Wallet settings")
    }
  }

  private var balanceSummary: some View {
    VStack(alignment: .leading, spacing: 5) {
      if let network {
        if let balance {
          Text("\(DisplayFormat.compactBalance(balance)) \(network.symbol)")
            .font(AppTypography.titleBold)
            .help("\(balance) \(network.symbol)")
            .accessibilityLabel("\(balance) \(network.symbol)")
          Text("Available on \(network.name)").foregroundStyle(.secondary)
          if emptyBalance {
            Text("Add \(network.symbol) to this wallet to get started.")
              .font(AppTypography.caption).foregroundStyle(.secondary).padding(.top, 5)
          }
        } else if case .failure(let error) = homeBalance {
          Text(error.localizedDescription).font(AppTypography.caption).foregroundStyle(.secondary)
        } else {
          ProgressView("Reading \(network.name) balance…").controlSize(.small)
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func walletActionButton(_ title: String, icon: String, primary: Bool = false,
    action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: icon)
        .font(AppTypography.calloutMedium).lineLimit(1)
        .frame(maxWidth: .infinity).frame(height: 34)
    }
    .buttonStyle(primary ? TerminalControlStyle.primary : TerminalControlStyle(
      fill: TerminalStyle.field, border: TerminalStyle.border))
  }

  private func open(_ value: Screen) {
    showingAddresses = false
    error = nil
    if value == .send {
      sendFamily = network?.family ?? wallet?.addressAccounts.first?.family ?? .solana
      networkID = network?.id ?? ""
    }
    screen = value
  }

  private func goHome() {
    backup = nil
    error = nil
    screen = .home
  }

  private func toggleLock() {
    error = nil
    if store.isUnlocked { store.lock(); return }
    walletAction = Task {
      do { try await store.unlockSession() }
      catch is CancellationError { }
      catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
  }

  private var receive: some View {
    VStack(alignment: .leading, spacing: 13) {
      backHeader("Receive")
      if let wallet {
        WalletReceiveView(
          accounts: wallet.addressAccounts,
          preferredFamily: marketNetwork.hasPrefix("eip155:") ? .evm : .solana)
      }
    }
  }

  private var backupScreen: some View {
    VStack(alignment: .leading, spacing: 12) {
      backHeader("Wallet backup")
      if let backup {
        VStack(alignment: .leading, spacing: 8) {
          Text(backup.kind == .phrase ? "Recovery phrase" : "Private key")
            .font(AppTypography.caption).foregroundStyle(.secondary)
          Text(verbatim: backup.value).monospaced().textSelection(.enabled)
          if let phrase = backup.passphrase, !phrase.isEmpty {
            Divider()
            Text("BIP39 passphrase").font(AppTypography.caption).foregroundStyle(.secondary)
            Text(verbatim: phrase).monospaced().textSelection(.enabled)
          }
          if let index = backup.accountIndex, index > 0 {
            Text("Account index \(index)").font(AppTypography.caption).foregroundStyle(.secondary)
          }
        }
        .walletCard()
      }
      Button(action: goHome) {
        Label("Hide backup", systemImage: "eye.slash")
          .font(AppTypography.calloutMedium)
          .frame(maxWidth: .infinity).frame(height: 36)
      }.buttonStyle(TerminalControlStyle.primary)
    }
  }

  private func backHeader(_ title: String) -> some View {
    HStack {
      Button(action: goHome) {
        Image(systemName: "chevron.left").frame(width: 20, height: 22)
      }.buttonStyle(.borderless).accessibilityLabel("Back to wallet")
      Text(title).font(AppTypography.headline)
    }
  }

  private func showBackup(_ wallet: TradingWallet) {
    error = nil
    walletAction = Task {
      do {
        let value = try await store.revealBackup(for: wallet)
        try Task.checkCancellation()
        backup = value
        screen = .backup
      } catch is CancellationError { }
      catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
  }

}
