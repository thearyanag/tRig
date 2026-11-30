import SwiftUI

struct WalletSwapCard<Amount: View, Detail: View>: View {
  let title: String
  let token: Asset?
  let network: String
  let onSelectToken: () -> Void
  var onMax: (() -> Void)? = nil
  @ViewBuilder let amount: () -> Amount
  @ViewBuilder let detail: () -> Detail

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(AppTypography.calloutMedium).foregroundStyle(.secondary)
      HStack(spacing: 12) {
        amount()
          .font(AppTypography.font(size: 32, weight: .semibold))
          .monospacedDigit()
          .frame(maxWidth: .infinity, alignment: .leading)
        tokenSelector
      }
      HStack(spacing: 8) {
        detail().font(AppTypography.caption).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        if let onMax {
          Button("Max", action: onMax)
            .font(AppTypography.caption).padding(.horizontal, 2)
            .accessibilityLabel("Use maximum token balance")
        }
      }
      .frame(minHeight: 19)
    }
    .padding(14)
    .background(TerminalStyle.field, in: RoundedRectangle(cornerRadius: 12))
    .overlay {
      RoundedRectangle(cornerRadius: 12).strokeBorder(TerminalStyle.border)
        .allowsHitTesting(false)
    }
  }

  private var tokenSelector: some View {
    Button(action: onSelectToken) {
      HStack(spacing: 9) {
        if let token {
          WalletSwapTokenIcon(token: token)
        } else {
          Image(systemName: "circle.dashed")
            .font(.system(size: 26)).foregroundStyle(.secondary)
            .frame(width: 32, height: 32)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(token?.symbol ?? "Select token").font(AppTypography.calloutMedium)
          Text(token?.network ?? network).font(AppTypography.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, 9).padding(.vertical, 7)
      .frame(width: 142)
      .contentShape(Rectangle())
    }
    .buttonStyle(TerminalControlStyle(glass: .init(cornerRadius: 10)))
    .accessibilityLabel(title == "You pay" ? "Pay token and network" : "Receive token and network")
    .accessibilityValue(token.map { "\($0.symbol) on \($0.network)" } ?? "Select token")
  }
}

private struct WalletSwapTokenIcon: View {
  let token: Asset

  private var networkIcon: String? {
    switch token.chainID {
    case "solana": "solana-network.png"
    case "eip155:8453": "base-network.png"
    default: nil
    }
  }

  var body: some View {
    AssetIconView(asset: token, size: 31)
      .clipShape(Circle())
      .overlay(alignment: .bottomTrailing) {
        if let networkIcon,
          let url = Bundle.main.resourceURL?.appendingPathComponent("Onboarding/\(networkIcon)"),
          let image = NSImage(contentsOf: url)
        {
          Image(nsImage: image).resizable().scaledToFit()
            .frame(width: 13, height: 13)
            .clipShape(Circle())
            .background(TerminalStyle.field, in: Circle().inset(by: -1))
            .offset(x: 3, y: 2)
        }
      }
      .accessibilityHidden(true)
  }
}
