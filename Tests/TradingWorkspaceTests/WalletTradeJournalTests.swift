import Foundation
import Testing

@testable import TradingWorkspace

@MainActor
@Test func walletTradeJournalKeepsAmbiguousSubmissionsAcrossRelaunch() throws {
  let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: directory) }
  let vault = WalletVault(url: directory.appending(path: "vault.json"), service: "trig-test")
  let trade = WalletTradeDetails(
    provider: .jupiter, title: "Swap SOL for USDC", chain: "solana", requestID: "test-order")
  let wallet = UUID()
  let entry = WalletTradeActivity(
    details: trade, walletID: wallet, address: "test-address", transactionID: "test-signature",
    createdAt: .now, status: .pending)
  try WalletTradeJournal(vault: vault).record(entry)

  let restored = WalletTradeJournal(vault: vault)
  #expect(restored.entries.first?.status == .pending)
  #expect(restored.entries.first?.walletID == wallet)
  #expect(throws: WalletFailure.self) { try restored.checkNew(trade) }
  try restored.update(entry.id, to: .confirmed)
  try restored.update(entry.id, to: .failed)
  #expect(WalletTradeJournal(vault: vault).entries.first?.status == .confirmed)
}

@MainActor
@Test func walletTradeJournalAllowsFreshFlashApprovalAfterConfirmation() throws {
  let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: directory) }
  let vault = WalletVault(url: directory.appending(path: "vault.json"), service: "trig-test")
  let details = WalletTradeDetails(provider: .flashApproval, title: "Approve WETH for Flash",
    chain: "eip155:8453", requestID: "flash-approval:eip155:8453:wallet:weth")
  let initialApproval = WalletTradeActivity(details: details, walletID: UUID(), address: "wallet",
    transactionID: "first-approval", createdAt: .now, status: .pending)
  let journal = WalletTradeJournal(vault: vault)
  try journal.record(initialApproval)
  #expect(throws: WalletFailure.self) { try journal.checkNew(details) }
  try journal.update(initialApproval.id, to: .confirmed)

  let restored = WalletTradeJournal(vault: vault)
  try restored.checkNew(details)
  #expect(throws: WalletFailure.self) { try restored.record(initialApproval) }

  let nextApproval = WalletTradeActivity(details: details, walletID: initialApproval.walletID,
    address: initialApproval.address, transactionID: "next-approval", createdAt: .now, status: .pending)
  try restored.record(nextApproval)
  #expect(restored.entries.map(\.status) == [.pending, .confirmed])
  #expect(throws: WalletFailure.self) { try restored.checkNew(details) }
}

@MainActor
@Test func walletTradeJournalRetainsBridgeProgressAndRefundAcrossRelaunch() throws {
  let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: directory) }
  let vault = WalletVault(url: directory.appending(path: "vault.json"), service: "trig-test")
  let trade = WalletTradeActivity(
    details: WalletTradeDetails(provider: .relay, title: "Bridge USDC to ETH",
      chain: "solana", requestID: "bridge-test", destinationChain: "eip155:8453"),
    walletID: UUID(), address: "test-address", transactionID: "test-signature", createdAt: .now, status: .pending)
  let journal = WalletTradeJournal(vault: vault)
  try journal.record(trade)
  try journal.update(trade.id, to: .pending,
    progress: WalletBridgeProgress(stage: .destinationSubmitted, originURL: nil, outgoingURL: nil))

  let restored = WalletTradeJournal(vault: vault)
  try restored.update(trade.id, to: .pending,
    progress: WalletBridgeProgress(stage: .originConfirmed, originURL: nil, outgoingURL: nil))
  #expect(restored.entries.first?.progress?.stage == .destinationSubmitted)

  let refundLink = try #require(URL(string: "https://solscan.io/tx/test-refund"))
  let changedBalance = try restored.update(trade.id, to: .refunded,
    progress: WalletBridgeProgress(stage: .refunded, originURL: nil, outgoingURL: refundLink))
  #expect(changedBalance)
  let refund = WalletTradeJournal(vault: vault).entries.first
  #expect(refund?.status == .refunded)
  #expect(refund?.progress?.outgoingURL == refundLink)
}
