import Foundation
import WebKit

struct FomoThesis: Decodable, Identifiable, Sendable {
  let id: String
  let author: String
  let text: String
  let timestamp: String?
  let position: FomoThesisPosition?

  var postedAt: Date? {
    guard let timestamp else { return nil }
    return try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(timestamp)
  }
}

struct FomoThesisPosition: Decodable, Sendable {
  let closed: Bool
  let value: Decimal?
  let holding: Decimal?
  let unrealized: Decimal?
  let realized: Decimal?
  let unrealizedPercent: Decimal?
  let realizedPercent: Decimal?
}

struct FomoThesisPage: Decodable, Sendable {
  let posts: [FomoThesis]
  let nextID: String?
}

@MainActor
struct FomoThesesClient {
  let session: ConnectionBrowserSession

  static func tokenURL(mint: String) -> URL {
    ConnectionService.fomo.homeURL.appendingPathComponent("tokens/solana").appendingPathComponent(mint)
  }

  func read(mint: String, wallet: String, after lastID: String? = nil) async throws -> FomoThesisPage {
    let webView = session.webView
    guard Asset.validAddress(mint, chain: "solana"),
      session.profile?.wallet == wallet, webView.url?.scheme == "https",
      webView.url?.host == "fomo.family", !session.isPageLoading
    else { throw ConnectionFailure(message: "Fomo isn’t ready to read yet.") }
    let readID = UUID()
    let slot = FomoWebReadBridge.Slot.theses
    let result = try await withTaskCancellationHandler {
      try await webView.callAsyncJavaScript(
        FomoThesisBridge.read, arguments: [
          "expectedWallet": wallet, "mint": mint, "lastID": lastID ?? "",
          "readID": readID.uuidString, "readSlot": slot.rawValue
        ], in: nil, contentWorld: .page)
    } onCancel: {
      Task { @MainActor in _ = try? await webView.evaluateJavaScript(slot.cancelSource(readID)) }
    }
    try Task.checkCancellation()
    guard session.profile?.wallet == wallet else {
      throw ConnectionFailure(message: "The Fomo account changed. Try again.")
    }
    if let failure = result as? [String: Any] {
      let message: String
      switch (failure["state"] as? String, failure["status"] as? Int) {
      case ("anonymous", _), (_, 401): message = "Reconnect Fomo in Settings to read theses."
      case ("accountChanged", _): message = "The Fomo account changed. Try again."
      case ("apiError", let status?): message = "Fomo couldn’t load theses (HTTP \(status))."
      case ("loading", _): message = "Fomo is still restoring its session. Try again shortly."
      case ("timeout", _): message = "The Fomo request timed out. Try again."
      default: message = "Fomo’s thesis response couldn’t be read."
      }
      throw ConnectionFailure(message: message)
    }
    guard let json = result as? String else {
      throw ConnectionFailure(message: "Fomo’s thesis response couldn’t be read.")
    }
    return try JSONDecoder().decode(FomoThesisPage.self, from: Data(json.utf8))
  }
}
