import SwiftUI
import DesignSystem
import Persistence

public struct SettingsView: View {
    private static let releasesURL = URL(string: "https://github.com/akruel1/MAC-Instagram-AI/releases")!

    private enum Sheet: String, Identifiable {
        case claude, diagnostics, donate, onboarding

        var id: String { rawValue }
    }

    @Bindable var model: AppModel
    @AppStorage("ui.appearance") private var appearanceRaw = "system"
    @EnvironmentObject private var updateManager: UpdateManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var sheet: Sheet?
    @State private var instagramError: String?

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        ContentColumn(maxWidth: 620) {
            VStack(alignment: .leading, spacing: StudioSpace.md) {
                settingsPanel { general }
                settingsPanel { accounts }
                settingsPanel { softwareUpdates }
                settingsPanel { diagnosticsAndSupport }
            }
        }
        .frame(minWidth: 520, idealWidth: 640, minHeight: 500, idealHeight: 620)
        .studioGlassSurface(.sidebar, cornerRadius: 0)
        .sheet(item: $sheet) { destination in
            switch destination {
            case .claude:
                ClaudeSetupSheet(model: model)
            case .diagnostics:
                DiagnosticsSheet(model: model)
            case .donate:
                DonateSheet()
            case .onboarding:
                OnboardingView(model: model)
            }
        }
        .task {
            if model.features.claudeConfigured {
                await model.refreshClaudeModels()
            }
        }
        .studioPaletteEnvironment()
    }

    private var palette: StudioPalette {
        StudioPalette(scheme: colorScheme, contrast: colorSchemeContrast)
    }

    private func settingsPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(StudioSpace.md)
            .studioGlassSurface()
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            StudioSectionHeader("General")
            StudioSettingsRow("Display name", subtitle: "Shown in the sidebar.") {
                HStack(spacing: StudioSpace.xs) {
                    TextField("Display name", text: $model.displayNameDraft)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                        .onChange(of: model.displayNameDraft) { _, value in
                            if value.count > DisplayNamePolicy.maxLength {
                                model.displayNameDraft = String(value.prefix(DisplayNamePolicy.maxLength))
                            }
                        }
                    StudioToolbarButton("Save") { model.saveDisplayNameFromDraft() }
                }
            }
            StudioSettingsRow("Theme") {
                Picker("Theme", selection: $appearanceRaw) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
        }
    }

    private var accounts: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            StudioSectionHeader("Accounts")
            claude
            instagram
        }
    }

    private var claude: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xxs) {
            StudioSettingsRow("Claude", subtitle: model.features.claudeConfigured ? "API key in Keychain" : "API key required for Assistant") {
                if model.features.claudeConfigured {
                    StudioToolbarButton("Remove key") { model.clearClaude() }
                } else {
                    StudioToolbarButton("Add key…") { sheet = .claude }
                }
            }

            if model.features.claudeConfigured {
                StudioSettingsRow("Model catalog") {
                    StudioToolbarButton(
                        model.claudeModelsLoading ? "Loading…" : "Refresh catalog",
                        isEnabled: !model.claudeModelsLoading
                    ) {
                        Task { await model.refreshClaudeModels() }
                    }
                }

                if !model.claudeAvailableModels.isEmpty {
                    StudioSettingsRow("Preferred model") {
                        Picker("Preferred model", selection: Binding(
                            get: {
                                model.claudeAvailableModels.contains(model.claudePreferredModel)
                                    ? model.claudePreferredModel
                                    : (model.claudeAvailableModels.first ?? model.claudePreferredModel)
                            },
                            set: { model.setPreferredClaudeModel($0) }
                        )) {
                            ForEach(model.claudeAvailableModels, id: \.self) { id in
                                Text(id).tag(id)
                            }
                        }
                        .labelsHidden()
                    }
                }

                if let note = model.claudeModelsNote {
                    detail(note)
                } else if model.claudeAvailableModels.isEmpty {
                    detail("Refresh to load models available for this API key.")
                }
            }
        }
    }

    private var instagram: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xxs) {
            StudioSettingsRow("Instagram", subtitle: instagramAccount) {
                HStack(spacing: StudioSpace.xs) {
                    StudioStatusPill(instagramStatus, kind: instagramStatusKind)
                    StudioToolbarButton(instagramAction, isEnabled: !model.instagramConnectBusy) {
                        instagramError = nil
                        Task {
                            await model.beginInstagramConnect()
                            if let error = model.lastError {
                                instagramError = error
                                model.lastError = nil
                            }
                        }
                    }
                    if model.linkedAccount.authenticated {
                        StudioToolbarButton("Disconnect") { model.clearInstagram() }
                    }
                }
            }

            if let instagramError {
                StudioInlineStatus(instagramError, kind: .danger)
            }
            if !model.linkedAccount.permissions.isEmpty {
                detail("Permissions: \(model.linkedAccount.permissions.joined(separator: ", "))")
            } else if model.linkedAccount.authenticated {
                detail("Granted permissions will appear after the next reconnect.")
            }
        }
    }

    private var instagramAccount: String? {
        if let username = model.linkedAccount.username { return "@\(username)" }
        return model.linkedAccount.userID.map { "ID \($0)" }
    }

    private var instagramStatus: String {
        if model.isRestoringState { return "Checking saved session…" }
        if model.linkedAccount.tokenExpired { return "Reconnect required" }
        return model.linkedAccount.authenticated ? "Connected" : "Not connected"
    }

    private var instagramStatusKind: StudioStatusPill.Kind {
        if model.isRestoringState { return .neutral }
        if model.linkedAccount.tokenExpired { return .warning }
        return model.linkedAccount.authenticated ? .success : .neutral
    }

    private var instagramAction: String {
        if model.instagramConnectBusy { return "Waiting for browser…" }
        return model.linkedAccount.authenticated || model.linkedAccount.tokenExpired ? "Reconnect…" : "Connect…"
    }

    private var softwareUpdates: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            StudioSectionHeader("Software Updates")
            StudioSettingsRow("Current version") {
                Text(currentVersion)
                    .monospacedDigit()
            }
            StudioSettingsRow("Update channel") {
                Text("Stable")
            }
            StudioSettingsRow("Last checked") {
                if let date = updateManager.lastUpdateCheckDate {
                    Text(date, format: .dateTime.year().month().day().hour().minute())
                        .monospacedDigit()
                } else {
                    Text("Never")
                }
            }
            StudioSettingsRow("Automatically check for updates") {
                Toggle("Automatically check for updates", isOn: Binding(
                    get: { updateManager.automaticChecksEnabled },
                    set: { updateManager.setAutomaticChecksEnabled($0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(updateManager.state == .notConfigured
                    || (updateManager.state == .failed && !updateManager.canCheckForUpdates))
            }
            StudioSettingsRow("Update status") {
                StudioToolbarButton(
                    "Check for Updates",
                    isEnabled: updateManager.canCheckForUpdates && updateManager.state != .checking
                ) {
                    updateManager.checkForUpdates()
                }
            }
            updateStatus
            StudioSettingsRow("Manual download") {
                Link("Open GitHub Releases", destination: Self.releasesURL)
                    .buttonStyle(.bordered)
            }
        }
    }

    private var currentVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        switch (version, build) {
        case let (version?, build?): return "\(version) (build \(build))"
        case let (version?, nil): return version
        case let (nil, build?): return "Build \(build)"
        case (nil, nil): return "Unavailable"
        }
    }

    private var updateStatus: some View {
        switch updateManager.state {
        case .notConfigured:
            StudioInlineStatus("In-app update checks are not configured.", kind: .neutral)
        case .idle:
            StudioInlineStatus("Ready to check for updates.", kind: .neutral)
        case .checking:
            StudioInlineStatus("Checking for updates…", kind: .accent)
        case .updateAvailable:
            StudioInlineStatus("A software update is available.", kind: .accent)
        case .upToDate:
            StudioInlineStatus("You’re up to date.", kind: .success)
        case .noCompatibleUpdate:
            StudioInlineStatus("No compatible update was found.", kind: .neutral)
        case .failed:
            StudioInlineStatus("The update check failed.", kind: .danger)
        }
    }

    private var diagnosticsAndSupport: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            StudioSectionHeader("Diagnostics and Support")
            StudioSettingsRow("Diagnostics", subtitle: model.diagnostics.system.architecture) {
                StudioToolbarButton("Open diagnostics…") { sheet = .diagnostics }
            }
            Text(model.diagnostics.databasePath)
                .font(StudioType.mono)
                .foregroundStyle(palette.textSecondary)
                .textSelection(.enabled)
            StudioInlineStatus(
                model.features.ffmpegAvailable ? "FFmpeg detected" : "FFmpeg missing",
                kind: model.features.ffmpegAvailable ? .success : .neutral
            )
            StudioSettingsRow("Project support", subtitle: "Donations are optional.") {
                DonateButton { sheet = .donate }
                    .frame(width: 148)
            }
            StudioSettingsRow("Setup guide") {
                StudioToolbarButton("Show setup guide again") {
                    sheet = .onboarding
                }
            }
            StudioSettingsRow(
                "Privacy",
                subtitle: "Secrets stay in Keychain. Your display name and metrics stay on this Mac unless you sync Instagram or call Claude."
            ) { EmptyView() }
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(StudioType.caption)
            .foregroundStyle(palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
