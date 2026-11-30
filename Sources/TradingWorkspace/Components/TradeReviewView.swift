import SwiftUI

struct TradeReviewView: View {
  let asset: Asset
  let preview: TradePreview
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ConfirmationSheet(title: "Preview \(preview.side.rawValue.lowercased()) · \(asset.symbol)",
      subtitle: "Sample trade", icon: "arrow.left.arrow.right", dismissTitle: "Close", dismiss: { dismiss() }
    ) {
      ConfirmationDetails {
        HStack(alignment: .top, spacing: 14) {
          ConfirmationMetric("You pay", amount(preview.payAmount, preview.paySymbol))
          ConfirmationMetric("Estimated receive", amount(preview.receiveAmount, preview.receiveSymbol))
        }
      }
      ConfirmationDetails {
        ConfirmationRow("Minimum receive", amount(preview.minimumReceive, preview.receiveSymbol))
        ConfirmationRow("Sample fee", amount(preview.feeUSDC, "USDC"))
        ConfirmationRow("Slippage", preview.slippage.rawValue)
      }
      ConfirmationNote(text: "Sample balances and fees. This preview excludes routing, network costs, and price impact.")
    } actions: {}
  }

  private func amount(_ value: Decimal, _ symbol: String) -> String {
    "\(DisplayFormat.number(value)) \(symbol)"
  }
}
