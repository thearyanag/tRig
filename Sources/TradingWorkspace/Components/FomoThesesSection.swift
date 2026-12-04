import SwiftUI

struct FomoThesesSection: View {
  private struct Request: Equatable {
    var revision = UUID()
    var after: String?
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
  @State private var posts: [FomoThesis]?
  @State private var nextID: String?
  @State private var loadedCursors: Set<String> = []
  @State private var error: String?
  @State private var readWallet: String?
  @State private var loading = false
  @State private var activeRead: UUID?
  @State private var request = Request()

  private var wallet: String? { connections.fomo.profile?.wallet }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ContextSourceHeader(title: "Fomo theses", artwork: "fomo", expanded: $expanded)
        .padding(.horizontal, 14).padding(.vertical, 5)
      if expanded {
        Divider().padding(.horizontal, 14)
        if readWallet == wallet, posts?.isEmpty == false || nextID != nil {
          ScrollView { content }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityLabel("Fomo theses list")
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
        Button("Connect Fomo…") { openSettings(.connections) }.buttonStyle(.link)
      } else if let posts, readWallet == wallet {
        if posts.isEmpty {
          Text("No Fomo theses found for \(asset.symbol).").foregroundStyle(.secondary)
        } else {
          ForEach(posts) { post in
            if post.id != posts.first?.id { Divider() }
            ContextPostExcerpt(author: post.author, text: post.text, postedAt: post.postedAt,
              sourceURL: FomoThesesClient.tokenURL(mint: asset.id), sourceHelp: "Open theses in Fomo",
              position: post.position.map { ContextPostPosition(fomo: $0, symbol: asset.symbol) })
          }
        }
        if let error { Text(error).foregroundStyle(.secondary) }
        if let nextID {
          Button(loading ? "Loading more…" : "Load more") { request = Request(after: nextID) }
            .buttonStyle(.link).disabled(loading)
            .accessibilityLabel("Load more Fomo theses")
        }
      } else if let error, readWallet == wallet {
        Text(error).foregroundStyle(.secondary)
        Button("Retry") { request = Request() }.buttonStyle(.link)
      } else {
        HStack(spacing: 7) {
          ProgressView().controlSize(.mini)
          Text(wallet == nil ? "Restoring Fomo session…" : "Loading Fomo theses…")
            .foregroundStyle(.secondary)
        }
      }
      if wallet != nil {
        Link(destination: FomoThesesClient.tokenURL(mint: asset.id)) {
          Label("Open in Fomo", systemImage: "arrow.up.right").font(AppTypography.caption)
        }
      }
    }
    .font(AppTypography.callout)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.leading, 24).padding(.trailing, 14).padding(.vertical, 8)
  }

  private func load(_ request: Request) async {
    guard let wallet else {
      readWallet = nil
      posts = nil
      nextID = nil
      loadedCursors.removeAll()
      error = nil
      return
    }
    let firstPage = readWallet != wallet || posts == nil
    let cursor = firstPage ? nil : request.after
    guard firstPage || cursor != nil && cursor == nextID else { return }
    if firstPage {
      readWallet = wallet
      posts = nil
      nextID = nil
      loadedCursors.removeAll()
    }
    error = nil
    loading = true
    let read = UUID()
    activeRead = read
    defer { if activeRead == read { loading = false } }
    do {
      let page = try await FomoThesesClient(session: connections.fomo)
        .read(mint: asset.id, wallet: wallet, after: cursor)
      try Task.checkCancellation()
      guard activeRead == read, self.wallet == wallet else { return }
      var known = Set(posts?.map(\.id) ?? [])
      posts = (posts ?? []) + page.posts.filter { known.insert($0.id).inserted }
      if let cursor { loadedCursors.insert(cursor) }
      nextID = page.nextID.flatMap { loadedCursors.contains($0) ? nil : $0 }
    } catch {
      guard !Task.isCancelled, activeRead == read, self.wallet == wallet else { return }
      self.error = (error as? ConnectionFailure)?.message ?? "Couldn’t read Fomo theses. Try again."
    }
  }
}
