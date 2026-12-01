import SwiftUI
import Charts
import Core
import DesignSystem
import Instagram

struct AnalyticsView: View {
    @Bindable var model: AppModel
    @Environment(\.studioPalette) private var palette
    @State private var showingSyncResult = false
    @State private var showingObservationDetails = false
    @State private var mediaMetric = "views"

    var body: some View {
        GeometryReader { geometry in
            let width = min(
                StudioSpace.analyticsMaxWidth,
                max(0, geometry.size.width - 2 * StudioSpace.columnHorizontalPadding(for: geometry.size.width))
            )
            ContentColumn(maxWidth: StudioSpace.analyticsMaxWidth) {
                VStack(alignment: .leading, spacing: 0) {
                    WorkspaceHeader(title: "Analytics", status: accountStatus, statusColor: model.instagramConnected ? palette.success : palette.warning) {
                        reportActions
                    }
                    VStack(alignment: .leading, spacing: StudioSpace.lg) {
                        if model.instagramConnected {
                            observationWindow
                        }
                        reportContent(width: width)
                    }
                }
            }
        }
        .onChange(of: model.analyticsDays) { _, _ in
            refreshReport()
        }
    }

    private var accountStatus: String {
        guard model.instagramConnected else {
            return model.linkedAccount.tokenExpired ? "Instagram session expired" : "Instagram not connected"
        }
        return model.linkedAccount.username.map { "@\($0)" }
            ?? model.linkedAccount.userID.map { "Account \($0)" }
            ?? "Instagram connected"
    }

    // Empty permission lists are inconclusive. The connection can come from either login flow.
    private var insightsPermissionMissing: Bool {
        let permissions = model.linkedAccount.permissions
        return !permissions.isEmpty
            && !permissions.contains(InstagramPublicConfig.insightsScope)
            && !permissions.contains("instagram_manage_insights")
    }

    private var rangePicker: some View {
        StudioDateRangePicker(selection: $model.analyticsDays)
            .labelsHidden()
            .frame(width: 154)
            .disabled(model.analyticsLoading)
    }

    private var currentReport: AnalyticsReport? {
        guard let accountID = model.linkedAccount.userID,
              let report = model.analyticsReport,
              AnalyticsObservation.matches(report, accountID: accountID, days: model.analyticsDays) else { return nil }
        return report
    }

