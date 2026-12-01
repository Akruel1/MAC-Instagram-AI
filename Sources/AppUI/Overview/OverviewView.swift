import SwiftUI
import DesignSystem
import Instagram

public struct OverviewView: View {
    @Bindable var model: AppModel
    @Environment(\.studioPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var period = 7
    @State private var refreshRevision = 0
    @State private var refreshing = false
    @State private var snapshot: ReportSnapshot?

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        let request = reportRequest
        ContentColumn(maxWidth: StudioSpace.overviewMaxWidth) {
            workspaceHeader
            VStack(alignment: .leading, spacing: StudioSpace.xl) {
                if model.instagramConnected {
                    performance(request)
                } else {
                    instagramSetup
                }
                activitySection
                connectionsSection
                toolsFooter
            }
        }
        .task(id: request) {
            guard !Task.isCancelled else { return }
            guard let request else {
                snapshot = nil
                return
            }
            await loadReport(request)
        }
        .onChange(of: model.isRefreshing) { wasRefreshing, isRefreshing in
            if wasRefreshing && !isRefreshing {
                refreshRevision += 1
            }
        }
    }

    private var accountLabel: String? {
        model.linkedAccount.username.map { "@\($0)" }
            ?? model.linkedAccount.userID.map { "Account \($0)" }
    }

    private var isRefreshing: Bool {
        refreshing || model.isRefreshing || model.isLoadingOverview
    }

