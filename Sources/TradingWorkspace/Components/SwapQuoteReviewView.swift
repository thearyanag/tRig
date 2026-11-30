import SwiftUI

struct SwapQuoteReviewView: View {
  let quote: SwapQuote
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      ConfirmationSheet(title: "Swap quote", subtitle: "Solana · Jupiter", icon: "arrow.left.arrow.right",
        dismissTitle: "Close", dismiss: { dismiss() }
      ) {
        ConfirmationDetails {
          HStack(alignment: .top, spacing: 14) {
            ConfirmationMetric("You pay", "\(quote.payAmount) \(quote.paySymbol)")
            ConfirmationMetric("Estimated receive", "\(quote.receiveAmount) \(quote.receiveSymbol)")
          }
        }
        ConfirmationDetails {
          ConfirmationRow("Minimum receive", "\(quote.minimumReceive) \(quote.receiveSymbol)")
          ConfirmationRow("Jupiter fee", quote.feeText)
          ConfirmationRow("Price impact", quote.impactText)
          ConfirmationRow("Venues", quote.routes.isEmpty ? quote.router : quote.routes.joined(separator: " · "))
        }
        ConfirmationNote(text: "Quote preview. Wallet-dependent costs are excluded.")
        if !quote.isFresh(at: context.date) {
          ConfirmationNote(text: "Quote expired. Refresh it in the ticket.", warning: true)
        }
      } actions: {}
    }
  }
}
