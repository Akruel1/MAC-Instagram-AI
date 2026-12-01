import SwiftUI
import DesignSystem
import Core

public struct RootView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 188, ideal: StudioSpace.sidebarWidth, max: 248)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .studioWorkspaceBackground()
        }
        .navigationSplitViewStyle(.balanced)
        .background(StudioPalette(scheme: colorScheme, contrast: colorSchemeContrast).bgBase)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                StudioIconButton("Command Palette (⌘K)", systemImage: "magnifyingglass") {
                    model.commandPalettePresented = true
                }
                .keyboardShortcut("k", modifiers: .command)
            }
        }
        .navigationTitle(model.selectedWorkspace.title)
        .sheet(isPresented: $model.commandPalettePresented) {
            CommandPaletteView(model: model)
        }
        .sheet(isPresented: $model.diagnosticsPresented) {
            DiagnosticsSheet(model: model)
        }
        .sheet(isPresented: $model.claudeSetupPresented) {
            ClaudeSetupSheet(model: model)
        }
        .sheet(isPresented: $model.donatePresented) {
            DonateSheet()
        }
        .sheet(isPresented: $model.showDisplayNamePrompt) {
            DisplayNamePrompt(model: model)
        }
        .sheet(item: $model.pendingApproval) { pending in
            ApprovalSheet(pending: pending) { decision in
                Task { await model.services.resolveApproval(id: pending.id, decision: decision) }
            }
            .id(pending.id)
        }
        .sheet(isPresented: $model.showOnboarding) {
            OnboardingView(model: model)
                .frame(minWidth: 760, minHeight: 520)
        }
        .alert(
            model.lastError == FeaturePolicy.studioComingSoonMessage ? "Studio" : "Notice",
            isPresented: Binding(
                get: { model.lastError != nil },
                set: { if !$0 { model.lastError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .frame(minWidth: StudioSpace.windowMinWidth, minHeight: StudioSpace.windowMinHeight)
        .studioPaletteEnvironment()
    }

    @ViewBuilder
    private var detail: some View {
        switch model.selectedWorkspace {
        case .overview:
            OverviewView(model: model)
        case .analytics:
            AnalyticsView(model: model)
        case .studio:
            // Studio implementation retained for future versions; navigation is gated by FeaturePolicy.
            ComingSoonWorkspaceView(title: "Studio", message: FeaturePolicy.studioComingSoonMessage)
        case .assistant:
            AssistantView(model: model)
        case .integrations:
            IntegrationsView(model: model)
        }
    }
}

private struct ComingSoonWorkspaceView: View {
    let title: String
    let message: String

    var body: some View {
        ContentColumn {
            VStack(alignment: .leading, spacing: StudioSpace.sm) {
                WorkspaceHeader(title: title)
                StudioStatusPill("Coming soon")
                Text(message)
                    .font(StudioType.body)
            }
        }
    }
}

struct DiagnosticsSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        StudioShellSheet(title: "Diagnostics") {
            ScrollView {
                VStack(alignment: .leading, spacing: StudioSpace.xs) {
                    valueRow("Database", model.diagnostics.databasePath)
                    valueRow("macOS", model.diagnostics.system.macOSVersion)
                    valueRow("Architecture", model.diagnostics.system.architecture)
                    valueRow(
                        "Hermes",
                        model.diagnostics.hermes.installed
                            ? (model.diagnostics.hermes.version ?? "Installed")
                            : "Not installed"
                    )
                    Divider()
                    StudioSectionHeader("Tools")
                    ForEach(model.diagnostics.system.dependencies, id: \.id) { dependency in
                        valueRow(
                            dependency.displayName,
                            dependency.available ? (dependency.path ?? "Available") : "Missing"
                        )
                    }
                }
            }
        } actions: {
            StudioToolbarButton("Done", isPrimary: true) { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .frame(width: 520, height: 400)
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        StudioSettingsRow(title) {
            Text(value)
                .font(StudioType.mono)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ClaudeSetupSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.studioPalette) private var palette
    @FocusState private var isKeyFocused: Bool
    @State private var saveError: String?

    var body: some View {
        StudioShellSheet(title: "Connect Claude") {
            Text("Your API key is stored in the macOS Keychain on this Mac.")
                .font(StudioType.body)
                .foregroundStyle(palette.textSecondary)
            SecureField("Anthropic API key", text: $model.claudeAPIKeyDraft)
                .textFieldStyle(.roundedBorder)
                .focused($isKeyFocused)
            if let saveError {
                StudioInlineStatus(saveError, kind: .danger)
            }
        } actions: {
            StudioToolbarButton("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            StudioToolbarButton("Save", isPrimary: true) { save() }
                .keyboardShortcut(.defaultAction)
        }
        .frame(width: 440)
        .defaultFocus($isKeyFocused, true)
    }

    private func save() {
        model.saveClaudeAPIKey()
        if let error = model.lastError {
            saveError = error
            model.lastError = nil
        } else {
            dismiss()
        }
    }
}

private struct ApprovalSheet: View {
    let pending: UIApprovalBroker.PendingApproval
    let onResolve: (ApprovalDecision) -> Void
    @Environment(\.studioPalette) private var palette
    @State private var resolved = false

    var body: some View {
        StudioShellSheet(title: "Approval required") {
            Text("\(pending.request.category) · \(pending.request.action)")
                .font(StudioType.callout)
                .foregroundStyle(palette.textPrimary)
            Text(pending.request.summary)
                .font(StudioType.body)
                .foregroundStyle(palette.textSecondary)
            if !pending.request.details.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: StudioSpace.xs) {
                        ForEach(pending.request.details.keys.sorted(), id: \.self) { label in
                            StudioSettingsRow(label) {
                                Text(pending.request.details[label, default: ""])
                                    .font(StudioType.mono)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
            }
        } actions: {
            StudioToolbarButton("Deny", isEnabled: !resolved) { resolve(.denied) }
                .keyboardShortcut(.cancelAction)
            StudioToolbarButton("Approve", isPrimary: true, isEnabled: !resolved) { resolve(.approved) }
        }
        .frame(width: 440)
        .interactiveDismissDisabled()
        .onDisappear {
            if !resolved { onResolve(.denied) }
        }
    }

    private func resolve(_ decision: ApprovalDecision) {
        guard !resolved else { return }
        resolved = true
        // The broker publishes the next request after resolving the current one.
        onResolve(decision)
    }
}

private struct StudioShellSheet<Content: View, Actions: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.md) {
            StudioSectionHeader(title)
            content()
            Divider()
            HStack(spacing: StudioSpace.xs) {
                Spacer()
                actions()
            }
        }
        .padding(StudioSpace.lg)
        .studioGlassSurface(cornerRadius: 0)
        .studioPaletteEnvironment()
    }
}
