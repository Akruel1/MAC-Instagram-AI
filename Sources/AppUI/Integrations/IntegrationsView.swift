import SwiftUI
import DesignSystem
import Dependencies

struct IntegrationsView: View {
    @Bindable var model: AppModel
    @Environment(\.studioPalette) private var palette
    @State private var isRefreshing = false
    @State private var isRunningPlan = false

    var body: some View {
        ContentColumn(maxWidth: StudioSpace.integrationsMaxWidth) {
            WorkspaceHeader(title: "Integrations") {
                StudioToolbarButton(
                    isRefreshing ? "Refreshing…" : "Refresh",
                    systemImage: "arrow.clockwise",
                    isEnabled: !isRefreshing && !isRunningPlan
                ) {
                    Task {
                        isRefreshing = true
                        defer { isRefreshing = false }
                        await model.loadIntegrations()
                    }
                }
            }

            VStack(alignment: .leading, spacing: StudioSpace.xl) {
                toolsSection
                sectionPanel { dependenciesSection }
                sectionPanel { mcpSection }
                sectionPanel { hermesSection }
            }
        }
    }

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            StudioSectionHeader("Local tools")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 280), spacing: StudioSpace.md, alignment: .top)],
                alignment: .leading,
                spacing: StudioSpace.md
            ) {
                sectionPanel {
                    toolRow("FFmpeg", id: "ffmpeg", available: model.features.ffmpegAvailable, purpose: "Required for Studio")
                }
                sectionPanel {
                    toolRow("Node", id: "node", available: model.features.nodeAvailable, purpose: "Optional for MCP and fixtures")
                }
                sectionPanel {
                    toolRow("Python", id: "python", available: model.features.pythonAvailable, purpose: "Optional tooling")
                }
                sectionPanel {
                    toolRow("ffprobe", id: "ffprobe", available: dependency("ffprobe")?.available == true, purpose: "Media inspection")
                }
            }
        }
    }

    private func sectionPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(StudioSpace.md)
            .studioGlassSurface()
    }

    private func dependency(_ id: String) -> DetectedDependency? {
        model.diagnostics.system.dependencies.first { $0.id == id }
    }

    private func toolRow(_ title: String, id: String, available: Bool, purpose: String) -> some View {
        let info = dependency(id)
        let details = [info?.version, info?.path].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 0) {
            StudioSettingsRow(title, subtitle: purpose) {
                StudioInlineStatus(available ? "Ready" : "Missing", kind: available ? .success : .neutral)
            }
            if !details.isEmpty {
                Text(details.joined(separator: " · "))
                    .font(StudioType.mono)
                    .foregroundStyle(palette.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var dependenciesSection: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            StudioSectionHeader("Installation plan")
            if let plan = model.dependencyPlan, !plan.steps.isEmpty {
                detail(plan.summary)
                ForEach(plan.steps, id: \.id) { step in
                    StudioSettingsRow(step.title, subtitle: step.rationale) {
                        Text(step.packageManager)
                            .font(StudioType.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                StudioToolbarButton(
                    isRunningPlan ? "Running plan…" : "Run plan…",
                    systemImage: "hammer",
                    isPrimary: true,
                    isEnabled: !isRefreshing && !isRunningPlan
                ) {
                    Task {
                        isRunningPlan = true
                        defer { isRunningPlan = false }
                        await model.runDependencyPlan()
                    }
                }
            } else {
                detail("No installation steps required.")
            }
        }
    }

    private var mcpSection: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            StudioSectionHeader("Reviewed MCP integrations")
            if model.mcpIntegrations.isEmpty {
                detail("No reviewed MCP integrations registered.")
            } else {
                ForEach(model.mcpIntegrations, id: \.id) { item in
                    VStack(alignment: .leading, spacing: 0) {
                        StudioSettingsRow(item.displayName, subtitle: "\(item.installationMethod) · \(item.version)") {
                            Menu("Manage") {
                                Button("Enable") { model.toggleMCP(id: item.id, enabled: true) }
                                Button("Disable") { model.toggleMCP(id: item.id, enabled: false) }
                            }
                            .accessibilityLabel("Manage \(item.displayName)")
                        }
                        detail(
                            item.requiredDependencies.isEmpty
                                ? "No additional dependencies"
                                : "Requires \(item.requiredDependencies.joined(separator: ", "))"
                        )
                    }
                }
            }
        }
    }

    private var hermesSection: some View {
        let installed = model.hermesStatus?.installed == true
        return StudioSettingsRow(
            "Hermes",
            subtitle: installed ? "The tool bridge is disabled in this build." : "Optional tool bridge"
        ) {
            StudioInlineStatus(installed ? "Detected" : "Missing", kind: installed ? .success : .neutral)
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(StudioType.body)
            .foregroundStyle(palette.textSecondary)
    }
}
