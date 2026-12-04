import SwiftUI

struct PumpCalloutsSection: View {
  private struct Request: Equatable {
    var revision = UUID()
    var more = false
  }

  private struct Scope: Equatable {
    let wallet: String?
    let request: Request
  }

  let asset: Asset
  @Environment(ConnectionStore.self) private var connections
  @Environment(PortfolioStore.self) private var portfolio
  @Environment(\.openWorkspaceSettings) private var openSettings
  @State private var expanded = true
  @State private var posts: [PumpCallout]?
  @State private var nextPage: Int?
  @State private var error: String?
  @State private var readWallet: String?
  @State private var loading = false
  @State private var activeRead: UUID?
  @State private var completedPagingRequest: UUID?
  @State private var request = Request()

  private var wallet: String? { connections.pump.profile?.wallet }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ContextSourceHeader(title: "Pumpfun holder callouts", artwork: "pumpfun", expanded: $expanded)
        .padding(.horizontal, 14).padding(.vertical, 5)
      if expanded {
        Divider().padding(.horizontal, 14)
        if readWallet == wallet, posts?.isEmpty == false || nextPage != nil {
          ScrollView { content }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityLabel("Pumpfun callouts list")
        } else {
          content
        }
      }
    }
    .task(id: expanded ? Scope(wallet: wallet, request: request) : nil) {
      if expanded { await load(request) }
    }
  }

  private var content: some View {
    LazyVStack(alignment: .leading, spacing: 8) {
      if wallet == nil && !portfolio.isRestoringConnections {
        Button("Connect Pumpfun…") { openSettings(.connections) }.buttonStyle(.link)
      } else if let posts, readWallet == wallet {
        if posts.isEmpty {
          Text("No Pumpfun callouts found for \(asset.symbol).").foregroundStyle(.secondary)
        } else {
          ForEach(posts) { post in
            if post.id != posts.first?.id { Divider() }
            postRow(post)
          }
        }
        if let error { Text(error).foregroundStyle(.secondary) }
        if nextPage != nil {
          Button(loading ? "Loading more…" : "Load more") { request = Request(more: true) }
            .buttonStyle(.link).disabled(loading)
            .accessibilityLabel("Load more Pumpfun callouts")
        }
      } else if let error, readWallet == wallet {
        Text(error).foregroundStyle(.secondary)
        Button("Retry") { request = Request() }.buttonStyle(.link)
      } else {
        HStack(spacing: 7) {
          ProgressView().controlSize(.mini)
          Text(wallet == nil ? "Restoring Pumpfun session…" : "Loading holder callouts…")
            .foregroundStyle(.secondary)
        }
      }
      Link(destination: PumpCalloutsClient.coinURL(mint: asset.id)) {
        Label("Open in Pumpfun", systemImage: "arrow.up.right").font(AppTypography.caption)
      }
    }
    .font(AppTypography.callout)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.leading, 24).padding(.trailing, 14).padding(.vertical, 8)
  }

  private func postRow(_ post: PumpCallout) -> some View {
    ContextPostExcerpt(author: post.author, text: post.text, postedAt: post.postedAt,
      sourceURL: post.url, sourceHelp: "Open this callout in Pumpfun",
      position: post.position.map { ContextPostPosition(pump: $0, asset: asset) })
  }

  private func load(_ request: Request) async {
    guard let wallet else {
      readWallet = nil
      posts = nil
      nextPage = nil
      error = nil
      return
    }
    let firstPage = readWallet != wallet || posts == nil
    let pageNumber: Int
    if firstPage {
      readWallet = wallet
      posts = nil
      nextPage = nil
      pageNumber = 0
    } else {
      guard request.more, request.revision != completedPagingRequest, let nextPage else { return }
      pageNumber = nextPage
    }
    error = nil
    loading = true
    let read = UUID()
    activeRead = read
    defer { if activeRead == read { loading = false } }
    do {
      let result = try await PumpCalloutsClient().read(
        mint: asset.id, in: connections.pump, wallet: wallet, page: pageNumber,
        excluding: Set(posts?.map(\.id) ?? []))
      try Task.checkCancellation()
      guard activeRead == read, self.wallet == wallet else { return }
      posts = (posts ?? []) + result.posts
      nextPage = result.nextPage
      if !firstPage { completedPagingRequest = request.revision }
    } catch {
      guard !Task.isCancelled, activeRead == read, self.wallet == wallet else { return }
      if !firstPage { completedPagingRequest = request.revision }
      self.error = (error as? ConnectionFailure)?.message ?? (error as? PumpCalloutsClient.Failure)?.errorDescription
        ?? "Couldn’t reach Pumpfun. Try again."
    }
  }
}
