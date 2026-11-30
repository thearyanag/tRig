import SwiftUI

struct ConfirmationSheet<Content: View, Actions: View>: View {
  let title: String
  let subtitle: String
  let icon: String
  var dismissTitle = "Cancel"
  var busy = false
  let dismiss: () -> Void
  @ViewBuilder let content: () -> Content
  @ViewBuilder let actions: () -> Actions

  var body: some View {
    VStack(spacing: 0) {
      ConfirmationHeading(title: title, subtitle: subtitle, icon: icon)
        .padding(.horizontal, 22).padding(.vertical, 16)
        .background { WorkspaceChrome(region: .toolbar) }
      Divider()
      ViewThatFits(in: .vertical) {
        details.fixedSize(horizontal: false, vertical: true)
        ScrollView { details }.scrollBounceBehavior(.basedOnSize)
      }
      .frame(maxHeight: 478)
      Divider()
      ConfirmationActions(dismissTitle: dismissTitle, busy: busy, dismiss: dismiss, actions: actions)
        .padding(.horizontal, 22).padding(.vertical, 12)
        .background(TerminalStyle.panel)
    }
    .frame(width: 480)
    .background(TerminalStyle.canvas)
    .preferredColorScheme(.dark)
    .font(AppTypography.callout)
    .interactiveDismissDisabled(busy)
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 12, content: content)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 22).padding(.vertical, 18)
  }
}

struct ConfirmationHeading: View {
  let title: String
  let subtitle: String
  let icon: String

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(Color(red: 0.61, green: 0.72, blue: 1))
        .frame(width: 38, height: 38)
        .background(TerminalStyle.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 11))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(AppTypography.title2Semibold).accessibilityAddTraits(.isHeader)
        if !subtitle.isEmpty {
          Text(subtitle).font(AppTypography.caption).foregroundStyle(.secondary)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
  }
}

struct ConfirmationActions<Actions: View>: View {
  var dismissTitle = "Cancel"
  var busy = false
  let dismiss: () -> Void
  @ViewBuilder let actions: () -> Actions

  var body: some View {
    HStack(spacing: 10) {
      Spacer(minLength: 0)
      Button(role: .cancel, action: dismiss) {
        Text(dismissTitle).font(AppTypography.calloutMedium)
          .padding(.horizontal, 14).frame(height: 34)
      }
      .buttonStyle(TerminalControlStyle(glass: .init(cornerRadius: 9)))
      .keyboardShortcut(.cancelAction)
      .disabled(busy)
      actions()
    }
    .terminalGlassGroup()
  }
}

struct ConfirmationButton: View {
  let title: String
  var role: ButtonRole? = nil
  let action: () -> Void

  var body: some View {
    Button(role: role, action: action) {
      Text(title).font(AppTypography.calloutMedium)
        .padding(.horizontal, 14).frame(minHeight: 34)
    }
    .buttonStyle(role == .destructive
      ? TerminalControlStyle(fill: TerminalStyle.sell, foreground: .white,
        border: TerminalStyle.sell, glass: .init(tint: TerminalStyle.sell, cornerRadius: 9))
      : TerminalControlStyle.primary)
  }
}

struct ConfirmationDetails<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 9, content: content)
      .walletCard(padding: 14)
  }
}

struct ConfirmationRow: View {
  let title: String
  let value: String

  init(_ title: String, _ value: String) {
    self.title = title
    self.value = value
  }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(title).foregroundStyle(.secondary)
      Spacer(minLength: 4)
      Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        .textSelection(.enabled)
    }
    .accessibilityElement(children: .combine)
  }
}

struct ConfirmationMetric: View {
  let title: String
  let value: String

  init(_ title: String, _ value: String) {
    self.title = title
    self.value = value
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(AppTypography.caption).foregroundStyle(.secondary)
      Text(value).font(AppTypography.headline).monospacedDigit().textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

struct ConfirmationAddress: View {
  let title: String
  let value: String

  init(_ title: String, _ value: String) {
    self.title = title
    self.value = value
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(AppTypography.caption).foregroundStyle(.secondary)
      Text(verbatim: value).font(.system(size: 11, design: .monospaced))
        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
}

struct ConfirmationNote: View {
  let text: String
  var warning = false

  var body: some View {
    Label {
      Text(text).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: warning ? "exclamationmark.circle" : "info.circle")
        .accessibilityHidden(true)
    }
    .font(AppTypography.callout)
    .foregroundStyle(warning ? Color.orange : .secondary)
  }
}
