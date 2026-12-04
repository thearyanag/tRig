import Foundation
import Testing
@testable import TradingWorkspace

@Test func fomoPositionStatsGroupMoneyAndOmitNegativeDustHoldings() {
  let position = FomoThesisPosition(closed: false, value: Decimal(string: "39982.65"),
    holding: Decimal(string: "-0.00001"), unrealized: Decimal(string: "-19516.50"), realized: 0,
    unrealizedPercent: Decimal(string: "-32.8"), realizedPercent: nil)

  let display = ContextPostPosition(fomo: position, symbol: "BP")
  #expect(display.value == "$39,982.65")
  #expect(display.change == "−32.8% unrealized")
  #expect(display.details.map(\.label) == ["Unrealized P&L", "Realized P&L"])
  #expect(display.details.map(\.value) == ["−$19,516.5", "$0"])
}
