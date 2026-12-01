import SwiftUI
import DesignSystem
import Persistence

struct OnboardingView: View {
    private enum Step: Int, CaseIterable {
        case profile, localData, accounts, ready

        var title: String {
            switch self {
            case .profile: return "What should we call you?"
            case .localData: return "Data and privacy"
            case .accounts: return "Connect your accounts"
            case .ready: return "You’re ready to work"
            }
        }

        var subtitle: String {
            switch self {
            case .profile: return "Your display name appears in the sidebar and stays on this Mac."
            case .localData: return "Instagram metrics are saved locally. Assistant sends requests to Claude when you use it."
            case .accounts: return "Connect Claude for Assistant and Instagram to sync your metrics."
            case .ready: return "You can finish setting up accounts in Settings and review local tools in Integrations."
            }
        }
    }

    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.studioPalette) private var palette
    @FocusState private var isNameFocused: Bool
    @State private var step = Step.profile
    @State private var showClaude = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.lg) {
            HStack {
                Text("Instagram AI Studio")
                    .font(StudioType.headline)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                StudioToolbarButton("Skip for now") { finish() }
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: StudioSpace.md) {
                    StudioSectionLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
                    WorkspaceHeader(title: step.title, status: step.subtitle)
                    stepBody
                    if let errorMessage {
                        StudioInlineStatus(errorMessage, kind: .danger)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            HStack(spacing: StudioSpace.xs) {
                if let previous = Step(rawValue: step.rawValue - 1) {
                    StudioToolbarButton("Back", systemImage: "chevron.left") { move(to: previous) }
                }
                Spacer()
                StudioToolbarButton(step == .ready ? "Get started" : "Continue", isPrimary: true, isEnabled: canAdvance) {
                    advance()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(StudioSpace.lg)
        .frame(minWidth: 580, idealWidth: 700, minHeight: 480)
        .background(palette.bgBase)
        .studioPaletteEnvironment()
        .sheet(isPresented: $showClaude) {
            ClaudeSetupSheet(model: model)
        }
        .defaultFocus($isNameFocused, true)
    }

    private var canAdvance: Bool {
        step != .profile || DisplayNamePolicy.sanitize(model.displayNameDraft) != nil
    }

    @ViewBuilder
    private var stepBody: some View {
        switch step {
        case .profile:
            StudioSettingsRow("Display name", subtitle: "You can change it later in Settings.") {
                TextField("Display name", text: $model.displayNameDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                    .focused($isNameFocused)
                    .onChange(of: model.displayNameDraft) { _, value in
                        if value.count > DisplayNamePolicy.maxLength {
                            model.displayNameDraft = String(value.prefix(DisplayNamePolicy.maxLength))
                        }
                    }
            }
        case .localData:
            StudioSectionHeader("API keys", subtitle: "Stored in the macOS Keychain.")
            StudioSectionHeader("Local tools", subtitle: "Check FFmpeg availability in Integrations. Studio is coming soon.")
        case .accounts:
            StudioIntegrationRow(
                "FFmpeg",
                subtitle: "Optional local video tooling",
                systemImage: "film"
            ) {
                StudioInlineStatus(
                    model.features.ffmpegAvailable ? "Detected" : "Missing",
                    kind: model.features.ffmpegAvailable ? .success : .neutral
                )
            }
            StudioIntegrationRow("Claude", subtitle: "Assistant", systemImage: "bubble.left.and.bubble.right") {
                if model.features.claudeConfigured {
                    StudioInlineStatus("Connected", kind: .success)
                } else {
                    StudioToolbarButton("Connect Claude") { showClaude = true }
                }
            }
            StudioIntegrationRow("Instagram", subtitle: instagramDetail, systemImage: "camera") {
                if model.instagramConnectBusy {
                    StudioInlineStatus("Waiting for browser…", kind: .neutral)
                } else if model.instagramConnected {
                    StudioInlineStatus("Connected", kind: .success)
                } else {
                    StudioToolbarButton(
                        model.linkedAccount.tokenExpired ? "Reconnect Instagram" : "Connect Instagram",
                        isPrimary: true
                    ) {
                        errorMessage = nil
                        Task {
                            await model.beginInstagramConnect()
                            captureError()
                        }
                    }
                }
            }
        case .ready:
            EmptyView()
        }
    }

    private var instagramDetail: String {
        if model.linkedAccount.tokenExpired { return "Previous access expired" }
        return model.linkedAccount.username.map { "@\($0)" } ?? "Sync observed account metrics"
    }

    private func move(to destination: Step) {
        step = destination
        errorMessage = nil
        isNameFocused = step == .profile
    }

    private func advance() {
        if step == .profile {
            model.saveDisplayNameFromDraft()
            guard !captureError(), model.services.hasConfiguredDisplayName() else { return }
        }
        if let next = Step(rawValue: step.rawValue + 1) {
            move(to: next)
        } else {
            finish(openOverview: true)
        }
    }

    private func finish(openOverview: Bool = false) {
        model.completeOnboarding()
        guard !captureError() else { return }
        if openOverview { model.select(.overview) }
        dismiss()
    }

    @discardableResult
    private func captureError() -> Bool {
        guard let error = model.lastError else { return false }
        errorMessage = error
        model.lastError = nil
        return true
    }
}
