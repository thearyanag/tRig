import Foundation

struct PumpCallout: Identifiable, Sendable {
  let id: UUID
  let author: String
  let text: String
  let postedAt: Date?
  let url: URL
  let position: PumpCalloutPosition?
}

struct PumpCalloutPosition: Decodable, Sendable {
  let amountHeld: Double?
  let amountBought: Double?
  let amountBoughtUsd: Double?
  let costBasisAmount: Double?
  let costBasisUsd: Double?
  let pnlUsd: Double?
  let pnlPercentage: Double?
  let realizedPnlUsd: Double?
  let valueUsd: Double?
  let hasTransfers: Bool?
  let valueHidden: Bool?
}

struct PumpCalloutPage {
  let posts: [PumpCallout]
  let nextPage: Int?
}

struct PumpCalloutsClient {
  enum Failure: LocalizedError {
    case invalidAsset, setupRequired, sessionChanged, unreadableResponse, http(Int)

    var errorDescription: String? {
      switch self {
      case .invalidAsset: "Choose a Solana token to read Pumpfun callouts."
      case .setupRequired: "Reconnect Pumpfun in Settings to read callouts."
      case .sessionChanged: "The Pumpfun session changed. Try again."
      case .unreadableResponse: "Pumpfun’s callout response couldn’t be read. Try again."
      case .http(429): "Pumpfun requested a cooldown. Try again shortly."
      case .http(let status): "Pumpfun couldn’t load callouts (HTTP \(status)). Try again."
      }
    }
  }

  private struct Page: Decodable {
    struct Callout: Decodable {
      let calloutId: String
      let thesis: String?
      let calloutTimestamp: String?
    }

    struct Row: Decodable {
      let coinMint: String
      let userName: String?
      let callout: Callout?
      let position: PumpCalloutPosition

      private enum CodingKeys: CodingKey { case coinMint, userName, callout }
      init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        coinMint = try fields.decode(String.self, forKey: .coinMint)
        userName = try fields.decodeIfPresent(String.self, forKey: .userName)
        callout = try fields.decodeIfPresent(Callout.self, forKey: .callout)
        position = try PumpCalloutPosition(from: decoder)
      }
    }

