import Foundation

struct JupiterSwapPlan: Decodable, Sendable {
  struct Terms: Codable, Sendable {
    let wallet: String
    let inputMint: String
    let outputMint: String
    let inAmount: String
    let minimumOut: String
    let slippageBps: Int
    let maxNetworkCost: String
    let expiresAt: Double
  }

  struct SigningPayload: Encodable, Sendable {
    let transaction: String
    let terms: Terms
  }

  let terms: Terms
  let transaction: String
  let requestId: String
  let lastValidBlockHeight: UInt64
  let outAmount: String
  let feeBps: Int
  var expiry: Date { Date(timeIntervalSince1970: terms.expiresAt) }
  var signingPayload: SigningPayload { SigningPayload(transaction: transaction, terms: terms) }

  static func units(_ value: String, decimals: Int) -> String {
    guard let amount = UInt64(value), (0...255).contains(decimals) else { return "—" }
    guard decimals > 0 else { return String(amount) }
    let digits = String(amount)
    let padded = String(repeating: "0", count: max(0, decimals + 1 - digits.count)) + digits
    let fraction = padded.suffix(decimals).reversed().drop(while: { $0 == "0" }).reversed()
    let whole = padded.dropLast(decimals)
    return fraction.isEmpty ? String(whole) : "\(whole).\(String(fraction))"
  }
}

@MainActor
struct JupiterSwapClient {
  private struct Prepare: Encodable {
    let wallet: String
    let inputMint: String
    let outputMint: String
    let inAmount: String
    let slippageBps: Int
  }

  private struct Submit: Encodable {
    let requestId: String
    let signed: String
    let transactionId: String
  }

  private struct Receipt: Decodable {
    let status: WalletTradeStatus
  }

  func prepare(quote: SwapQuote, account: WalletAccount) async throws -> JupiterSwapPlan {
    let input = Prepare(
      wallet: account.address, inputMint: quote.inputMint, outputMint: quote.outputMint,
      inAmount: quote.inAmount, slippageBps: quote.slippageBps)
    let data = try await LocalBackendClient.post(
      "api/swap/jupiter/prepare", body: JSONEncoder().encode(input))
    return try JSONDecoder().decode(JupiterSwapPlan.self, from: data)
  }

  func submit(_ signed: WalletSignedTransfer, for plan: JupiterSwapPlan) async throws -> WalletTradeStatus {
    let input = Submit(requestId: plan.requestId, signed: signed.signed, transactionId: signed.transactionId)
    let data = try await LocalBackendClient.post(
      "api/swap/jupiter/submit", body: JSONEncoder().encode(input))
    return try JSONDecoder().decode(Receipt.self, from: data).status
  }
}
