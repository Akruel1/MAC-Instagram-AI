import SwiftUI
import DesignSystem
import Core

enum SidebarVersionLabel {
    static func value(from infoDictionary: [String: Any]) -> String? {
        guard let version = infoDictionary["CFBundleShortVersionString"] as? String,
              !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return version
    }
}

struct SidebarView: View {
    @Bindable var model: AppModel
    @Environment(\.studioPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.vertical, StudioSpace.lg)

            VStack(spacing: StudioSpace.xxs) {
                ForEach(AppModel.Workspace.allCases) { workspace in
                    StudioSidebarItem(
                        title: workspace.title,
                        systemImage: workspace.systemImage,
                        isSelected: model.selectedWorkspace == workspace,
                        isEnabled: workspace.isEnabled,
                        disabledBadge: workspace == .studio ? "Coming soon" : "Unavailable"
                    ) {
                        model.select(workspace)
                    }
                    .help(workspace.isEnabled ? workspace.title : FeaturePolicy.studioComingSoonMessage)
                }
            }
            .padding(.horizontal, StudioSpace.xs)

            Spacer(minLength: StudioSpace.md)

            footer
                .padding(.bottom, StudioSpace.sm)

            DonateButton {
                model.donatePresented = true
            }
            .padding(.horizontal, StudioSpace.sm)

            if let version = SidebarVersionLabel.value(from: Bundle.main.infoDictionary ?? [:]) {
                Text("v\(version)")
                    .font(StudioType.caption)
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, StudioSpace.md)
                    .padding(.top, StudioSpace.xs)
                    .accessibilityLabel("Version \(version)")
            }
        }
        .padding(.bottom, StudioSpace.sm)
        .frame(maxWidth: .infinity)
        .studioGlassSurface(.sidebar, cornerRadius: 0)
    }

    private var brand: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "camera.aperture")
                .font(StudioType.headline)
                .foregroundStyle(palette.accent)
                .frame(width: StudioSpace.navigationRowMinHeight, height: StudioSpace.navigationRowMinHeight)
                .studioGlassSurface(.emphasized, cornerRadius: StudioRadius.control)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Instagram AI Studio")
                    .font(StudioType.callout.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text(model.displayName)
                    .font(StudioType.caption)
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
                    .accessibilityLabel("Display name \(model.displayName)")
            }
        }
        .padding(.horizontal, StudioSpace.md)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.horizontal, StudioSpace.sm)
            VStack(alignment: .leading, spacing: 5) {
                footerLine("Claude", model.features.claudeConfigured ? "Connected" : "Optional")
                footerLine(
                    "Instagram",
                    model.linkedAccount.tokenExpired
                        ? "Reconnect"
                        : (model.instagramConnected ? "Connected" : "Optional")
                )
                footerLine("FFmpeg", model.features.ffmpegAvailable ? "Ready" : "Missing")
            }
            .padding(.horizontal, StudioSpace.md)
        }
    }

    private func footerLine(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(StudioType.captionEmphasis)
                .foregroundStyle(palette.textTertiary)
            Spacer()
            Text(value)
                .font(StudioType.captionEmphasis)
                .foregroundStyle(palette.textSecondary)
        }
    }
}
