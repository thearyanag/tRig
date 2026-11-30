import SwiftUI

/// First connection actions, before portfolio data and table controls are useful.
struct PortfolioSetupView: View {
  let connectAccount: () -> Void
  let addWallet: () -> Void

  var body: some View {
    GeometryReader { geometry in
      let roomy = geometry.size.width >= 1000 && geometry.size.height >= 700
      VStack(spacing: 0) {
        Spacer(minLength: 32)
        VStack(spacing: 0) {
          Image(systemName: "wallet.bifold")
            .font(.system(size: roomy ? 50 : 38, weight: .light))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            .padding(.bottom, 24)

          Text("Your portfolio starts here")
            .font(AppTypography.font(size: roomy ? 40 : 28, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, 14)

          Text(
            "Connect Pumpfun or Fomo, or add a tRig wallet\nto see your balances and holdings in one place."
          )
          .font(AppTypography.font(size: roomy ? 22 : 15))
          .foregroundStyle(.secondary)
          .lineSpacing(5)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.bottom, roomy ? 42 : 30)

          ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { actions(roomy: roomy) }
            VStack(spacing: 12) { actions(roomy: roomy) }
          }
          .padding(.bottom, 18)

          Text("Choose an account in Settings → Connections")
            .font(AppTypography.font(size: roomy ? 18 : 12))
            .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: roomy ? 720 : 560)
        .padding(.horizontal, 32)
        .padding(.bottom, roomy ? 120 : 0)
        Spacer(minLength: roomy ? 120 : 64)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  @ViewBuilder
  private func actions(roomy: Bool) -> some View {
    Button(action: connectAccount) {
      Text("Connect an account")
        .font(AppTypography.font(size: roomy ? 20 : 14, weight: .semibold))
        .padding(.horizontal, roomy ? 40 : 22)
        .frame(height: roomy ? 50 : 40)
    }
    .buttonStyle(.borderedProminent)
    .tint(TerminalStyle.accent)
    .help("Open account connections in Settings")

    Button(action: addWallet) {
      Text("Add a wallet")
        .font(AppTypography.font(size: roomy ? 20 : 14, weight: .medium))
        .padding(.horizontal, roomy ? 38 : 20)
        .frame(height: roomy ? 50 : 40)
    }
    .buttonStyle(.bordered)
    .help("Create a tRig wallet or import an existing wallet")
  }
}
