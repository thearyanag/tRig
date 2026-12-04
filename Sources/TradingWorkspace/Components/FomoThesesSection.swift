import SwiftUI

struct FomoThesesSection: View {
  private struct Request: Equatable {
    let wallet: String?
    let revision: UUID
  }

  let asset: Asset
  @Environment(ConnectionStore.self) private var connections
  @Environment(PortfolioStore.self) private var portfolio
  @Environment(\.openWorkspaceSettings) private var openSettings
  @State private var expanded = true
  @State private var posts: [FomoThesis]?
  @State private var error: String?
  @State private var readWallet: String?
  @State private var revision = UUID()

  private var wallet: String? { connections.fomo.profile?.wallet }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ContextSourceHeader(title: "Fomo theses", icon: "text.bubble", expanded: $expanded)
        .padding(.horizontal, 14).padding(.vertical, 5)
      if expanded {
        Divider().padding(.horizontal, 14)
        content
      }
    }
    .task(id: expanded ? Request(wallet: wallet, revision: revision) : nil) {
      if expanded { await load() }
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 8) {
      if wallet == nil && !portfolio.isRestoringConnections {
        Button("Connect Fomo…") { openSettings(.connections) }.buttonStyle(.link)
      } else if let posts, readWallet == wallet {
        if posts.isEmpty {
          Text("No Fomo theses found for \(asset.symbol).").foregroundStyle(.secondary)
        } else {
          ForEach(posts.prefix(2)) { post in
            if post.id != posts.first?.id { Divider() }
            ContextPostExcerpt(author: post.author, text: post.text, postedAt: post.postedAt)
          }
        }
      } else if let error, readWallet == wallet {
        Text(error).foregroundStyle(.secondary)
        Button("Retry") { revision = UUID() }.buttonStyle(.link)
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
    do {
      let result = try await FomoThesesClient(session: connections.fomo).read(mint: asset.id, wallet: wallet)
      try Task.checkCancellation()
      posts = result
    } catch {
      guard !Task.isCancelled, self.wallet == wallet else { return }
      self.error = (error as? ConnectionFailure)?.message ?? "Couldn’t read Fomo theses. Try again."
    }
  }
}