    private var workspaceHeader: some View {
        WorkspaceHeader(
            title: "Overview",
            status: model.instagramConnected ? (accountLabel ?? "Instagram connected") : model.readiness.label,
            statusColor: model.instagramConnected ? palette.success : readinessColor
        ) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpace.xs) {
                    if reportRequest != nil {
                        StudioDateRangePicker(selection: $period)
                            .frame(width: 154)
                    }
                    headerActions
                }
                VStack(alignment: .leading, spacing: StudioSpace.xs) {
                    headerActions
                    if reportRequest != nil {
                        StudioDateRangePicker(selection: $period)
                            .frame(maxWidth: 154)
                    }
                }
            }
        }
    }

    private var headerActions: some View {
        HStack(spacing: StudioSpace.xs) {
            StudioIconButton("Diagnostics", systemImage: "info.circle") {
                model.diagnosticsPresented = true
            }
            if isRefreshing && !reduceMotion {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: StudioSpace.iconButtonMinSize, height: StudioSpace.iconButtonMinSize)
                    .accessibilityLabel("Refreshing overview")
            } else {
                StudioIconButton(
                    isRefreshing ? "Refreshing overview" : "Refresh overview",
                    systemImage: "arrow.clockwise",
                    isEnabled: !isRefreshing,
                    action: refreshOverview
                )
            }
        }
    }

    private var readinessColor: Color {
        switch model.readiness {
        case .ready: return palette.success
        case .limited: return palette.warning
        case .needsSetup: return palette.accent
        }
    }

    private var instagramSetup: some View {
        let expired = model.linkedAccount.tokenExpired
        return StudioChartContainer(
            expired ? "Reconnect Instagram" : "Connect Instagram",
            detail: model.instagramConnectBusy
                ? "Finish signing in from your browser to return to Overview."
                : expired
                    ? "Your Instagram session expired. Sign in again to restore access."
                    : "Connect a professional account to see the Instagram metrics saved for it."
        ) {
            StudioToolbarButton(
                model.instagramConnectBusy ? "Waiting for Instagram…" : expired ? "Reconnect Instagram" : "Connect Instagram",
                systemImage: "camera",
                isPrimary: true,
                isEnabled: !model.instagramConnectBusy
            ) {
                Task { await model.beginInstagramConnect() }
            }
        }
    }

    private func performance(_ request: ReportRequest?) -> some View {
        VStack(alignment: .leading, spacing: StudioSpace.sm) {
            StudioSectionLabel("Performance")
            if let request {
                if let snapshot, snapshot.request == request {
                    switch snapshot.result {
                    case .success(let report) where report.accountId == request.accountID:
                        reportView(report)
                    case .success:
                        StudioFeedbackState(.error, title: "Report unavailable", detail: "The local report belongs to a different Instagram account.")
                    case .failure(let error):
                        StudioFeedbackState(.error, title: "Could not load the local report", detail: error.localizedDescription)
                    }
                } else {
                    StudioFeedbackState(.loading, title: "Loading performance", detail: "Reading saved Instagram observations.")
                }
            } else {
                StudioFeedbackState(
                    .empty,
                    title: "Instagram account details unavailable",
                    detail: model.linkedAccount.note
                )
            }

            StudioToolbarButton("Open Analytics", systemImage: "chart.xyaxis.line", isPrimary: true) {
                model.select(.analytics)
            }
        }
    }

    private func reportView(_ report: AnalyticsReport) -> some View {
        let cards = OverviewMetric.cards(from: report)

        return VStack(alignment: .leading, spacing: StudioSpace.sm) {
            VStack(alignment: .leading, spacing: StudioSpace.xxs) {
                Text("Observation window \(report.periodStart.formatted(date: .abbreviated, time: .omitted)) – \(report.periodEnd.formatted(date: .abbreviated, time: .omitted))")
                if let newest = cards.map(\.metric.observedAt).max() {
                    Text("Latest account observation shown \(newest.formatted(date: .abbreviated, time: .shortened))")
                }
            }
            .font(StudioType.caption)
            .foregroundStyle(palette.textSecondary)

            if cards.isEmpty {
                StudioFeedbackState(
                    .empty,
                    title: "No account metrics in this window",
                    detail: "Open Analytics to review all saved observations or sync Instagram data."
                )
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 175), spacing: StudioSpace.sm, alignment: .top)],
                    spacing: StudioSpace.sm
                ) {
                    ForEach(cards) { card in
                        StudioMetricCard(
                            card.title,
                            value: card.reading,
                            detail: card.detail,
                            systemImage: card.systemImage
                        )
                    }
                }
            }
        }
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: StudioSpace.sm) {
            StudioSectionLabel("Recent activity")
            if model.recentJobs.isEmpty {
                if isRefreshing {
                    StudioFeedbackState(.loading, title: "Loading activity", detail: "Checking for recent jobs.")
                } else {
                    StudioFeedbackState(.empty, title: "No recent jobs", detail: "Job status and progress will appear here.")
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(model.recentJobs) { job in
                        VStack(alignment: .leading, spacing: StudioSpace.xs) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(job.kind)
                                    .font(StudioType.callout)
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Text(job.state.capitalized)
                                    .font(StudioType.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            StudioProgressBar(progress: job.progress)
                            if let message = job.errorMessage, !message.isEmpty {
                                Text(message).font(StudioType.caption).foregroundStyle(palette.textSecondary)
                            }
                        }
                        .padding(StudioSpace.sm)

                        if job.id != model.recentJobs.last?.id {
                            Divider()
                        }
                    }
                }
                .studioGlassSurface()
            }
        }
    }

    private var connectionsSection: some View {
        VStack(alignment: .leading, spacing: StudioSpace.sm) {
            StudioSectionLabel("Connections")
            if model.instagramConnected {
                StudioIntegrationRow("Instagram", subtitle: accountLabel, systemImage: "camera") {
                    StudioInlineStatus("Connected", kind: .success)
                }
            }
            StudioIntegrationRow(
                "Claude",
                subtitle: model.features.claudeConfigured ? "Connected" : "Connect Claude to use Assistant",
                systemImage: "text.bubble"
            ) {
                if model.features.claudeConfigured {
                    StudioToolbarButton("Open Assistant", systemImage: "chevron.right") {
                        model.select(.assistant)
                    }
                } else {
                    StudioToolbarButton("Connect Claude", systemImage: "key") {
                        model.claudeSetupPresented = true
                    }
                }
            }
        }
    }

    private var toolsFooter: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: StudioSpace.sm) {
                toolStatuses
                Spacer(minLength: StudioSpace.xs)
                integrationsButton
            }
            VStack(alignment: .leading, spacing: StudioSpace.xs) {
                toolStatuses
                integrationsButton
            }
        }
    }

    private var toolStatuses: some View {
        HStack(spacing: StudioSpace.sm) {
            Text("Local tools")
                .font(StudioType.caption)
                .foregroundStyle(palette.textSecondary)
            StudioInlineStatus("FFmpeg", ok: model.features.ffmpegAvailable)
            StudioInlineStatus("Node", ok: model.features.nodeAvailable)
            StudioInlineStatus("Python", ok: model.features.pythonAvailable)
        }
    }

    private var integrationsButton: some View {
        StudioToolbarButton("Integrations", systemImage: "puzzlepiece.extension") {
            model.select(.integrations)
        }
    }

    private var reportRequest: ReportRequest? {
        guard model.instagramConnected,
              let accountID = model.linkedAccount.userID,
              !accountID.isEmpty else { return nil }
        return ReportRequest(accountID: accountID, days: period, revision: refreshRevision)
    }

    private func refreshOverview() {
        guard !isRefreshing else { return }
        refreshing = true
        Task {
            await model.refreshAll()
            refreshing = false
        }
    }

    private func loadReport(_ request: ReportRequest) async {
        let services = model.services
        let result = await Task.detached(priority: .userInitiated) {
            Result { try services.analyticsReport(accountId: request.accountID, days: request.days) }
        }.value
        guard !Task.isCancelled, request == reportRequest else { return }
        snapshot = ReportSnapshot(request: request, result: result)
    }

    private struct ReportRequest: Equatable, Sendable {
        let accountID: String
        let days: Int
        let revision: Int
    }

    private struct ReportSnapshot {
        let request: ReportRequest
        let result: Result<AnalyticsReport, Error>
    }
}

