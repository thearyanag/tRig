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
      .disabled(preparing || !quote.matches(request) || !matchesFundingWallet || !quote.isFresh(at: .now))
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

  private var actionName: String {
    isApproval ? "Approve token" : isCrossChain ? "Confirm bridge" : "Confirm swap"
  }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { clock in
      ConfirmationSheet(
        title: activity != nil ? "Trade activity" : isApproval ? "Review token approval" : isCrossChain ? "Review bridge" : "Review swap",
        subtitle: quote.providerName,
        icon: isApproval ? "checkmark.shield" : isCrossChain ? "arrow.triangle.branch" : "arrow.left.arrow.right",
        dismissTitle: activity == nil ? "Cancel" : "Done", busy: busy, dismiss: { dismiss() }
      ) {
        if let activity {
          let status = store.trades.entries.first { $0.id == activity.id }?.status ?? activity.status
          ConfirmationDetails {
            ConfirmationRow("Status", status.label)
            ConfirmationAddress("Transaction ID", activity.transactionID)
          }
          if isApproval && status == .confirmed {
            ConfirmationNote(text: "Get a fresh trade quote to continue.")
          } else if status == .pending {
            ConfirmationNote(text: "Track confirmation in Wallet Activity.")
          }
        } else {
          ConfirmationDetails {
            HStack(alignment: .top, spacing: 14) {
              ConfirmationMetric(isApproval ? "Approval amount" : "You pay", "\(review.amount) \(quote.input.symbol)")
              if !isApproval {
                ConfirmationMetric("Estimated receive", "\(review.receive) \(quote.output.symbol)")
              }
            }
          }
          ConfirmationDetails {
            ConfirmationRow("Funding wallet", "\(wallet.label) · \(account.shortAddress)")
            ConfirmationRow(isCrossChain && !isApproval ? "Networks" : "Network",
              isCrossChain && !isApproval
              ? "\(PortfolioFormat.chainName(quote.input.chain)) → \(PortfolioFormat.chainName(quote.output.chain))"
              : PortfolioFormat.chainName(quote.input.chain))
            if let balance = review.balance {
              ConfirmationRow("Available", "\(balance) \(quote.input.symbol)")
            }
            if !isApproval {
              ConfirmationRow("Minimum receive", "\(review.minimumReceive) \(quote.output.symbol)")
            }
            ConfirmationRow("Estimated origin gas", "\(review.fee) \(review.feeSymbol)")
            if isApproval, let spender = review.approvalSpender {
              Divider()
              ConfirmationAddress("Spender", spender)
            } else if !isApproval {
              Divider()
              ConfirmationAddress("Destination address", review.recipient)
            }
          }
          if isApproval {
            ConfirmationNote(text: "Review the trade again after this approval confirms.")
          } else if quote.minimumReceive != review.minimumReceive {
            ConfirmationNote(text: "The executable quote updated since the preview.")
          }
          if clock.date >= review.expiry {
            ConfirmationNote(text: "This review expired. Get a fresh quote.", warning: true)
          }
        }
        if let error { ConfirmationNote(text: error, warning: true) }
      } actions: {
        if activity == nil {
          ConfirmationButton(title: busy ? "Working…" : !store.isUnlocked ? "Unlock wallet" : actionName,
            action: unlockOrSubmit)
            .disabled(busy || store.submitting || clock.date >= review.expiry)
        }
      }
    }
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
        activity = try await store.executeMarketTrade(plan, quote: quote, wallet: wallet, account: account)
      } catch { self.error = error.localizedDescription }
    }
  }
}
