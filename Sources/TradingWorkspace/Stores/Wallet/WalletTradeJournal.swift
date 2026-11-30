import Foundation
import Observation

@MainActor @Observable
final class WalletTradeJournal {
  private(set) var entries: [WalletTradeActivity] = []
  private(set) var refreshing = false
  private let file: URL
  private let loadFailure: Bool
  private var nextPending = 0

  init(vault: WalletVault) {
    file = vault.url.deletingLastPathComponent().appending(path: "trades.json")
    do {
      entries = try JSONDecoder().decode([WalletTradeActivity].self, from: Data(contentsOf: file))
      loadFailure = false
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      loadFailure = false
    } catch {
      loadFailure = true
    }
  }

  func checkNew(_ details: WalletTradeDetails) throws {
    guard !loadFailure else { throw WalletFailure("Couldn’t open the trading activity file.") }
    guard !entries.contains(where: {
      // Flash uses a stable wallet-and-token request ID. A later order may need a fresh approval or setup.
      $0.details.provider == details.provider && $0.details.chain == details.chain
        && $0.details.requestID == details.requestID
        && (details.provider != .flashApproval || $0.status == .pending)
    }) else {
      throw WalletFailure("This request is already in Activity. Check its status before trading again.")
    }
  }

  func record(_ entry: WalletTradeActivity) throws {
    try checkNew(entry.details)
    guard !entries.contains(where: { $0.id == entry.id }) else {
      throw WalletFailure("This transaction is already in Activity.")
    }
    try save([entry] + entries)
  }

  @discardableResult
  func update(_ id: String, to status: WalletTradeStatus, progress: WalletBridgeProgress? = nil) throws -> Bool {
    guard let index = entries.firstIndex(where: { $0.id == id && $0.status == .pending })
    else { return false }
    let existing = entries[index]
    // A Relay lookup can briefly be unavailable after the origin has confirmed.
    let latestProgress = progress?.stage == .originConfirmed && existing.progress != nil
      ? existing.progress : progress ?? existing.progress
    guard existing.status != status || existing.progress != latestProgress else { return false }
    var updated = entries
    updated[index].status = status
    updated[index].progress = latestProgress
    try save(updated)
    return status.balanceChanged
  }

  func refresh() async -> Bool {
    guard !refreshing else { return false }
    refreshing = true
    defer { refreshing = false }
    var confirmed = false
    let pending = entries.filter { $0.status == .pending }
    guard !pending.isEmpty else { return false }
    let start = nextPending % pending.count
    let count = min(10, pending.count)
    nextPending = (start + count) % pending.count
    for offset in 0..<count {
      let entry = pending[(start + offset) % pending.count]
      if Task.isCancelled { break }
      guard let report = try? await checkStatus(entry) else { continue }
      do {
        let changedBalance = try update(entry.id, to: report.status, progress: report.progress)
        confirmed = confirmed || changedBalance
      } catch { break }
    }
    return confirmed
  }

  private struct Status: Decodable {
    let status: WalletTradeStatus
    let progress: WalletBridgeProgress?
  }

  private func checkStatus(_ entry: WalletTradeActivity) async throws -> Status {
    let path: String
    switch entry.details.provider {
    case .jupiter: path = "api/swap/jupiter/status"
    case .relay, .lifi: path = "api/wallet/trade/market/status"
    case .jupiterTrigger, .relayApproval, .lifiApproval, .flashApproval: path = "api/wallet/transfer/status"
    }
    var query = [
      URLQueryItem(name: "chain", value: entry.details.chain),
      URLQueryItem(name: "transactionId", value: entry.transactionID),
    ]
    if [.jupiter, .relay, .lifi].contains(entry.details.provider) {
      query.append(URLQueryItem(name: "requestId", value: entry.details.requestID))
    }
    if entry.details.provider == .relay || entry.details.provider == .lifi {
      query.append(URLQueryItem(name: "provider", value: entry.details.provider.rawValue))
      if let destination = entry.details.destinationChain {
        query.append(URLQueryItem(name: "destinationChain", value: destination))
      }
    }
    if let height = entry.details.lastValidBlockHeight {
      query.append(URLQueryItem(name: "lastValidBlockHeight", value: String(height)))
    }
    let data = try await LocalBackendClient.get(path, query: query)
    return try JSONDecoder().decode(Status.self, from: data)
  }

  private func save(_ updated: [WalletTradeActivity]) throws {
    try JSONEncoder().encode(updated).write(to: file, options: .atomic)
    entries = updated
  }
}
