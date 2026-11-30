import Foundation

enum DisplayFormat {
  static func priceDecimals(_ price: Double) -> Int {
    guard price.isFinite, price > 0 else { return 6 }
    return min(12, max(2, 4 - Int(floor(log10(price)))))
  }
  static func number(_ value: Decimal, decimals: Int = 6) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = decimals
    return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "—"
  }
  static func compactBalance(_ value: String) -> String {
    guard let amount = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")),
      !amount.isNaN
    else { return value }

    let magnitude = abs(amount)
    guard magnitude > 0 && magnitude < 1 else { return number(amount, decimals: 4) }

    let fraction = NSDecimalNumber(decimal: magnitude).stringValue.dropFirst(2)
    let leadingZeros = fraction.prefix { $0 == "0" }.count
    let rounded = number(magnitude, decimals: leadingZeros + 3)
    let sign = amount < 0 ? "-" : ""
    guard rounded.hasPrefix("0.") else { return sign + rounded }

    let roundedFraction = rounded.dropFirst(2)
    let zeroCount = roundedFraction.prefix { $0 == "0" }.count
    guard zeroCount >= 4 else { return sign + rounded }

    let subscriptDigits = Array("₀₁₂₃₄₅₆₇₈₉")
    let digits = String(zeroCount).compactMap(\.wholeNumberValue)
    let zeroCountLabel = String(digits.map { subscriptDigits[$0] })
    return "\(sign)0.0\(zeroCountLabel)\(roundedFraction.dropFirst(zeroCount))"
  }
  static func currency(_ value: Decimal, decimals: Int = 2) -> String {
    "$" + number(value, decimals: decimals)
  }
  static func compactCurrency(_ value: Decimal) -> String {
    if value >= 1_000_000_000 { return currency(value / 1_000_000_000, decimals: 1) + "B" }
    if value >= 1_000_000 { return currency(value / 1_000_000, decimals: 1) + "M" }
    if value >= 1_000 { return currency(value / 1_000, decimals: 1) + "K" }
    return currency(value)
  }
}