    private var observationWindow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: StudioSpace.md) {
                windowLabel
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                rangePicker
            }
            VStack(alignment: .leading, spacing: StudioSpace.xs) {
                windowLabel
                rangePicker
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StudioSpace.md)
        .studioGlassSurface()
    }

    private var windowLabel: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xxs) {
            Text("Observation window")
                .font(StudioType.headline)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let report = currentReport {
                Text(dateRange(report.periodStart...report.periodEnd))
                    .font(StudioType.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private var reportActions: some View {
        HStack(spacing: StudioSpace.xs) {
            StudioToolbarButton(
                "Sync Instagram",
                systemImage: "arrow.triangle.2.circlepath",
                isEnabled: model.instagramConnected && !insightsPermissionMissing && !model.analyticsLoading
            ) {
                showingSyncResult = true
                Task { await model.syncAnalytics() }
            }
            StudioIconButton(
                "Refresh local report",
                systemImage: "arrow.clockwise",
                isEnabled: !model.analyticsLoading,
                action: refreshReport
            )
        }
    }

    @ViewBuilder
    private func reportContent(width: CGFloat) -> some View {
        if model.analyticsLoading || (model.instagramConnected && model.analyticsNote == nil && model.analyticsReport == nil) {
            StudioFeedbackState(.loading, title: "Loading analytics", detail: "Preparing the Instagram observations for this window.")
        } else if !model.instagramConnected {
            VStack(alignment: .leading, spacing: StudioSpace.sm) {
                StudioFeedbackState(
                    .empty,
                    title: model.linkedAccount.tokenExpired ? "Reconnect Instagram" : "Connect Instagram",
                    detail: model.instagramConnectBusy
                        ? "Finish signing in from your browser."
                        : model.linkedAccount.note
                )
                connectButton(model.linkedAccount.tokenExpired ? "Reconnect Instagram" : "Connect Instagram")
            }
        } else if let report = currentReport {
            VStack(alignment: .leading, spacing: StudioSpace.lg) {
                if insightsPermissionMissing {
                    permissionNotice
                }
                if showingSyncResult, let note = model.analyticsNote {
                    Text(note)
                        .font(StudioType.callout)
                        .foregroundStyle(palette.textSecondary)
                        .textSelection(.enabled)
                }
                dashboard(AnalyticsDashboardData(report: report), width: width)
            }
        } else if insightsPermissionMissing {
            permissionNotice
        } else if model.linkedAccount.userID == nil {
            StudioFeedbackState(.empty, title: "Instagram account details unavailable", detail: "Refresh to retry loading details for this connection.")
        } else {
            StudioFeedbackState(
                model.analyticsReport == nil && model.analyticsNote != nil ? .error : .empty,
                title: "Local report unavailable",
                detail: model.analyticsReport == nil
                    ? (model.analyticsNote ?? "Refresh to read the saved observations.")
                    : "Refresh to load observations for the selected account and window."
            )
        }
    }

    private var permissionNotice: some View {
        VStack(alignment: .leading, spacing: StudioSpace.sm) {
            StudioFeedbackState(
                .error,
                title: "Instagram Insights access missing",
                detail: "Reconnect an Instagram account that can grant Insights access to sync new observations."
            )
            connectButton("Reconnect Instagram")
        }
    }

    private func connectButton(_ title: String) -> some View {
        StudioToolbarButton(
            model.instagramConnectBusy ? "Waiting for Instagram…" : title,
            systemImage: "camera",
            isEnabled: !model.instagramConnectBusy
        ) {
            showingSyncResult = false
            Task {
                await model.beginInstagramConnect()
                if model.instagramConnected {
                    await model.loadAnalytics()
                }
            }
        }
    }

    private func dashboard(_ data: AnalyticsDashboardData, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: StudioSpace.xl) {
            accountMetrics(data, width: width)
            accountSnapshots(data, sideBySide: width >= 640)
            engagementComposition(data)
            mediaPerformance(data)
            DisclosureGroup("Observation details", isExpanded: $showingObservationDetails) {
                if showingObservationDetails {
                    observations(data.report, compact: width < 680)
                        .padding(.top, StudioSpace.sm)
                }
            }
            .font(StudioType.headline)
            .foregroundStyle(palette.textPrimary)
        }
    }

    private func accountMetrics(_ data: AnalyticsDashboardData, width: CGFloat) -> some View {
        let columnCount = width >= 704 ? 4 : width >= 348 ? 2 : 1
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: StudioSpace.sm, alignment: .top), count: columnCount)

        return VStack(alignment: .leading, spacing: StudioSpace.sm) {
            StudioSectionHeader("Account metrics")
            if let range = data.availableDateRange {
                Text("Latest saved values per metric · Captures \(dateRange(range))")
                    .font(StudioType.callout)
                    .foregroundStyle(palette.textSecondary)
            } else {
                Text("No saved account observations in this window.")
                    .font(StudioType.callout)
                    .foregroundStyle(palette.textSecondary)
            }
            LazyVGrid(columns: columns, spacing: StudioSpace.sm) {
                ForEach(AnalyticsDashboardData.metrics) { metric in
                    let observation = data.latestMetric(for: metric)
                    StudioMetricCard(
                        metric.title,
                        value: reading(for: observation),
                        detail: observation.map(metricDetail) ?? "",
                        systemImage: metric.symbol
                    )
                }
                StudioMetricCard(
                    "Engagement rate by reach",
                    value: data.engagementRatePercent.map { .observed(formatRate($0)) } ?? .missing,
                    detail: "Likes, comments, saves and shares ÷ reach",
                    systemImage: "percent"
                )
            }
        }
    }

    private func reading(for observation: ObservedMetric?) -> StudioMetricReading {
        guard let observation else { return .missing }
        let value = observation.value.map(formatCount)
        switch observation.completeness {
        case .complete: return value.map(StudioMetricReading.observed) ?? .missing
        case .partial: return .partial(value)
        case .missing, .unavailable: return .missing
        }
    }

    private func metricDetail(_ observation: ObservedMetric) -> String {
        let date = observation.observedAt.formatted(date: .abbreviated, time: .omitted)
        let period = observation.period.trimmingCharacters(in: .whitespacesAndNewlines)
        return period.isEmpty ? "Captured \(date)" : "Captured \(date)\nSource period \(period)"
    }

    private func accountSnapshots(_ data: AnalyticsDashboardData, sideBySide: Bool) -> some View {
        let layout = sideBySide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: StudioSpace.sm))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: StudioSpace.sm))

        return layout {
            ForEach(AnalyticsDashboardData.metrics.filter { $0.id == "reach" || $0.id == "views" }) { metric in
                snapshotPanel(metric, data: data)
            }
        }
    }

    private func snapshotPanel(_ metric: AnalyticsDashboardData.Metric, data: AnalyticsDashboardData) -> some View {
        let snapshots = data.snapshots(for: metric)
        let accent = metric.id == "views" ? palette.chartPrimary : palette.chartSecondary

        return StudioChartContainer(
            "\(metric.title) snapshots",
            detail: "Saved account values at each capture time."
        ) {
            if snapshots.count > 1 {
                AnalyticsSnapshotChart(snapshots: snapshots, title: metric.title, accent: accent)
            } else if let snapshot = snapshots.first {
                VStack(alignment: .leading, spacing: StudioSpace.xs) {
                    StudioMetricValue(.observed(formatCount(snapshot.value)))
                    Text("Captured \(snapshot.date.formatted(date: .abbreviated, time: .shortened))")
                        .font(StudioType.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 209, alignment: .leading)
            } else {
                let partial = data.latestMetric(for: metric)?.completeness == .partial
                panelMessage(
                    partial ? "Partial data" : "No snapshots",
                    detail: partial ? "No complete capture is available for this window." : "No saved capture is available for this window."
                )
                .frame(minHeight: 209)
            }
        }
    }

    private func engagementComposition(_ data: AnalyticsDashboardData) -> some View {
        StudioChartContainer("Engagement composition", detail: "Likes, comments, saves and shares from a comparable account capture.") {
            switch data.engagement {
            case .unavailable:
                panelMessage("No engagement data", detail: "There are no saved interaction observations for this window.")
            case .partial:
                engagementPartial
            case .zero:
                panelMessage("0 interactions", detail: "Likes, comments, saves and shares all recorded zero.")
            case .available(let slices):
                if slices.reduce(0.0, { $0 + $1.value }).isFinite {
                    engagementChart(slices)
                } else {
                    engagementPartial
                }
            }
        }
    }

    private var engagementPartial: some View {
        panelMessage("Partial engagement data", detail: "The four metrics need complete values from the same capture, source and period.")
    }

    private func engagementChart(_ slices: [AnalyticsDashboardData.EngagementSlice]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: StudioSpace.xl) {
                engagementDonut(slices)
                engagementLegend(slices)
                    .frame(minWidth: 128, maxWidth: 208)
            }
            VStack(alignment: .leading, spacing: StudioSpace.sm) {
                engagementDonut(slices)
                engagementLegend(slices)
            }
        }
    }

    private func engagementDonut(_ slices: [AnalyticsDashboardData.EngagementSlice]) -> some View {
        Chart(slices.filter { $0.value > 0 }) { slice in
            SectorMark(angle: .value("Interactions", slice.value), innerRadius: .ratio(0.68), angularInset: 1.5)
                .foregroundStyle(engagementColor(slice.id))
                .accessibilityLabel(Text(slice.title))
                .accessibilityValue(Text(formatCount(slice.value)))
        }
        .frame(width: 168, height: 168)
        .accessibilityLabel("Share of captured interactions")
    }

    private func engagementLegend(_ slices: [AnalyticsDashboardData.EngagementSlice]) -> some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            ForEach(slices) { slice in
                HStack(spacing: StudioSpace.xs) {
                    Circle().fill(engagementColor(slice.id))
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(slice.title)
                    Spacer(minLength: StudioSpace.xs)
                    Text(formatCount(slice.value)).monospacedDigit()
                }
                .font(StudioType.body)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func engagementColor(_ id: String) -> Color {
        switch id {
        case "Likes": return palette.chartPrimary
        case "Comments": return palette.chartSecondary
        case "Saves": return palette.success
        default: return palette.warning
        }
    }

    private func mediaPerformance(_ data: AnalyticsDashboardData) -> some View {
        let metrics = AnalyticsDashboardData.metrics.filter { $0.id != "followers" }
        let comparisons = metrics.map { metric in
            // The API uses "saved" for media insights. Never combine two metric names in a comparison.
            let points = metric.aliases.reversed().lazy.map { data.mediaPoints(metricName: $0) }.first { !$0.isEmpty } ?? []
            return (metric: metric, points: points)
        }
        let preferred = comparisons.first { $0.metric.id == mediaMetric && !$0.points.isEmpty }
        let selected = preferred ?? comparisons.first { !$0.points.isEmpty }

        return StudioChartContainer("Media performance", detail: "Saved publication values with a matching metric, source and period.") {
            if let selected {
                Picker("Metric", selection: Binding(
                    get: { selected.metric.id },
                    set: { mediaMetric = $0 }
                )) {
                    ForEach(comparisons.filter { !$0.points.isEmpty }, id: \.metric.id) { comparison in
                        Text(comparison.metric.title).tag(comparison.metric.id)
                    }
                }
                .fixedSize()

                let visiblePoints = Array(selected.points.prefix(8))
                AnalyticsMediaChart(points: visiblePoints, metricTitle: selected.metric.title)
                    .id(selected.metric.id)
                if visiblePoints.count < selected.points.count {
                    Text("Showing the top \(visiblePoints.count) of \(selected.points.count) comparable publications.")
                        .font(StudioType.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            } else {
                panelMessage("No comparable media observations", detail: "Complete publication metrics will appear here when available in the selected window.")
            }
        }
    }

    private func panelMessage(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: StudioSpace.xxs) {
            Text(title).font(StudioType.headline)
            Text(detail).font(StudioType.callout).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StudioSpace.sm)
        .background(palette.fillSubtle, in: RoundedRectangle(cornerRadius: StudioRadius.control))
        .accessibilityElement(children: .combine)
    }

    private func formatCount(_ value: Double) -> String {
        value.formatted(.number)
    }

    private func formatRate(_ percent: Double) -> String {
        let format = FloatingPointFormatStyle<Double>.Percent.percent.precision(.fractionLength(0...2))
        if percent > 0 && percent < 0.01 {
            return "<\(0.0001.formatted(format))"
        }
        return (percent / 100).formatted(format)
    }

    private func dateRange(_ range: ClosedRange<Date>) -> String {
        let start = range.lowerBound.formatted(date: .abbreviated, time: .omitted)
        let end = range.upperBound.formatted(date: .abbreviated, time: .omitted)
        return start == end ? start : "\(start) – \(end)"
    }

    private func observations(_ report: AnalyticsReport, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: StudioSpace.sm) {
            Text("Report generated \(report.generatedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(StudioType.caption)
                .foregroundStyle(palette.textSecondary)
            if !report.observedMetrics.isEmpty {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !compact {
                        ledgerColumns("Metric", "Value", "Completeness", "Source period", "Source")
                            .font(StudioType.captionEmphasis)
                            .foregroundStyle(palette.textSecondary)
                            .padding(StudioSpace.sm)
                            .background(palette.fillSubtle)
                            .accessibilityHidden(true)
                    }
                    ForEach(AnalyticsObservation.rows(report.observedMetrics)) { row in
                        observationRow(row, compact: compact)
                        Divider()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: StudioRadius.panel))
                .studioGlassSurface()
                .textSelection(.enabled)
            }

            if !report.missingMetrics.isEmpty {
                StudioSectionHeader("Expected metrics without complete data")
                Text(report.missingMetrics.joined(separator: ", "))
                    .font(StudioType.body)
                    .foregroundStyle(palette.textSecondary)
                    .textSelection(.enabled)
            }
        }
    }

    private func observationRow(_ row: AnalyticsObservation, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            if compact {
                Text(row.metric.name)
                    .font(StudioType.callout)
                    .foregroundStyle(palette.textPrimary)
                VStack(alignment: .leading, spacing: StudioSpace.xxs) {
                    LabeledContent("Value", value: row.value)
                    LabeledContent("Completeness", value: row.completeness)
                    LabeledContent("Source period", value: row.period)
                    LabeledContent("Source", value: row.source)
                }
                .font(StudioType.caption)
            } else {
                ledgerColumns(row.metric.name, row.value, row.completeness, row.period, row.source)
                    .font(StudioType.body)
            }

            Text("\(row.scope) · Observed \(row.metric.observedAt.formatted(date: .abbreviated, time: .standard))")
                .font(StudioType.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .foregroundStyle(palette.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StudioSpace.sm)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.metric.name)
        .accessibilityValue(row.accessibilityDetails)
    }

    private func ledgerColumns(_ name: String, _ value: String, _ completeness: String, _ period: String, _ source: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: StudioSpace.sm) {
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .monospacedDigit()
                .frame(width: 84, alignment: .trailing)
            Text(completeness).frame(width: 100, alignment: .leading)
            Text(period).frame(width: 92, alignment: .leading)
            Text(source).frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func refreshReport() {
        showingSyncResult = false
        Task { await model.loadAnalytics() }
    }
}

private struct AnalyticsSnapshotChart: View {
    let snapshots: [AnalyticsDashboardData.Snapshot]
    let title: String
    let accent: Color

    @Environment(\.studioPalette) private var palette
    @State private var selectedDate: Date?

    var body: some View {
        let selected = selectedSnapshot

        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            Chart(snapshots) { snapshot in
                PointMark(
                    x: .value("Captured at", snapshot.date),
                    y: .value(title, snapshot.value)
                )
                .foregroundStyle(accent)
                .symbolSize(selected?.id == snapshot.id ? 112 : 52)
                .accessibilityLabel(Text(snapshot.date.formatted(date: .abbreviated, time: .standard)))
                .accessibilityValue(Text(snapshot.value.formatted(.number)))
            }
            .chartXScale(range: .plotDimension(padding: StudioSpace.sm))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(palette.chartGrid)
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(date.formatted(dateStyle)).foregroundStyle(palette.chartAxis)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(palette.chartGrid)
                    AxisValueLabel {
                        if let count = value.as(Double.self) {
                            Text(count.formatted(.number)).foregroundStyle(palette.chartAxis)
                        }
                    }
                }
            }
            .chartXSelection(value: $selectedDate)
            .chartGesture { proxy in
                SpatialTapGesture().onEnded { proxy.selectXValue(at: $0.location.x) }
            }
            .frame(height: 188)
            .accessibilityLabel("\(title) by capture time")

            Text(selected.map {
                "\(title) \($0.value.formatted(.number)) · \($0.date.formatted(date: .abbreviated, time: .standard))"
            } ?? "Select a capture to see its value.")
            .font(StudioType.caption)
            .foregroundStyle(palette.textSecondary)
        }
    }

    private var selectedSnapshot: AnalyticsDashboardData.Snapshot? {
        guard let selectedDate else { return nil }
        return snapshots.min {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        }
    }

    private var dateStyle: Date.FormatStyle {
        guard let first = snapshots.first, let last = snapshots.last else {
            return .dateTime.month(.abbreviated).day()
        }
        if Calendar.current.isDate(first.date, inSameDayAs: last.date) {
            return last.date.timeIntervalSince(first.date) < 120
                ? .dateTime.hour().minute().second()
                : .dateTime.hour().minute()
        }
        return .dateTime.month(.abbreviated).day()
    }
}

