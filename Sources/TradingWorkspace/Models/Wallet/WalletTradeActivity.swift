import Foundation

enum WalletTradeOperation: String, Codable, Sendable {
  case jupiterSwap = "signJupiterSwap"
  case jupiterTriggerAuth = "signJupiterTriggerAuth"
  case jupiterTriggerCancel = "signJupiterTriggerCancel"
  case jupiterTriggerTransfer = "signJupiterTriggerTransfer"
  case upstreamEVM = "signUpstreamEVM"
  case upstreamSolana = "signUpstreamSolana"
  case flashOrder = "signFlashOrder"
  case flashCancel = "signFlashCancel"
  case flashApproval = "signFlashApproval"
  case flashSolanaSetup = "signFlashSolanaSetup"

  var fundingFamily: WalletFamily? {
    switch self {
    case .jupiterSwap, .jupiterTriggerAuth, .jupiterTriggerCancel, .jupiterTriggerTransfer,
      .upstreamSolana, .flashSolanaSetup: .solana
    case .upstreamEVM, .flashApproval: .evm
    case .flashOrder, .flashCancel: nil
    }
  }
}

enum WalletTradeProvider: String, Codable, Sendable {
  case jupiter, jupiterTrigger, relay, relayApproval, lifi, lifiApproval, flashApproval

  var displayName: String {
    switch self {
    case .jupiter: "Jupiter"
    case .jupiterTrigger: "Jupiter Trigger"
    case .relay, .relayApproval: "Relay"
    case .lifi, .lifiApproval: "LI.FI"
    case .flashApproval: "Definitive Flash"
    }
  }
}

enum WalletTradeStatus: String, Codable, Sendable {
  case pending, confirmed, failed, expired, refunded, partial

  var label: String { rawValue.capitalized }
  var balanceChanged: Bool { self == .confirmed || self == .partial || self == .refunded }
}

struct WalletTradeDetails: Codable, Sendable {
  let provider: WalletTradeProvider
  let title: String
  let chain: String
  let requestID: String
  var expiresAt: Date? = nil
  var lastValidBlockHeight: UInt64? = nil
  var destinationChain: String? = nil
}

struct WalletBridgeProgress: Codable, Equatable, Sendable {
  enum Stage: String, Codable, Sendable {
    case originConfirmed, bridging, destinationSubmitted, fillDelayed, received, refunded, needsAttention
  }

  let stage: Stage
  let originURL: URL?
  let outgoingURL: URL?
}

struct WalletTradeActivity: Codable, Identifiable, Sendable {
  let details: WalletTradeDetails
  let walletID: UUID
  let address: String
  let transactionID: String
  let createdAt: Date
  var status: WalletTradeStatus
  var progress: WalletBridgeProgress? = nil

  var id: String { "\(details.chain):\(transactionID)" }
  var isBridge: Bool {
    guard details.provider == .relay || details.provider == .lifi,
      let destination = details.destinationChain else { return false }
    return details.chain != destination
  }
}

struct WalletActivityItem: Identifiable {
  let id: String
  let title: String
  let source: String
  let chain: String
  let date: Date
  let status: WalletTradeStatus
  let transactionID: String
  let trade: WalletTradeActivity?

  init(transfer: WalletTransferActivity) {
    id = "\(transfer.intent.chain):\(transfer.id)"
    title = "Send \(transfer.intent.amount) \(transfer.symbol)"
    source = transfer.network
    chain = transfer.intent.chain
    date = transfer.createdAt
    status = WalletTradeStatus(rawValue: transfer.status.rawValue) ?? .pending
    transactionID = transfer.id
    trade = nil
  }

  init(trade: WalletTradeActivity) {
    id = trade.id
    title = trade.details.title
    source = trade.details.provider.displayName
    chain = trade.details.chain
    date = trade.createdAt
    status = trade.status
    transactionID = trade.transactionID
    self.trade = trade
  }
}
