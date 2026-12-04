import SwiftUI

struct ContextSourceHeader: View {
  let title: String
  let artwork: String
  @Binding var expanded: Bool

  var body: some View {
    Button { expanded.toggle() } label: {
      HStack(spacing: 8) {
        OnboardingArtwork(name: artwork).frame(width: 20, height: 20)
          .accessibilityHidden(true)
        Text(title).font(AppTypography.headline)
        Spacer(minLength: 5)
        Image(systemName: expanded ? "chevron.down" : "chevron.right")
          .font(.system(size: 10, weight: .medium))
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      .frame(minHeight: 28)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityValue(expanded ? "Expanded" : "Collapsed")
  }
}

struct ContextPostExcerpt: View {
  let author: String
  let text: String
  let postedAt: Date?
  var sourceURL: URL?
  var sourceHelp = "Open source"
  var position: ContextPostPosition?

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let sourceURL {
        Link(destination: sourceURL) { excerpt }.buttonStyle(.plain).help(sourceHelp)
      } else {
        excerpt
      }
      if let position { ContextPositionDisclosure(position: position) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var excerpt: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        Text(verbatim: author).font(AppTypography.calloutMedium).lineLimit(1)
        if let postedAt {
          Text(postedAt, style: .relative).font(AppTypography.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        if sourceURL != nil {
          Image(systemName: "arrow.up.right").font(AppTypography.caption)
            .foregroundStyle(.blue).accessibilityHidden(true)
        }
      }
      Text(verbatim: text).font(AppTypography.callout).lineLimit(3)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .foregroundStyle(.primary)
    .contentShape(Rectangle())
  }
}