private struct AnalyticsMediaChart: View {
    let points: [AnalyticsDashboardData.MediaPoint]
    let metricTitle: String

    @Environment(\.studioPalette) private var palette
    @State private var selectedID: String?

    var body: some View {
        let labels = Dictionary(uniqueKeysWithValues: points.map { ($0.id, "\(mediaTitle($0.mediaType)) · …\($0.id.suffix(6))") })
        let selected = points.first { $0.id == selectedID }

        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            Chart(points) { point in
                BarMark(
                    x: .value(metricTitle, point.value),
                    y: .value("Publication", point.id)
                )
                .foregroundStyle(point.id == selectedID ? palette.chartSecondary : palette.chartPrimary)
                .cornerRadius(3)
                .annotation(position: .trailing, spacing: StudioSpace.xxs) {
                    Text(point.value.formatted(.number))
                        .font(StudioType.caption)
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                }
                .accessibilityLabel(Text("\(mediaTitle(point.mediaType)), media \(point.id)"))
                .accessibilityValue(Text("\(point.value.formatted(.number)), captured \(point.date.formatted(date: .abbreviated, time: .standard))"))
            }
            .chartXScale(range: .plotDimension(endPadding: 52))
            .chartYScale(domain: points.reversed().map(\.id))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(palette.chartGrid)
                    AxisValueLabel {
                        if let count = value.as(Double.self) {
                            Text(count.formatted(.number)).foregroundStyle(palette.chartAxis)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisValueLabel {
                        if let id = value.as(String.self), let label = labels[id] {
                            Text(label).foregroundStyle(palette.textSecondary)
                        }
                    }
                }
            }
            .chartYSelection(value: $selectedID)
            .chartGesture { proxy in
                SpatialTapGesture().onEnded { proxy.selectYValue(at: $0.location.y) }
            }
            .frame(height: max(96, CGFloat(points.count) * 33 + 28))
            .accessibilityLabel("\(metricTitle) by publication")

            Text(selected.map {
                "\(metricTitle) \($0.value.formatted(.number)) · \(labels[$0.id] ?? $0.id) · \($0.date.formatted(date: .abbreviated, time: .standard))"
            } ?? "Select a publication to see its capture time.")
            .font(StudioType.caption)
            .foregroundStyle(palette.textSecondary)
        }
    }

    private func mediaTitle(_ type: String) -> String {
        switch type.uppercased() {
        case "IMAGE": return "Photo"
        case "CAROUSEL_ALBUM": return "Carousel"
        case "VIDEO": return "Video"
        case "REELS", "REEL": return "Reel"
        default: return "Publication"
        }
    }
}