    let positions: [Row]
    let hasMore: Bool?
  }

  static func coinURL(mint: String) -> URL {
    ConnectionService.pump.homeURL.appendingPathComponent("coin").appendingPathComponent(mint)
  }

  static func request(mint: String, page: Int, cookie: HTTPCookie) throws -> URLRequest {
    guard Asset.validAddress(mint, chain: "solana"), page >= 0 else { throw Failure.invalidAsset }
    guard cookie.path == "/" else { throw Failure.setupRequired }
    var url = URLComponents(url: ConnectionProfileRules.pumpAPI.appendingPathComponent("mint-positions")
      .appendingPathComponent(mint), resolvingAgainstBaseURL: false)!
    url.queryItems = [
      URLQueryItem(name: "sortBy", value: "TOP"),
      URLQueryItem(name: "withThesis", value: "true"),
      URLQueryItem(name: "pageSize", value: "50"),
      URLQueryItem(name: "page", value: String(page))
    ]
    var request = URLRequest(url: url.url!, cachePolicy: .reloadIgnoringLocalCacheData)
    // Pumpfun's public web client includes these media parameters in every API request.
    // Plain application/json is rejected by the callout endpoint, even with a valid session.
    request.setValue("application/json;pump-source=WEB;pump-platform=web", forHTTPHeaderField: "Accept")
    request.setValue(HTTPCookie.requestHeaderFields(with: [cookie])["Cookie"], forHTTPHeaderField: "Cookie")
    return request
  }

  @MainActor
  func read(mint: String, in session: ConnectionBrowserSession, wallet: String, page: Int = 0, excluding: Set<UUID> = []) async throws
    -> PumpCalloutPage
  {
    guard session.service == .pump, session.profile?.wallet == wallet else { throw Failure.sessionChanged }
    let store = session.webView.configuration.websiteDataStore.httpCookieStore
    let cookie = try ConnectionProfileRules.pumpCookie(in: await store.allCookies())
    let request = try Self.request(mint: mint, page: page, cookie: cookie)
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.urlCache = nil
    config.timeoutIntervalForRequest = 12
    config.timeoutIntervalForResource = 15
    let http = URLSession(configuration: config, delegate: ConnectionRedirectGuard(), delegateQueue: nil)
    defer { http.invalidateAndCancel() }
    let bytes = try await Self.load(request) { request in
      try Task.checkCancellation()
      let current = try ConnectionProfileRules.pumpCookie(in: await store.allCookies())
      guard current.value == cookie.value, current.domain == cookie.domain, current.path == cookie.path,
        session.profile?.wallet == wallet else { throw Failure.sessionChanged }
      let (bytes, response) = try await http.data(for: request)
      try Task.checkCancellation()
      let after = try ConnectionProfileRules.pumpCookie(in: await store.allCookies())
      guard after.value == cookie.value, after.domain == cookie.domain, after.path == cookie.path,
        session.profile?.wallet == wallet else { throw Failure.sessionChanged }
      guard let response = response as? HTTPURLResponse else { throw Failure.unreadableResponse }
      return (bytes, response)
    }
    do { return try Self.decodePage(bytes, mint: mint, page: page, excluding: excluding) }
    catch is DecodingError { throw Failure.unreadableResponse }
  }

  @MainActor
  static func load(_ request: URLRequest,
    wait: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    fetch: (URLRequest) async throws -> (Data, HTTPURLResponse)
  ) async throws -> Data {
    for attempt in 0..<3 {
      try Task.checkCancellation()
      let bytes: Data
      let response: HTTPURLResponse
      do {
        (bytes, response) = try await fetch(request)
      } catch let failure as URLError {
        try Task.checkCancellation()
        guard attempt < 2, [.timedOut, .networkConnectionLost, .notConnectedToInternet,
          .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(failure.code)
        else { throw failure }
        try await wait(.seconds(attempt + 1))
        continue
      }
      try Task.checkCancellation()
      let status = response.statusCode
      if status == 200 {
        guard bytes.count <= 4_000_000 else { throw Failure.unreadableResponse }
        return bytes
      }
      if status == 401 { throw Failure.setupRequired }
      guard attempt < 2, status == 408 || status == 429 || (500...599).contains(status)
      else { throw Failure.http(status) }
      var seconds = Double(attempt + 1)
      if let header = response.value(forHTTPHeaderField: "Retry-After") {
        let dateFormat = DateFormatter()
        dateFormat.locale = Locale(identifier: "en_US_POSIX")
        dateFormat.timeZone = TimeZone(secondsFromGMT: 0)
        dateFormat.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let delay = Double(header) ?? dateFormat.date(from: header)?.timeIntervalSinceNow
        if let delay {
          guard delay.isFinite, delay <= 10 else { throw Failure.http(status) }
          seconds = max(seconds, delay)
        }
      }
      try await wait(.seconds(seconds))
    }
    throw Failure.unreadableResponse
  }

  static func decodePage(_ payload: Data, mint: String, page: Int = 0, excluding: Set<UUID> = []) throws -> PumpCalloutPage {
    guard Asset.validAddress(mint, chain: "solana"), page >= 0, page < Int.max,
      payload.count <= 4_000_000 else { throw Failure.unreadableResponse }
    let result = try JSONDecoder().decode(Page.self, from: payload)
    var seen = excluding
    let posts: [PumpCallout] = result.positions.compactMap { row in
      guard row.coinMint == mint, let callout = row.callout,
        let id = UUID(uuidString: callout.calloutId),
        let text = callout.thesis?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
        seen.insert(id).inserted
      else { return nil }
      var link = URLComponents(url: coinURL(mint: mint), resolvingAgainstBaseURL: false)
      link?.queryItems = [URLQueryItem(name: "highlight_callout", value: id.uuidString.lowercased())]
      let author = row.userName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let date = callout.calloutTimestamp.flatMap { value in
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
          ?? (try? Date.ISO8601FormatStyle().parse(value))
      }
      return PumpCallout(id: id, author: String((author.isEmpty ? "Pumpfun trader" : author).prefix(80)),
        text: String(text.prefix(2_500)), postedAt: date, url: link?.url ?? coinURL(mint: mint), position: row.position)
    }
    // Pumpfun can advertise more holders while the next callout page is empty.
    let hasMore = !posts.isEmpty && (result.hasMore ?? (result.positions.count >= 50))
    return PumpCalloutPage(posts: posts, nextPage: hasMore ? page + 1 : nil)
  }
}
