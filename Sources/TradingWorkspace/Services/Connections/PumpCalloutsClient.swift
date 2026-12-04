import Foundation
import WebKit

struct PumpCallout: Identifiable, Sendable {
  let id: UUID
  let author: String
  let text: String
  let postedAt: Date?
  let url: URL
}

struct PumpCalloutsClient {
  enum Failure: LocalizedError {
    case invalidAsset, setupRequired, sessionChanged, unreadablePage

    var errorDescription: String? {
      switch self {
      case .invalidAsset: "Choose a Solana token to read Pumpfun callouts."
      case .setupRequired: "Finish connecting Pumpfun in Settings to read callouts."
      case .sessionChanged: "The Pumpfun session changed. Try again."
      case .unreadablePage: "Pumpfun couldn’t load the callouts for this market."
      }
    }
  }

  private struct Page: Decodable {
    struct Post: Decodable {
      let id: UUID
      let author: String
      let text: String
      let timestamp: String?
    }

    let posts: [Post]
  }

  static func coinURL(mint: String) -> URL {
    ConnectionService.pump.homeURL.appendingPathComponent("coin").appendingPathComponent(mint)
  }

  @MainActor
  static func browser(in session: ConnectionBrowserSession) -> WKWebView {
    // Keep the coin page separate from the WebView used by the connection.
    let config = WKWebViewConfiguration()
    config.websiteDataStore = session.webView.configuration.websiteDataStore
    config.preferences.javaScriptCanOpenWindowsAutomatically = false
    return WKWebView(frame: .zero, configuration: config)
  }

  @MainActor
  func read(mint: String, in session: ConnectionBrowserSession, wallet: String, view: WKWebView) async throws -> [PumpCallout] {
    guard Asset.validAddress(mint, chain: "solana") else { throw Failure.invalidAsset }
    guard session.service == .pump, session.profile?.wallet == wallet else { throw Failure.sessionChanged }
    let url = Self.coinURL(mint: mint)
    let navigation = CoinNavigation(url: url)
    let controller = view.configuration.userContentController
    controller.add(navigation, contentWorld: .defaultClient, name: "trigCallouts")
    let script = "const mint = '\(mint)';\n" + Self.readPage
    controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
      forMainFrameOnly: true, in: .defaultClient))
    view.navigationDelegate = navigation
    defer {
      controller.removeScriptMessageHandler(forName: "trigCallouts", contentWorld: .defaultClient)
      controller.removeAllUserScripts()
      view.stopLoading()
    }
    view.load(URLRequest(url: url, timeoutInterval: 12))

    let deadline = ContinuousClock.now + .seconds(28)
    while ContinuousClock.now < deadline {
      try Task.checkCancellation()
      guard session.profile?.wallet == wallet else { throw Failure.sessionChanged }
      if navigation.failed { throw Failure.unreadablePage }
      if let result = navigation.result { return try Self.decodePage(result.get(), mint: mint) }
      try await Task.sleep(for: .milliseconds(350))
    }
    throw Failure.unreadablePage
  }

  static func decodePage(_ payload: Data, mint: String) throws -> [PumpCallout] {
    guard Asset.validAddress(mint, chain: "solana"), payload.count <= 100_000 else {
      throw Failure.unreadablePage
    }
    let page = try JSONDecoder().decode(Page.self, from: payload)
    var seen: Set<UUID> = []
    return page.posts.compactMap { post in
      let text = post.text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty, seen.insert(post.id).inserted else { return nil }
      var link = URLComponents(url: coinURL(mint: mint), resolvingAgainstBaseURL: false)
      link?.queryItems = [URLQueryItem(name: "highlight_callout", value: post.id.uuidString.lowercased())]
      let postedAt = post.timestamp.flatMap { value in
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
          ?? (try? Date.ISO8601FormatStyle().parse(value))
      }
      return PumpCallout(id: post.id, author: post.author, text: String(text.prefix(2_500)),
        postedAt: postedAt, url: link?.url ?? coinURL(mint: mint))
    }
  }

  private static let readPage = #"""
    (() => {
      function read() {
        if (location.origin !== "https://pump.fun" || location.pathname !== "/coin/" + mint) return "loading";
        if (document.readyState === "loading") return "loading";
        const visible = node => node.getClientRects().length > 0;
        const buttons = [...document.querySelectorAll('button,[role="checkbox"]')];
        if (buttons.some(node => visible(node) && node.textContent.trim() === "Agree and continue"))
          return "setupRequired";
        const tab = buttons.find(node => node.getAttribute("role") === "tab" &&
          node.textContent.trim() === "Callouts" && visible(node));
        if (!tab) return "loading";
        if (tab.getAttribute("aria-selected") !== "true") {
          tab.click();
          return "loading";
        }
        const panel = document.getElementById(tab.getAttribute("aria-controls"));
        if (!panel || !visible(panel)) return "loading";
        const list = panel.querySelector('[aria-label="Callouts for this coin"]');
        const cards = list ? [...list.querySelectorAll('li[data-callout-id]')].slice(0, 20) : [];
        if (!cards.length) {
          return /\b(no callouts|no results|no posts)\b/i.test(panel.innerText)
            ? JSON.stringify({posts: []}) : "loading";
        }
        const posts = cards.flatMap(card => {
          const article = card.querySelector('article[data-testid="coin-callouts-feed-card"]');
          const text = article?.querySelector('[data-testid="callout-note"]')?.textContent?.trim();
          if (!text) return [];
          const author = [...article.querySelectorAll('a[href^="/profile/"]')]
            .map(link => link.textContent.trim()).find(Boolean) || "Pumpfun trader";
          return [{id: card.dataset.calloutId, author: author.slice(0, 80), text: text.slice(0, 2500),
            timestamp: article.querySelector("time[datetime]")?.getAttribute("datetime") ?? null}];
        });
        return JSON.stringify({posts});
      }
      let attempts = 0;
      const timer = setInterval(() => {
        const value = read();
        if (value !== "loading") {
          window.webkit.messageHandlers.trigCallouts.postMessage(value);
          clearInterval(timer);
        } else if (++attempts >= 80) clearInterval(timer);
      }, 350);
    })();
    """#
}

@MainActor
private final class CoinNavigation: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
  let url: URL
  private(set) var failed = false
  private(set) var result: Result<Data, PumpCalloutsClient.Failure>?

  init(url: URL) {
    self.url = url
  }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
    guard let frame = action.targetFrame, let target = action.request.url else { return .cancel }
    if !frame.isMainFrame { return target.scheme == "https" || target.scheme == "about" ? .allow : .cancel }
    return target.scheme == url.scheme && target.host == url.host && target.path == url.path ? .allow : .cancel
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    remember(error)
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    remember(error)
  }

  private func remember(_ error: Error) {
    let error = error as NSError
    if error.domain != NSURLErrorDomain || error.code != NSURLErrorCancelled { failed = true }
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard message.frameInfo.isMainFrame, let source = message.frameInfo.request.url,
      source.scheme == url.scheme, source.host == url.host, source.path == url.path,
      result == nil, let value = message.body as? String
    else { return }
    if value == "setupRequired" { result = .failure(.setupRequired) }
    else { result = .success(Data(value.utf8)) }
  }
}
