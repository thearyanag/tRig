import Foundation
import Testing
@testable import TradingWorkspace

private let mint = "9JRkwwyFSeD11PhLM473znC2n6RtfAB4H6NCD6bipump"
private let firstID = "119e377c-0b89-4fad-b16a-ec87f4061ca5"
private let secondID = "01991fb5-155b-4b34-b1fb-785d0cf5ec6b"
private let endpoint = URL(string: "https://frontend-api-v3.pump.fun/mint-positions/\(mint)")!
private let fixture = Data("""
  {"positions":[
    {"coinMint":"\(mint)","userName":"First trader","amountHeld":10,"amountBought":20,
      "amountBoughtUsd":200,"costBasisAmount":10,"costBasisUsd":100,"pnlUsd":-28.44,
      "pnlPercentage":-14.22,"realizedPnlUsd":5,
      "callout":{"calloutId":"\(firstID)","thesis":"A quote with punctuation.","calloutTimestamp":"2026-12-05T19:46:40Z"}},
    {"coinMint":"\(mint)","userName":"Repeated","callout":{"calloutId":"\(firstID)","thesis":"Repeated"}},
    {"coinMint":"\(mint)","userName":"Second trader","callout":{"calloutId":"\(secondID)","thesis":"Another excerpt"}},
    {"coinMint":"\(mint)","callout":null},
    {"coinMint":"So11111111111111111111111111111111111111112",
      "callout":{"calloutId":"a56d0bff-0fe0-4104-8c0f-4793fb39be49","thesis":"Different market"}}
  ],"hasMore":true,"totalCount":2990}
  """.utf8)

@Test func pumpfunDecodesNativeCalloutsAndRealPositionStats() throws {
  let page = try PumpCalloutsClient.decodePage(fixture, mint: mint)
  #expect(page.nextPage == 1)
  #expect(page.posts.map(\.author) == ["First trader", "Second trader"])
  let post = try #require(page.posts.first)
  #expect(post.text == "A quote with punctuation.")
  #expect(post.postedAt == Date(timeIntervalSince1970: 1796500000))
  #expect(post.url.absoluteString == "https://pump.fun/coin/\(mint)?highlight_callout=\(firstID)")
  let asset = Asset(id: mint, name: "Token", symbol: "TOKEN", network: "Solana", pool: "",
    decimals: 6, priceUsd: 10, fdvUsd: 10000)
  let display = ContextPostPosition(pump: try #require(post.position), asset: asset)
  #expect(display.value == "$66.56")
  #expect(display.change == "−$28.44 (−14.22%)")
  #expect(display.details.map(\.label) == ["Spent", "Avg. entry MC", "Remaining"])
  #expect(display.details.map(\.value) == ["$200", "$10K", "50%"])
  let unknown = ContextPostPosition(pump: try #require(page.posts.last?.position))
  #expect(unknown.value == nil && unknown.change == nil && unknown.details.isEmpty)
}

@Test func pumpfunStopsOnEmptyOrRepeatedPagesRegardlessOfHolderCount() throws {
  let empty = Data(#"{"positions":[],"hasMore":true,"totalCount":2990}"#.utf8)
  #expect(try PumpCalloutsClient.decodePage(empty, mint: mint, page: 1).nextPage == nil)
  let repeated = try PumpCalloutsClient.decodePage(fixture, mint: mint, page: 1,
    excluding: [UUID(uuidString: firstID)!, UUID(uuidString: secondID)!])
  #expect(repeated.posts.isEmpty && repeated.nextPage == nil)
  let partial = try PumpCalloutsClient.decodePage(fixture, mint: mint, page: 1,
    excluding: [UUID(uuidString: firstID)!])
  #expect(partial.posts.map(\.id) == [UUID(uuidString: secondID)!])
  #expect(partial.nextPage == 2)
  #expect(throws: DecodingError.self) { try PumpCalloutsClient.decodePage(Data("{}".utf8), mint: mint) }
  #expect(throws: PumpCalloutsClient.Failure.self) {
    try PumpCalloutsClient.decodePage(empty, mint: "not-a-mint")
  }
}

@Test func pumpfunRequestMatchesTheWebsiteAndKeepsItsSessionOnThePumpHost() throws {
  let cookie = try #require(HTTPCookie(properties: [.domain: ".pump.fun", .path: "/",
    .name: "auth_token", .value: "synthetic-test-only", .secure: "TRUE"]))
  let request = try PumpCalloutsClient.request(mint: mint, page: 2, cookie: cookie)
  #expect(request.url?.host == "frontend-api-v3.pump.fun")
  #expect(request.url?.path == "/mint-positions/\(mint)")
  let query = URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems
  #expect(query?.contains(URLQueryItem(name: "pageSize", value: "50")) == true)
  #expect(query?.contains(URLQueryItem(name: "page", value: "2")) == true)
  #expect(request.value(forHTTPHeaderField: "Accept")
    == "application/json;pump-source=WEB;pump-platform=web")
  #expect(request.value(forHTTPHeaderField: "Cookie") == "auth_token=synthetic-test-only")
}

@Test @MainActor func pumpfunRetriesTransientResponsesAndHonorsRetryAfter() async throws {
  var requests = 0
  var delays: [Duration] = []
  let bytes = try await PumpCalloutsClient.load(URLRequest(url: endpoint), wait: { delays.append($0) }) { request in
    requests += 1
    let status = requests == 1 ? 503 : requests == 2 ? 429 : 200
    let headers = status == 429 ? ["Retry-After": "4"] : [:]
    return (fixture, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
  }
  #expect(bytes == fixture && requests == 3)
  #expect(delays == [.seconds(1), .seconds(4)])
}

@Test @MainActor func pumpfunRetriesNetworkTimeoutsAndBoundsAttempts() async throws {
  var requests = 0
  await #expect(throws: URLError.self) {
    try await PumpCalloutsClient.load(URLRequest(url: endpoint), wait: { _ in }) { _ in
      requests += 1
      throw URLError(.timedOut)
    }
  }
  #expect(requests == 3)
}

@Test @MainActor func pumpfunDoesNotRetryAuthRefusalsOrLongCooldowns() async throws {
  for (status, headers) in [(401, [:]), (403, [:]), (429, ["Retry-After": "60"])] {
    var requests = 0
    var delays = 0
    await #expect(throws: PumpCalloutsClient.Failure.self) {
      try await PumpCalloutsClient.load(URLRequest(url: endpoint), wait: { _ in delays += 1 }) { request in
        requests += 1
        return (Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
      }
    }
    #expect(requests == 1 && delays == 0)
  }
}

@Test @MainActor func pumpfunCancellationStopsRetrying() async throws {
  var requests = 0
  await #expect(throws: CancellationError.self) {
    try await PumpCalloutsClient.load(URLRequest(url: endpoint), wait: { _ in throw CancellationError() }) { request in
      requests += 1
      return (Data(), HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!)
    }
  }
  #expect(requests == 1)
}
