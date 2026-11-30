import SwiftUI

struct JupiterSwapReviewView: View {
  let quote: SwapQuote
  let wallet: TradingWallet
  let account: WalletAccount

  @Environment(WalletStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var plan: JupiterSwapPlan?
  @State private var receipt: WalletTradeActivity?
  @State private var error: String?
  @State private var busy = false
  @State private var reviewID = UUID()

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      ConfirmationSheet(title: receipt == nil ? "Review swap" : "Swap activity",
        subtitle: "Solana · Jupiter", icon: "arrow.left.arrow.right",
        dismissTitle: receipt == nil ? "Cancel" : "Done", busy: store.submitting,
        dismiss: { dismiss() }
      ) {
        if let receipt {
          receiptDetails(store.trades.entries.first { $0.id == receipt.id } ?? receipt)
        } else if let plan {
          ConfirmationDetails {
            HStack(alignment: .top, spacing: 14) {
              ConfirmationMetric("You pay", "\(quote.payAmount) \(quote.paySymbol)")
              ConfirmationMetric("Estimated receive",
                "\(units(plan.outAmount, quote.outputDecimals)) \(quote.receiveSymbol)")
            }
          }
          ConfirmationDetails {
            ConfirmationRow("Funding wallet", "\(wallet.label) · \(account.shortAddress)")
            ConfirmationRow("Minimum receive",
              "\(units(plan.terms.minimumOut, quote.outputDecimals)) \(quote.receiveSymbol)")
            ConfirmationRow("Jupiter fee", "\(DisplayFormat.number(Decimal(plan.feeBps) / 100, decimals: 2))%")
            ConfirmationRow("Quoted network cost", "\(units(plan.terms.maxNetworkCost, 9)) SOL")
          }
          if plan.expiry <= context.date {
            ConfirmationNote(text: "Swap review expired. Refresh for current terms.", warning: true)
          }
        } else {
          ConfirmationDetails {
            ConfirmationRow("Funding wallet", "\(wallet.label) · \(account.shortAddress)")
            if busy {
              HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Preparing Jupiter’s transaction…").foregroundStyle(.secondary)
              }
            }
          }
        }
        if let error { ConfirmationNote(text: error, warning: true) }
      } actions: {
        if receipt == nil {
          if let plan, plan.expiry > context.date {
            ConfirmationButton(title: store.isUnlocked ? "Confirm swap" : "Unlock wallet") {
              if store.isUnlocked { confirm(plan) }
              else { unlock() }
            }.disabled(busy || store.submitting)
          } else if !busy {
            ConfirmationButton(title: "Refresh review") { reviewID = UUID() }
          }
        }
      }
    }
    .task(id: reviewID) { await prepare() }
  }

  private func units(_ value: String, _ decimals: Int) -> String {
    JupiterSwapPlan.units(value, decimals: decimals)
  }

  private func receiptDetails(_ receipt: WalletTradeActivity) -> some View {
    ConfirmationDetails {
      ConfirmationRow("Status", receipt.status.label)
      ConfirmationAddress("Transaction ID", receipt.transactionID)
      if receipt.status == .pending {
        ConfirmationNote(text: "Track confirmation in Wallet Activity before trying again.")
      }
    }
  }

  private func prepare() async {
    busy = true
    error = nil
    plan = nil
    defer { busy = false }
    do { plan = try await JupiterSwapClient().prepare(quote: quote, account: account) }
    catch is CancellationError {}
    catch { self.error = error.localizedDescription }
  }

  private func unlock() {
    busy = true
    error = nil
    Task {
      defer { busy = false }
      do { try await store.unlock() }
      catch is CancellationError {}
      catch { self.error = error.localizedDescription }
    }
  }

  private func confirm(_ plan: JupiterSwapPlan) {
    busy = true
    error = nil
    Task {
      defer { busy = false }
      do {
        receipt = try await store.performTradeStep(
          operation: .jupiterSwap, plan: plan.signingPayload, wallet: wallet, account: account,
          activity: WalletTradeDetails(
            provider: .jupiter, title: "\(quote.paySymbol) → \(quote.receiveSymbol)", chain: "solana",
            requestID: plan.requestId, expiresAt: plan.expiry,
            lastValidBlockHeight: plan.lastValidBlockHeight)
        ) { signed in
          try await JupiterSwapClient().submit(signed, for: plan)
        }
      } catch is CancellationError {}
      catch { self.error = error.localizedDescription }
    }
  }
}
