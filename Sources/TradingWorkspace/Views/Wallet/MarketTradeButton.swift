import SwiftUI

struct MarketTradeButton: View {
  let request: ExecutionQuoteRequest
  let wallet: TradingWallet
  let account: WalletAccount
  let quote: ExecutionQuote

  @Environment(WalletStore.self) private var store
  @State private var plan: MarketTradePlan?
  @State private var preparing = false
  @State private var error: String?

  private var matchesFundingWallet: Bool {
    guard let sender = request.context.sender else { return false }
    return account.family == .evm ? sender.caseInsensitiveCompare(account.address) == .orderedSame
      : sender == account.address
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Button {
        preparing = true
        error = nil
        Task {
          defer { preparing = false }
          do { plan = try await MarketTradeClient().prepare(request, quote: quote) }
          catch { self.error = error.localizedDescription }
        }
      } label: {
        Text(preparing ? "Preparing…" : "Review trade")
          .font(AppTypography.bodySemibold)
          .frame(maxWidth: .infinity, minHeight: 36)
      }
      .buttonStyle(TerminalControlStyle.primary)
      .disabled(preparing || !quote.isFresh(at: .now) || !quote.matches(request) || !matchesFundingWallet)
      if let error {
        Text(error).font(AppTypography.caption).foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .sheet(item: $plan) { plan in
      MarketTradeReview(plan: plan, wallet: wallet, account: account, quote: quote)
        .environment(store)
    }
  }
}

private struct MarketTradeReview: View {
  let plan: MarketTradePlan
  let wallet: TradingWallet
  let account: WalletAccount
  let quote: ExecutionQuote

  @Environment(WalletStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var busy = false
  @State private var error: String?
  @State private var activity: WalletTradeActivity?

  private var review: MarketTradePlan.Review { plan.review }
  private var isApproval: Bool { review.approve }
  private var isCrossChain: Bool { quote.input.chain != quote.output.chain }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { clock in
      VStack(alignment: .leading, spacing: 14) {
        Text(isApproval ? "Review token approval" : isCrossChain ? "Review bridge" : "Review swap")
          .font(AppTypography.title2Semibold)
        if let activity {
          let status = store.trades.entries.first { $0.id == activity.id }?.status ?? activity.status
          LabeledContent("Status", value: status.label)
          if isApproval && status == .confirmed {
            Text("Get a fresh trade quote to continue.")
          } else if status == .pending {
            Text("Track confirmation in Wallet → Activity.")
          }
          Text(verbatim: activity.transactionID)
            .font(AppTypography.caption).monospaced().textSelection(.enabled)
        } else {
          LabeledContent("Funding wallet", value: "\(wallet.label) · \(account.shortAddress)")
          LabeledContent("Route", value: quote.providerName)
          if isCrossChain && !isApproval {
            LabeledContent("Networks", value:
              "\(PortfolioFormat.chainName(quote.input.chain)) → \(PortfolioFormat.chainName(quote.output.chain))")
          } else {
            LabeledContent("Network", value: PortfolioFormat.chainName(quote.input.chain))
          }
          if let balance = review.balance {
            LabeledContent("Available", value: "\(balance) \(quote.input.symbol)")
          }
          LabeledContent(isApproval ? "Trade amount" : "You pay",
            value: "\(review.amount) \(quote.input.symbol)")
          if isApproval {
            if let spender = review.approvalSpender {
              Text("Spender").foregroundStyle(.secondary)
              Text(verbatim: spender).font(AppTypography.caption).monospaced()
                .textSelection(.enabled)
            }
            Text("The provider supplied this approval. Review the trade after it confirms.")
              .font(AppTypography.caption).foregroundStyle(.secondary)
          } else {
            LabeledContent("Estimated receive", value: "\(review.receive) \(quote.output.symbol)")
            LabeledContent("Quoted minimum receive", value: "\(review.minimumReceive) \(quote.output.symbol)")
            if quote.minimumReceive != review.minimumReceive {
              Text("The executable quote updated since the preview.")
                .font(AppTypography.caption).foregroundStyle(.secondary)
            }
            Text("Destination address").foregroundStyle(.secondary)
            Text(verbatim: review.recipient)
              .font(AppTypography.caption).monospaced().textSelection(.enabled)
          }
          LabeledContent("Estimated origin gas", value: "\(review.fee) \(review.feeSymbol)")
          if clock.date >= review.expiry {
            Text("This review expired. Get a fresh quote.").foregroundStyle(.orange)
          }
        }
        if let error { Text(error).foregroundStyle(.orange) }
        HStack {
          Spacer()
          Button(activity == nil ? "Cancel" : "Done") { dismiss() }
            .keyboardShortcut(.cancelAction).disabled(busy)
          if activity == nil {
            Button {
              unlockOrSubmit()
            } label: {
              Text(busy ? "Working…" : !store.isUnlocked ? "Unlock wallet" :
                isApproval ? "Approve token" : isCrossChain ? "Confirm bridge" : "Confirm swap")
                .settingsActionLabel()
            }
            .buttonStyle(TerminalControlStyle.primary)
            .disabled(busy || store.submitting || clock.date >= review.expiry)
          }
        }
      }
      .font(AppTypography.callout)
      .padding(20).frame(width: 460)
    }
    .interactiveDismissDisabled(busy)
  }

  private func unlockOrSubmit() {
    busy = true
    error = nil
    Task {
      defer { busy = false }
      do {
        if !store.isUnlocked {
          try await store.unlock()
          return
        }
        let title = isApproval ? "Approve \(review.amount) \(quote.input.symbol)" :
          "\(isCrossChain ? "Bridge" : "Swap") \(quote.input.symbol) to \(quote.output.symbol)"
        let approvalPrefix = "\(account.identityAddress):\(quote.input.address.lowercased()):"
        if isApproval, store.trades.entries.contains(where: {
          [.relayApproval, .lifiApproval].contains($0.details.provider) && $0.details.chain == quote.input.chain
            && $0.details.requestID.hasPrefix(approvalPrefix) && $0.status == .pending
        }) {
          throw WalletFailure("An approval for this token is pending. Check Activity before trying again.")
        }
        activity = try await store.performTradeStep(
          operation: review.operation, plan: plan.signing, wallet: wallet, account: account,
          activity: WalletTradeDetails(
            provider: review.activityProvider, title: title, chain: quote.input.chain,
            requestID: review.requestId, expiresAt: review.expiry,
            lastValidBlockHeight: review.lastValidBlockHeight, destinationChain: quote.output.chain)
        ) { signed in
          try await MarketTradeClient().submit(signed, plan: plan)
        }
      } catch { self.error = error.localizedDescription }
    }
  }
}