struct OverviewMetric: Identifiable {
    let metric: ObservedMetric
    let title: String
    let systemImage: String

    var id: String { metric.name }

    var reading: StudioMetricReading {
        let value = metric.value.flatMap { $0.isFinite ? $0.formatted() : nil }
        switch metric.completeness {
        case .complete: return value.map(StudioMetricReading.observed) ?? .missing
        case .partial: return .partial(value)
        case .missing, .unavailable: return .missing
        }
    }

    var detail: String {
        let observationPeriod = metric.period.isEmpty ? "Unknown period" : "Source period: \(metric.period)"
        if metric.completeness == .unavailable {
            return "Unavailable · \(observationPeriod)"
        }
        return observationPeriod
    }

    static func cards(from report: AnalyticsReport) -> [OverviewMetric] {
        let preferredMetrics: [(name: String, title: String, icon: String)] = [
            ("reach", "Accounts reached", "chart.bar"),
            ("total_interactions", "Interactions", "heart"),
            ("follower_count", "Followers", "person.2"),
            ("profile_views", "Profile views", "person.crop.rectangle"),
            ("views", "Views", "eye"),
            ("likes", "Likes", "heart"),
            ("comments", "Comments", "bubble"),
            ("saves", "Saves", "bookmark"),
            ("shares", "Shares", "arrowshape.turn.up.right")
        ]
        let accountMetrics = report.observedMetrics.filter { $0.mediaId == nil }

        return Array(preferredMetrics.compactMap { definition -> OverviewMetric? in
            guard let latest = accountMetrics
                .filter({ $0.name == definition.name })
                .max(by: { $0.observedAt < $1.observedAt }) else { return nil }
            return OverviewMetric(metric: latest, title: definition.title, systemImage: definition.icon)
        }.prefix(4))
    }
}
