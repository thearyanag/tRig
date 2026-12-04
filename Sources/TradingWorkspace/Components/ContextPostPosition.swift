import SwiftUI

struct ContextPostPosition {
  enum Tone {
    case neutral, gain, loss

    init(_ amount: Decimal) {
      self = amount < 0 ? .loss : amount > 0 ? .gain : .neutral
    }

    var color: Color {
      switch self {
      case .neutral: .secondary
      case .gain: TerminalStyle.buy
      case .loss: TerminalStyle.sell
      }
    }

    var sign: String {
      switch self {
      case .neutral: ""
      case .gain: "+"
      case .loss: "−"
      }
    }
  }

  struct Detail {
    let label: String
    let value: String
    var tone: Tone? = nil
  }

  let value: String?
  let unit: String?
  let change: String?
  let tone: Tone
  let details: [Detail]

  init(pump position: PumpCalloutPosition, asset: Asset? = nil) {
    let pnl = position.pnlUsd.flatMap(Self.finite)
    tone = pnl.map(Tone.init) ?? .neutral
    let suppliedValue = position.valueUsd.flatMap(Self.finite)
    let cost = position.costBasisUsd.flatMap(Self.finite)
    let realized = position.realizedPnlUsd.flatMap(Self.finite)
    // Net P&L includes realized P&L. Undo it to recover the value of the open position
    // from the same provider snapshot when its valueUsd field is absent.
    let derivedValue: Decimal?
    if let cost, let pnl, let realized { derivedValue = cost + pnl - realized }
    else { derivedValue = nil }
    let amount = suppliedValue ?? derivedValue
    value = position.valueHidden == true ? nil : amount.flatMap { $0 >= 0 ? Self.currency($0) : nil }
    unit = "position"
    let percent = position.pnlPercentage.flatMap(Self.finite)
    let parts = [pnl.map(Self.signedCurrency), percent.map { "(\(Self.signedPercent($0)))" }].compactMap { $0 }
    change = parts.isEmpty ? nil : parts.joined(separator: " ")
    let bought = position.amountBought.flatMap(Self.finite)
    let basis = position.costBasisAmount.flatMap(Self.finite)
    let entry: Decimal?
    if let cost, let basis, cost > 0, basis > 0 { entry = cost / basis }
    else { entry = nil }
    let supply: Decimal?
    if let price = asset?.priceUsd, let fdv = asset?.fdvUsd,
      price.isFinite, price > 0, fdv.isFinite, fdv > 0 { supply = Decimal(fdv) / Decimal(price) }
    else { supply = nil }
    let averageEntry = entry.map { entry in
      if let supply { return Detail(label: "Avg. entry MC", value: DisplayFormat.compactCurrency(entry * supply)) }
      return Detail(label: "Avg. entry", value: "$" + DisplayFormat.number(entry, decimals: 8))
    }
    let remaining: Detail?
    if position.hasTransfers != true, let bought, bought > 0, let basis, basis >= 0 {
      let fraction = min(1, basis / bought)
      remaining = Detail(label: "Remaining", value: Self.number(fraction * 100, decimals: 1) + "%")
    } else { remaining = nil }
    details = [
      position.amountBoughtUsd.flatMap(Self.finite).flatMap { $0 > 0 ? Detail(label: "Spent", value: Self.currency($0)) : nil },
      averageEntry, remaining
    ].compactMap { $0 }
  }

  private static func finite(_ value: Double) -> Decimal? {
    value.isFinite ? Decimal(value) : nil
  }

  init(fomo position: FomoThesisPosition, symbol: String) {
    value = position.closed ? "Closed" : position.value.flatMap { $0 >= 0 ? Self.currency($0) : nil }
    unit = position.closed ? nil : "position"
    let percent = position.closed ? position.realizedPercent : position.unrealizedPercent
    let cash = position.closed ? position.realized : position.unrealized
    tone = (position.closed ? cash ?? percent : percent ?? cash).map(Tone.init) ?? .neutral
    let part: String?
    if position.closed, let cash {
      part = [Self.signedCurrency(cash), percent.map { "(\(Self.signedPercent($0)))" }]
        .compactMap { $0 }.joined(separator: " ")
    } else {
      part = percent.map(Self.signedPercent) ?? cash.map(Self.signedCurrency)
    }
    change = part.map { position.closed ? "\($0) realized" : "\($0) unrealized" }
    details = [
      position.holding.flatMap { amount in
        amount >= 0 ? Detail(label: "Holding", value: "\(Self.number(amount, decimals: 4)) \(symbol)") : nil
      },
      position.unrealized.map { Detail(label: "Unrealized P&L", value: Self.signedCurrency($0), tone: Tone($0)) },
      position.realized.map { Detail(label: "Realized P&L", value: Self.signedCurrency($0), tone: Tone($0)) }
    ].compactMap { $0 }
  }

  private static func signedCurrency(_ amount: Decimal) -> String {
    Tone(amount).sign + currency(abs(amount))
  }

  private static func currency(_ amount: Decimal) -> String {
    "$" + number(amount, decimals: 2)
  }

  private static func number(_ amount: Decimal, decimals: Int) -> String {
    amount.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(0...decimals)))
  }

  private static func signedPercent(_ percent: Decimal) -> String {
    Tone(percent).sign + DisplayFormat.number(abs(percent), decimals: 2) + "%"
  }
}

struct ContextPositionDisclosure: View {
  let position: ContextPostPosition
  @State private var expanded = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if position.value != nil || position.change != nil {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: 12) { metrics }
            .fixedSize(horizontal: true, vertical: false)
          VStack(alignment: .leading, spacing: 3) { metrics }
        }
        .font(AppTypography.callout)
        .monospacedDigit()
      }
      if !position.details.isEmpty {
        Button {
          expanded.toggle()
        } label: {
          HStack(spacing: 6) {
            Text("Position details")
            Image(systemName: expanded ? "chevron.up" : "chevron.down")
              .font(.system(size: 9, weight: .medium))
              .accessibilityHidden(true)
          }
          .font(AppTypography.caption)
          .foregroundStyle(.secondary)
          .padding(.vertical, 2)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Position details")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        if expanded { details }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private var metrics: some View {
    if let value = position.value {
      HStack(spacing: 4) {
        Text(verbatim: value)
        if let unit = position.unit { Text(unit).foregroundStyle(.secondary) }
      }
    }
    if let change = position.change {
      Text(verbatim: change).foregroundStyle(position.tone.color)
    }
  }

  private var details: some View {
    VStack(spacing: 0) {
      ForEach(position.details, id: \.label) { detail in
        if detail.label != position.details.first?.label { Divider() }
        HStack(spacing: 8) {
          Text(detail.label).foregroundStyle(.secondary)
          Spacer(minLength: 4)
          Text(verbatim: detail.value)
            .monospacedDigit()
            .foregroundStyle(detail.tone?.color ?? .primary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
      }
    }
    .font(AppTypography.caption)
    .padding(.horizontal, 8)
    .padding(.vertical, 3)
    .background(TerminalStyle.field.opacity(0.44), in: RoundedRectangle(cornerRadius: 5))
    .overlay {
      RoundedRectangle(cornerRadius: 5).strokeBorder(TerminalStyle.border).allowsHitTesting(false)
    }
  }
}