struct AnalyticsObservation: Identifiable {
    struct ID: Hashable {
        let key: Key
        let occurrence: Int
    }

    struct Key: Hashable {
        let name: String
        let mediaID: String?
        let period: String
        let source: String
        let observedAt: Date
    }

    let id: ID
    let metric: ObservedMetric

    var value: String {
        switch metric.completeness {
        case .complete, .partial:
            return metric.value.flatMap { $0.isFinite ? $0.formatted() : nil } ?? "—"
        case .missing, .unavailable:
            return "—"
        }
    }

    var completeness: String {
        switch metric.completeness {
        case .complete: return value == "—" ? "Missing" : "Complete"
        case .partial: return "Partial"
        case .missing: return "Missing"
        case .unavailable: return "Unavailable"
        }
    }

    var scope: String { metric.mediaId.map { "Media \($0)" } ?? "Account" }
    var period: String { metric.period.isEmpty ? "Unknown" : metric.period }
    var source: String { metric.provenance.isEmpty ? "Unknown" : metric.provenance }
    var accessibilityDetails: String {
        let spokenValue = value == "—" ? "Value unavailable" : "Value \(value)"
        let timestamp = metric.observedAt.formatted(date: .abbreviated, time: .standard)
        return "\(spokenValue), \(completeness), \(scope), source period \(period), source \(source), observed \(timestamp)"
    }

    static func rows(_ metrics: [ObservedMetric]) -> [AnalyticsObservation] {
        var occurrences: [Key: Int] = [:]
        return metrics.map { metric in
            let key = Key(
                name: metric.name,
                mediaID: metric.mediaId,
                period: metric.period,
                source: metric.provenance,
                observedAt: metric.observedAt
            )
            let occurrence = occurrences[key, default: 0]
            occurrences[key] = occurrence + 1
            return AnalyticsObservation(id: ID(key: key, occurrence: occurrence), metric: metric)
        }
    }

    static func matches(_ report: AnalyticsReport, accountID: String?, days: Int) -> Bool {
        guard report.accountId == accountID else { return false }
        // ApplicationServices builds the local window by subtracting calendar days from its end.
        return Calendar.current.date(byAdding: .day, value: -days, to: report.periodEnd) == report.periodStart
    }
}
