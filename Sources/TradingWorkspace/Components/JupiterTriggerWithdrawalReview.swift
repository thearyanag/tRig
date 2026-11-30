import SwiftUI

struct JupiterTriggerWithdrawal: Identifiable {
  let order: JupiterTriggerOrder
  let plan: JupiterTriggerWithdrawalPlan
  let wallet: TradingWallet
  let account: WalletAccount

  var id: String { plan.planId }
  var requestID: String { Self.requestPrefix(for: order) + plan.planId }

  private static func requestPrefix(for order: JupiterTriggerOrder) -> String {
    "withdraw:\(order.id):"
  }

  static func pending(order: JupiterTriggerOrder, account: WalletAccount, entries: [WalletTradeActivity]) -> Bool {
    entries.contains {
      $0.address == account.address && $0.details.provider == .jupiterTrigger
        && $0.details.requestID.hasPrefix(requestPrefix(for: order)) && $0.status == .pending
    }
  }
}

struct JupiterTriggerWithdrawalReview: View {
  let withdrawal: JupiterTriggerWithdrawal
  let walletStore: WalletStore

  @Environment(\.dismiss) private var dismiss
  @State private var submitted: WalletTradeActivity?
  @State private var submitting = false
  @State private var error: String?

  private var plan: JupiterTriggerWithdrawalPlan { withdrawal.plan }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { clock in
      ConfirmationSheet(title: submitted == nil ? "Withdraw from Jupiter" : "Withdrawal activity",
        subtitle: "Solana · Jupiter Trigger", icon: "arrow.down.to.line",
        dismissTitle: submitted == nil ? "Cancel" : "Done", busy: submitting, dismiss: { dismiss() }
      ) {
        if let submitted {
          let latest = walletStore.trades.entries.first { $0.id == submitted.id } ?? submitted
          ConfirmationDetails {
            ConfirmationRow("Status", latest.status.label)
            ConfirmationAddress("Transaction ID", submitted.transactionID)
          }
          if latest.status == .pending {
            ConfirmationNote(text: "Check Wallet Activity for confirmation before trying again.")
          }
        } else {
          withdrawalDetails
          if clock.date >= plan.signingPlan.expiry {
            ConfirmationNote(text: "Review expired. Reopen the withdrawal from Orders.", warning: true)
          }
        }
        if let error { ConfirmationNote(text: error, warning: true) }
      } actions: {
        if submitted == nil {
          ConfirmationButton(title: submitting ? "Submitting…" : "Confirm withdrawal", action: confirm)
            .disabled(submitting || walletStore.submitting || clock.date >= plan.signingPlan.expiry)
        }
      }
    }
  }

  private var withdrawalDetails: some View {
    Group {
      ConfirmationDetails {
        ConfirmationMetric("Amount to withdraw", JupiterTriggerOrder.formattedAmount(
          plan.signingPlan.amount, mint: plan.signingPlan.mint, decimals: plan.mintDecimals))
      }
      ConfirmationDetails {
        ConfirmationRow("Return to", withdrawal.wallet.label)
        ConfirmationRow("Network fee", "\(JupiterSwapPlan.units(plan.feeLamports, decimals: 9)) SOL")
        if plan.rentLamports != "0" {
          ConfirmationRow("Token account rent", "\(JupiterSwapPlan.units(plan.rentLamports, decimals: 9)) SOL")
        }
        Divider()
        ConfirmationAddress("Wallet address", withdrawal.account.address)
        ConfirmationAddress("Vault address", plan.signingPlan.vault)
        ConfirmationAddress("Token mint", plan.signingPlan.mint)
      }
    }
  }

  private func confirm() {
    guard !submitting, plan.signingPlan.expiry > .now else { return }
    submitting = true
    error = nil
    Task {
      defer { submitting = false }
      do {
        try await walletStore.unlock()
        submitted = try await walletStore.performTradeStep(
          operation: .jupiterTriggerTransfer, plan: plan.signingPlan, wallet: withdrawal.wallet,
          account: withdrawal.account, activity: WalletTradeDetails(
            provider: .jupiterTrigger, title: "Withdraw from Jupiter", chain: "solana",
            requestID: withdrawal.requestID, expiresAt: plan.signingPlan.expiry,
            lastValidBlockHeight: plan.lastValidBlockHeight)
        ) { signed in
          try await JupiterTriggerManagementClient().submit(signed, order: withdrawal.order, review: plan)
        }
      } catch is CancellationError {
      } catch {
        self.error = error.localizedDescription
      }
    }
  }
}
