import SwiftUI
import WebKit

struct PumpCalloutsSection: View {
  private struct Request: Equatable {
    let wallet: String?
    let revision: UUID
  }

  let asset: Asset
  @Environment(ConnectionStore.self) private var connections
  @Environment(PortfolioStore.self) private var portfolio
  @Environment(\.openWorkspaceSettings) private var openSettings
  @State private var expanded = true
  @State private var posts: [PumpCallout]?
  @State private var error: String?
  @State private var readWallet: String?
  @State private var revision = UUID()
  @State private var page: WKWebView?

  private var wallet: String? { connections.pump.profile?.wallet }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ContextSourceHeader(title: "Pumpfun holder callouts", icon: "pill", expanded: $expanded)
        .padding(.horizontal, 14).padding(.vertical, 5)
      if expanded {
        Divider().padding(.horizontal, 14)
        content
      }
    }
    .background(alignment: .topLeading) {
      if let page {
        ConnectionWebSurface(webView: page)
          .frame(width: 1_280, height: 900)
          .fixedSize()
          .frame(width: 1, height: 1, alignment: .topLeading)
          .clipped()
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
    .task(id: expanded ? Request(wallet: wallet, revision: revision) : nil) {
      if expanded { await load() }
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 8) {
      if wallet == nil && !portfolio.isRestoringConnections {
        Button("Connect Pumpfun…") { openSettings(.connections) }.buttonStyle(.link)
      } else if let posts, readWallet == wallet {
        if posts.isEmpty {
          Text("No Pumpfun callouts found for \(asset.symbol).")
            .foregroundStyle(.secondary)
        } else {
          ForEach(posts.prefix(2)) { post in
            if post.id != posts.first?.id { Divider() }
            postRow(post)
          }
        }
      } else if let error, readWallet == wallet {
        Text(error).foregroundStyle(.secondary)
        Button("Retry") { revision = UUID() }.buttonStyle(.link)
      } else {
        HStack(spacing: 7) {
          ProgressView().controlSize(.mini)
          Text(wallet == nil ? "Restoring Pumpfun session…" : "Loading holder callouts…")
            .foregroundStyle(.secondary)
        }
      }
      Link(destination: PumpCalloutsClient.coinURL(mint: asset.id)) {
        Label("Open in Pumpfun", systemImage: "arrow.up.right")
          .font(AppTypography.caption)
      }
    }
    .font(AppTypography.callout)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.leading, 24).padding(.trailing, 14).padding(.vertical, 8)
  }

  private func postRow(_ post: PumpCallout) -> some View {
    Link(destination: post.url) {
      ContextPostExcerpt(author: post.author, text: post.text, postedAt: post.postedAt, showsLink: true)
    }
    .buttonStyle(.plain)
    .help("Open this callout in Pumpfun")
  }

  private func load() async {
    guard let wallet else {
      readWallet = nil
      posts = nil
      error = nil
      return
    }
    guard readWallet != wallet || posts == nil else { return }
    readWallet = wallet
    posts = nil
    error = nil
    let browser = PumpCalloutsClient.browser(in: connections.pump)
    page = browser
    defer { if page === browser { page = nil } }
    do {
      let result = try await PumpCalloutsClient().read(
        mint: asset.id, in: connections.pump, wallet: wallet, view: browser)
      try Task.checkCancellation()
      posts = result
    } catch {
      guard !Task.isCancelled, self.wallet == wallet else { return }
      self.error = (error as? ConnectionFailure)?.message ?? (error as? PumpCalloutsClient.Failure)?.errorDescription
        ?? "Couldn’t reach Pumpfun. Try again."
    }
  }
}
