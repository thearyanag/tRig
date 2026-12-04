import Foundation
import Testing
@testable import TradingWorkspace

private let mint = "9JRkwwyFSeD11PhLM473znC2n6RtfAB4H6NCD6bipump"
private let firstID = "119e377c-0b89-4fad-b16a-ec87f4061ca5"

@Test func pumpfunDecodesCalloutsInPageOrderAndLinksToTheSelectedMint() throws {
  let payload = Data(
    #"""
    {"posts": [
      {"id":"119e377c-0b89-4fad-b16a-ec87f4061ca5","author":"First trader","text":"A quote with \"punctuation\".","timestamp":"2026-12-01T07:23:00.008Z"},
      {"id":"119e377c-0b89-4fad-b16a-ec87f4061ca5","author":"Duplicate","text":"Repeated excerpt","timestamp":null},
      {"id":"01991fb5-155b-4b34-b1fb-785d0cf5ec6b","author":"Second trader","text":"Another excerpt","timestamp":"2026-12-02T07:23:00Z"},
      {"id":"a56d0bff-0fe0-4104-8c0f-4793fb39be49","author":"Empty","text":"  ","timestamp":null}
    ]}
    """#.utf8)
  let posts = try PumpCalloutsClient.decodePage(payload, mint: mint)
  #expect(posts.map(\.author) == ["First trader", "Second trader"])
  let post = try #require(posts.first)
  #expect(post.text == "A quote with \"punctuation\".")
  #expect(posts.allSatisfy { $0.postedAt != nil })
  #expect(post.url.absoluteString == "https://pump.fun/coin/\(mint)?highlight_callout=\(firstID)")
}

@Test func pumpfunDistinguishesAnEmptyListFromAnUnrecognizedResponse() throws {
  #expect(try PumpCalloutsClient.decodePage(Data(#"{"posts":[]}"#.utf8), mint: mint).isEmpty)
  #expect(throws: DecodingError.self) {
    try PumpCalloutsClient.decodePage(Data("{}".utf8), mint: mint)
  }
  #expect(throws: PumpCalloutsClient.Failure.self) {
    try PumpCalloutsClient.decodePage(Data(#"{"posts":[]}"#.utf8), mint: "not-a-mint")
  }
}
