import SwiftUI

struct JupiterTriggerOrderAction: View {
  let asset: Asset
  let request: ExecutionQuoteRequest
  let walletStore: WalletStore
  let wallet: TradingWallet
  let account: WalletAccount
  let title: String

  @State private var reviewing = false

  private var intent: JupiterPriceOrderIntent? {
    JupiterPriceOrderIntent(asset: asset, request: request, account: account)
  }

  var body: some View {
    Button { reviewing = true } label: {
      Text("Review \(title)").font(AppTypography.calloutMedium)
        .frame(maxWidth: .infinity).frame(height: 35)
    }
    .buttonStyle(TerminalControlStyle.primary)
    .disabled(intent == nil || walletStore.submitting)
    .sheet(isPresented: $reviewing) {
      if let intent {
        JupiterTriggerDepositConfirmation(
          intent: intent, title: title,
          spendSymbol: request.side == "buy" ? asset.settlement?.symbol ?? "Quote token" : asset.symbol,
          triggerSymbol: asset.symbol, walletStore: walletStore, wallet: wallet, account: account)
      }
    }
    .onChange(of: intent) { _, _ in reviewing = false }
  }
}

private struct JupiterTriggerDepositConfirmation: View {
  @Environment(\.dismiss) private var dismiss
  let intent: JupiterPriceOrderIntent
  let title: String
  let spendSymbol: String
  let triggerSymbol: String
  let walletStore: WalletStore
  let wallet: TradingWallet
  let account: WalletAccount

  @State private var session: JupiterTriggerSessionStatus?
  @State private var review: JupiterTriggerDepositReview?
  @State private var activity: WalletTradeActivity?
  @State private var orderID: String?
  @State private var working = false
  @State private var error: String?

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { clock in
      ConfirmationSheet(title: activity == nil ? "Review \(title)" : "Jupiter order activity",
        subtitle: "Solana · Jupiter Trigger", icon: "scope",
        dismissTitle: activity == nil ? "Cancel" : "Done", busy: working, dismiss: { dismiss() }
      ) {
        if let activity {
          receipt(activity)
        } else {
          terms
          if let review, review.expiry <= clock.date {
            ConfirmationNote(text: "The deposit review expired. Refresh to continue.", warning: true)
          }
        }
        if let error { ConfirmationNote(text: error, warning: true) }
      } actions: {
        actions(now: clock.date)
      }
    }
    .task { await loadReview() }
    .onChange(of: walletStore.isUnlocked && !walletStore.submitting) { _, canSignIn in
      if canSignIn, session?.authenticated == false { resumeReview() }
    }
  }

  private var terms: some View {
    Group {
      ConfirmationDetails {
        HStack(alignment: .top, spacing: 14) {
          ConfirmationMetric("Vault deposit",
            "\(JupiterSwapPlan.units(intent.inputAmount, decimals: intent.inputDecimals)) \(spendSymbol)")
          ConfirmationMetric("Trigger",
            "\(triggerSymbol) \(intent.triggerCondition.rawValue) $\(intent.triggerPriceUsd)")
        }
      }
      ConfirmationDetails {
        ConfirmationRow("Funding wallet", "\(wallet.label) · \(account.shortAddress)")
        ConfirmationRow("Slippage", "\(DisplayFormat.number(Decimal(intent.slippageBps) / 100, decimals: 2))%")
        if let review {
          ConfirmationRow("Network fee", review.feeLamports == "0"
            ? "—" : "\(JupiterSwapPlan.units(review.feeLamports, decimals: 9)) SOL")
          if review.rentLamports != "0" {
            ConfirmationRow("Account rent", "\(JupiterSwapPlan.units(review.rentLamports, decimals: 9)) SOL")
          }
          ConfirmationRow("Order expires", review.orderExpiry.formatted(date: .abbreviated, time: .shortened))
          Divider()
          ConfirmationAddress("Vault address", review.signingPlan.vault)
        }
      }
      ConfirmationNote(text: "Jupiter holds this deposit in your vault. You can withdraw unused funds from Orders after cancellation or expiry.")
    }
  }

  private func receipt(_ entry: WalletTradeActivity) -> some View {
    let status = walletStore.trades.entries.first { $0.id == entry.id }?.status ?? entry.status
    return Group {
      ConfirmationDetails {
        ConfirmationRow("Deposit status", status.label)
        if let orderID { ConfirmationAddress("Order ID", orderID) }
        ConfirmationAddress("Transaction ID", entry.transactionID)
      }
      ConfirmationNote(text: "Check Orders for the current order status.")
    }
  }

  @ViewBuilder private func actions(now: Date) -> some View {
    if working {
      ProgressView().controlSize(.small).accessibilityLabel("Preparing order")
    } else if activity == nil {
      if session == nil {
        ConfirmationButton(title: "Retry") { Task { await loadReview() } }
      } else if session?.authenticated == false {
        ConfirmationButton(title: walletStore.isUnlocked ? "Retry" : "Unlock wallet") {
          Task { await loadReview(unlockIfNeeded: true) }
        }.disabled(walletStore.submitting)
      } else if let review, review.expiry > now {
        ConfirmationButton(title: walletStore.isUnlocked ? "Deposit and place order" : "Unlock wallet") {
          Task { await confirm(review) }
        }.disabled(walletStore.submitting)
      } else {
        ConfirmationButton(title: "Refresh review") { Task { await loadReview() } }
      }
    }
  }

  private func resumeReview() {
    guard !working, activity == nil else { return }
    Task { await loadReview() }
  }

  private func loadReview(unlockIfNeeded: Bool = false) async {
    guard !working else { return }
    working = true
    error = nil
    review = nil
    defer { working = false }
    do {
      let current = try await JupiterTriggerSession().authenticate(
        walletStore: walletStore, wallet: wallet, account: account, unlockIfNeeded: unlockIfNeeded)
      try Task.checkCancellation()
      session = current
      if session?.authenticated == true {
        review = try await JupiterTriggerOrderClient().prepare(intent)
      }
    } catch is CancellationError {
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func confirm(_ review: JupiterTriggerDepositReview) async {
    guard !working, review.matches(intent) else { return }
    working = true
    error = nil
    defer { working = false }
    do {
      if !walletStore.isUnlocked {
        try await walletStore.unlock()
        return
      }
      activity = try await walletStore.performTradeStep(
        operation: .jupiterTriggerTransfer, plan: review.signingPlan, wallet: wallet, account: account,
        activity: WalletTradeDetails(
          provider: .jupiterTrigger, title: "Vault deposit · \(title)", chain: "solana",
          requestID: review.planId, expiresAt: review.expiry,
          lastValidBlockHeight: review.lastValidBlockHeight)
      ) { signed in
        let receipt = try await JupiterTriggerOrderClient().submit(signed, review: review)
        orderID = receipt.orderId
        return receipt.confirmed ? .confirmed : .pending
      }
    } catch is CancellationError {
    } catch {
      self.error = error.localizedDescription
    }
  }
}
