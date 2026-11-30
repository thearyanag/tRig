import AppKit
import SwiftUI

struct AssetIconView: View {
  let asset: Asset
  var size: CGFloat = 44

  private var bundledIcon: String? {
    switch asset.id {
    case Asset.backpack.id: "Icons/backpack.png"
    case Asset.solana.id, "11111111111111111111111111111111": "Icons/solana.jpg"
    case SwapQuoteInput.usdc: "Icons/usdc.png"
    case "0x0000000000000000000000000000000000000000" where asset.symbol == "ETH":
      "Onboarding/weth.png"
    default: nil
    }
  }

  var body: some View {
    Group {
      if let bundledIcon,
        let url = Bundle.main.resourceURL?.appendingPathComponent(bundledIcon),
        let image = NSImage(contentsOf: url)
      {
        Image(nsImage: image).resizable().scaledToFit()
      } else if let address = asset.imageURL, let url = URL(string: address), url.scheme == "https"
      {
        AsyncImage(url: url) { image in
          image.resizable().scaledToFit()
        } placeholder: {
          fallback
        }
      } else {
        fallback
      }
    }
    .frame(width: size, height: size)
    .background(TerminalStyle.field, in: RoundedRectangle(cornerRadius: 6))
    .clipShape(RoundedRectangle(cornerRadius: 6))
    .accessibilityLabel("\(asset.name) token icon")
  }

  private var fallback: some View {
    Text(String(asset.symbol.prefix(2)))
      .font(AppTypography.font(size: size * 0.32, weight: .semibold))
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
