import SwiftUI

struct WalletBridgeProgressView: View {
  let trade: WalletTradeActivity
  var originName: String? = nil
  var destinationName: String? = nil

  private var progress: WalletBridgeProgress? { trade.progress }
  private var origin: String { originName ?? PortfolioFormat.chainName(trade.details.chain) }
  private var destination: String {
    destinationName ?? trade.details.destinationChain.map(PortfolioFormat.chainName) ?? "destination"
  }
  private var originConfirmed: Bool {
    progress != nil || [.confirmed, .refunded, .partial].contains(trade.status)
  }
  private var heading: String {
    switch trade.status {
    case .pending:
      switch progress?.stage {
      case .destinationSubmitted: "Confirming on \(destination)"
      case .fillDelayed: "Bridge delayed"
      case .originConfirmed, .bridging: "Bridging via \(trade.details.provider.displayName)"
      default: "Confirming on \(origin)"
      }
    case .confirmed: "Received on \(destination)"
    case .refunded: "Refunded on \(origin)"
    case .partial: "Partially completed"
    case .expired: "Origin transaction expired"
    case .failed: progress?.stage == .needsAttention ? "Refund needs attention" : "Bridge failed"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(heading).font(AppTypography.calloutMedium).foregroundStyle(trade.status.tint)
      step(originConfirmed ? "Sent on \(origin)" : "Origin · \(origin)",
        done: originConfirmed, active: trade.status == .pending && !originConfirmed,
        url: progress?.originURL)
      step(trade.status == .refunded ? "Bridge couldn’t complete" : "Bridge via \(trade.details.provider.displayName)",
        done: trade.status == .confirmed || progress?.stage == .destinationSubmitted,
        active: trade.status == .pending && originConfirmed && progress?.stage != .destinationSubmitted)
      step(trade.status == .refunded ? "Refund · \(origin)" : "Destination · \(destination)",
        done: trade.status == .confirmed || trade.status == .refunded,
        active: progress?.stage == .destinationSubmitted, url: progress?.outgoingURL)
      if progress?.stage == .fillDelayed {
        Text("The fill failed. Waiting for Relay to retry or issue a refund.")
          .font(AppTypography.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else if progress?.stage == .needsAttention {
        Text("Relay reported that an automatic refund can’t complete.")
          .font(AppTypography.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func step(_ title: String, done: Bool, active: Bool, url: URL? = nil) -> some View {
    HStack(spacing: 8) {
      Image(systemName: done ? "checkmark.circle.fill" : active ? "circle.dotted.circle" : "circle")
        .foregroundStyle(done ? TerminalStyle.buy : active ? .orange : .secondary)
        .frame(width: 15)
        .accessibilityHidden(true)
      Text(title).foregroundStyle(done || active ? .primary : .secondary)
      Spacer(minLength: 0)
      if let url, url.scheme == "https" {
        Link("View transaction", destination: url)
          .accessibilityLabel("View transaction for \(title)")
      }
    }
    .font(AppTypography.caption)
  }
}
