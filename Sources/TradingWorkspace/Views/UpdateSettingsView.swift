import AppKit
import SwiftUI

struct UpdateSettingsView: View {
  @Environment(AppUpdateStore.self) private var updates

  private var version: String {
    let info = Bundle.main.infoDictionary ?? [:]
    let version = info["CFBundleShortVersionString"] as? String ?? "Development"
    let build = info["CFBundleVersion"] as? String
    return build.map { "Version \(version) · Build \($0)" } ?? version
  }

  private var lastChecked: String? {
    updates.lastChecked.map { date in
      if Calendar.current.isDateInToday(date) {
        return "Last checked today at " + date.formatted(date: .omitted, time: .shortened)
      }
      return "Last checked " + date.formatted(date: .abbreviated, time: .omitted)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("Updates").font(AppTypography.font(size: 22, weight: .semibold))
        .accessibilityAddTraits(.isHeader)
      HStack(spacing: 12) {
        Image(nsImage: NSApplication.shared.applicationIconImage)
          .resizable().interpolation(.high).scaledToFit()
          .frame(width: 56, height: 56)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text("tRig").font(AppTypography.font(size: 18, weight: .semibold))
          Text(version).font(AppTypography.caption).foregroundStyle(.secondary)
          if let lastChecked {
            Text(lastChecked).font(AppTypography.caption).foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 8)
        Button { updates.check() } label: {
          Text("Check for Updates…").settingsActionLabel()
        }
        .buttonStyle(TerminalControlStyle.primary)
        .disabled(!updates.canCheck)
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(TerminalStyle.panel, in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(TerminalStyle.border))

      VStack(spacing: 0) {
        Toggle(isOn: Binding(get: { updates.automaticChecks }, set: { updates.setAutomaticChecks($0) })) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Check automatically").font(AppTypography.calloutMedium)
            Text("Look for new versions in the background.")
              .font(AppTypography.caption).foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!updates.available)
        .padding(16)
        Divider().padding(.horizontal, 16)
        Toggle(isOn: Binding(get: { updates.automaticDownloads }, set: { updates.setAutomaticDownloads($0) })) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Download and install").font(AppTypography.calloutMedium)
            Text("Install downloaded updates when you quit tRig.")
              .font(AppTypography.caption).foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!updates.available || !updates.automaticChecks)
        .padding(16)
      }
      .toggleStyle(.switch).controlSize(.small).tint(TerminalStyle.accent)
      .background(TerminalStyle.panel, in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(TerminalStyle.border))

      if updates.waitingToInstall {
        Label("Ready to install after the current wallet or research task finishes.", systemImage: "clock")
          .font(AppTypography.caption).foregroundStyle(.secondary)
      }
      if !updates.available {
        Text("Update checks are available in installed releases.")
          .font(AppTypography.caption).foregroundStyle(.secondary)
      }
    }
  }
}
