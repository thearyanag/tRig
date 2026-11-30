import Foundation

struct UpstreamEVMTransaction: Codable, Sendable {
  let chainId: UInt64
  let nonce: String
  let gasPrice: String
  let gasLimit: String
  let to: String
  let value: String
  let data: String
}

private struct UpstreamSolanaTransaction: Codable, Sendable {
  let transaction: String
}

struct MarketTradePlan: Decodable, Sendable, Identifiable {
  struct Review: Decodable, Sendable {
    let provider: ExecutionProvider
    let operation: WalletTradeOperation
    let requestId: String
    let approve: Bool
    let expiresAt: UInt64
    let lastValidBlockHeight: UInt64?
    let amount: String
    let receive: String
    let minimumReceive: String
    let fees: [ExecutionFee]?
    let priceImpactPercent: String?
    let balance: String?
    let fee: String
    let feeSymbol: String
    let recipient: String
    let approvalSpender: String?

    var expiry: Date { Date(timeIntervalSince1970: Double(expiresAt)) }
    var activityProvider: WalletTradeProvider {
      if provider == .lifi { return approve ? .lifiApproval : .lifi }
      return approve ? .relayApproval : .relay
    }
  }

  struct SigningPlan: Encodable, Sendable {
    private enum Payload: Sendable {
      case evm(UpstreamEVMTransaction)
      case solana(UpstreamSolanaTransaction)
    }
    private let payload: Payload

    fileprivate init(operation: WalletTradeOperation, decoder: any Decoder) throws {
      switch operation {
      case .upstreamEVM: payload = .evm(try UpstreamEVMTransaction(from: decoder))
      case .upstreamSolana: payload = .solana(try UpstreamSolanaTransaction(from: decoder))
      default: throw WalletFailure("The market transaction format is unavailable.")
      }
    }

    func encode(to encoder: any Encoder) throws {
      switch payload {
      case .evm(let transaction): try transaction.encode(to: encoder)
      case .solana(let transaction): try transaction.encode(to: encoder)
      }
    }
  }

  private enum Keys: String, CodingKey { case id, review, signingPlan }
  let id: String
  let review: Review
  let signing: SigningPlan

  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: Keys.self)
    id = try values.decode(String.self, forKey: .id)
    review = try values.decode(Review.self, forKey: .review)
    let details = try values.nestedContainer(keyedBy: Keys.self, forKey: .review)
    signing = try SigningPlan(operation: review.operation, decoder: details.superDecoder(forKey: .signingPlan))
  }
}

extension WalletStore {
  func executeMarketTrade(_ plan: MarketTradePlan, quote: ExecutionQuote,
    wallet: TradingWallet, account: WalletAccount) async throws -> WalletTradeActivity {
    let review = plan.review
    let isBridge = quote.input.chain != quote.output.chain
    let title = review.approve ? "Approve \(review.amount) \(quote.input.symbol)" :
      "\(isBridge ? "Bridge" : "Swap") \(quote.input.symbol) to \(quote.output.symbol)"
    let approvalPrefix = "\(account.identityAddress):\(quote.input.address.lowercased()):"
    if review.approve, trades.entries.contains(where: {
      [.relayApproval, .lifiApproval].contains($0.details.provider) && $0.details.chain == quote.input.chain
        && $0.details.requestID.hasPrefix(approvalPrefix) && $0.status == .pending
    }) {
      throw WalletFailure("An approval for this token is pending. Check Activity before trying again.")
    }
    return try await performTradeStep(
      operation: review.operation, plan: plan.signing, wallet: wallet, account: account,
      activity: WalletTradeDetails(
        provider: review.activityProvider, title: title, chain: quote.input.chain,
        requestID: review.requestId, expiresAt: review.expiry,
        lastValidBlockHeight: review.lastValidBlockHeight, destinationChain: quote.output.chain)
    ) { signed in
      try await MarketTradeClient().submit(signed, plan: plan)
    }
  }
}

@MainActor
struct MarketTradeClient {
  private struct Prepare: Encodable {
    let request: ExecutionQuoteRequest
    let provider: ExecutionProvider
    let quoteId: String?
    let fetchedAt: UInt64
  }
  private struct Submit: Encodable {
    let planId: String
    let signed: String
  }
  private struct Receipt: Decodable { let status: WalletTradeStatus }

  func prepare(_ request: ExecutionQuoteRequest, quote: ExecutionQuote) async throws -> MarketTradePlan {
    guard quote.matches(request), quote.provider.usesMarketTrade, quote.isFresh(at: .now),
      let quoteTime = UInt64(exactly: quote.fetchedAt)
    else { throw WalletFailure("Get a fresh quote before reviewing the trade.") }
    let data = try await LocalBackendClient.post(
      "api/wallet/trade/market/prepare",
      body: JSONEncoder().encode(Prepare(request: request, provider: quote.provider,
        quoteId: quote.providerQuoteId, fetchedAt: quoteTime)))
    let plan = try JSONDecoder().decode(MarketTradePlan.self, from: data)
    guard plan.review.provider == quote.provider, plan.review.expiry > .now else {
      throw WalletFailure("Get a fresh trade review.")
    }
    return plan
  }

  func submit(_ transaction: WalletSignedTransfer, plan: MarketTradePlan) async throws -> WalletTradeStatus {
    let payload = Submit(planId: plan.id, signed: transaction.signed)
    let data = try await LocalBackendClient.post("api/wallet/trade/market/submit", body: JSONEncoder().encode(payload))
    return try JSONDecoder().decode(Receipt.self, from: data).status
  }
}
