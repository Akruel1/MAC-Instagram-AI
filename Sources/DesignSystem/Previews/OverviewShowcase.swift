#if DEBUG
import Charts
import SwiftUI

struct OverviewShowcase: View {
    var scrolls = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var period = 14
    @State private var showInsight = false
    @State private var showAvailability = false

    private var palette: StudioPalette { StudioPalette(scheme: colorScheme, contrast: contrast) }

    var body: some View {
        Group {
            if scrolls {
                ScrollView { workspace }
            } else {
                workspace
            }
        }
        .background(palette.bgBase)
        .environment(\.studioPalette, palette)
        .alert("Studio is coming soon", isPresented: $showAvailability) {
            Button("OK", role: .cancel) {}
        }
    }

    private var workspace: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: StudioSpace.lg) {
                    brand
                    navigation
                }
                .padding(.horizontal, StudioSpace.md)
                .padding(.vertical, StudioSpace.lg)
                .frame(width: StudioSpace.sidebarWidth, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .background(palette.bgSidebar)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(palette.divider).frame(width: StudioSpace.borderWidth)
                }

                dashboard
                    .padding(StudioSpace.xl)
                    .frame(minWidth: 760)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: StudioSpace.sm) {
                    brand
                    Spacer(minLength: 0)
                    StudioStatusPill("Demo account", kind: .accent)
                }
                .padding(StudioSpace.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSidebar)

                dashboard
                    .padding(StudioSpace.md)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.bgContent)
        .foregroundStyle(palette.textPrimary)
    }

    private var brand: some View {
        HStack(spacing: StudioSpace.xs) {
            Image(systemName: "camera.aperture")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(palette.onAccentAction)
                .frame(width: 34, height: 34)
                .background(palette.accentAction, in: RoundedRectangle(cornerRadius: StudioRadius.panel))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Instagram Studio").font(StudioType.headline)
                Text("Analytics workspace")
                    .font(StudioType.caption)
                    .foregroundStyle(palette.textTertiary)
            }
        }
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            StudioSectionLabel("Workspace")
            StudioSidebarItem(title: "Overview", systemImage: "rectangle.grid.2x2", isSelected: true) {}
            StudioSidebarItem(title: "Studio", systemImage: "sparkles", isSelected: false, isEnabled: false) {
                showAvailability = true
            }
            Divider().overlay(palette.divider)
            Label("@northline.studio", systemImage: "person.crop.circle")
                .font(StudioType.callout)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: StudioSpace.lg) {
            WorkspaceHeader(title: "Overview", status: "Synthetic data · @northline.studio") {
                StudioDateRangePicker(selection: $period)
                    .frame(maxWidth: 256)
            }

            VStack(alignment: .leading, spacing: StudioSpace.sm) {
                StudioSectionLabel("Performance")
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 187), spacing: StudioSpace.sm)],
                    spacing: StudioSpace.sm
                ) {
                    StudioMetricCard("Accounts reached", value: .observed(metrics.reach), detail: "vs prior period", systemImage: "chart.bar", trend: .rising(metrics.reachChange))
                    StudioMetricCard("Interactions", value: .observed(metrics.interactions), detail: "vs prior period", systemImage: "heart", trend: .rising(metrics.interactionsChange))
                    StudioMetricCard("New followers", value: .observed(metrics.followers), detail: "vs prior period", systemImage: "person.badge.plus", trend: .steady("0%"))
                    StudioMetricCard("Profile visits", value: .partial(metrics.visits), detail: "Two dates excluded", systemImage: "person.crop.rectangle")
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: StudioSpace.md) {
                    StudioPreviewReachChart(period: period, height: 222)
                        .frame(minWidth: 425)
                    insight.frame(width: 234)
                }
                VStack(alignment: .leading, spacing: StudioSpace.md) {
                    StudioPreviewReachChart(period: period, height: 192)
                    insight
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var insight: some View {
        StudioInsightCard(
            "Reach rose on publishing days",
            summary: showInsight
                ? "The previous period moved more slowly while reach climbed late in this window. Compare those publishing days in your next content review."
                : "Recent publishing days account for the largest increases in this sample. Compare their content formats before planning the next batch.",
            actionTitle: showInsight ? "Hide details" : "Review insight"
        ) {
            showInsight.toggle()
        }
    }

    private var metrics: (reach: String, reachChange: String, interactions: String, interactionsChange: String, followers: String, visits: String) {
        switch period {
        case 7: return ("8,421", "14.2%", "613", "5.8%", "48", "240")
        case 30: return ("36,742", "19.2%", "2,491", "11.1%", "211", "1,133")
        default: return ("18,642", "18.4%", "1,284", "8.2%", "96", "527")
        }
    }
}

struct StudioPreviewReachChart: View {
    let period: Int
    let height: CGFloat
    @Environment(\.studioPalette) private var palette

    private let observations = [
        122, 129, 114, 136, 148, 142, 139, 133, 151, 159, 152, 144, 160, 155, 149,
        155, 162, 147, 173, 181, 174, 188, 179, 191, 211, 199, 221, 205, 231, 247
    ]
    private let previous = [
        104, 112, 117, 109, 123, 113, 124, 129, 126, 134, 127, 133, 129, 136, 147,
        145, 150, 146, 159, 155, 157, 164, 158, 166, 174, 169, 166, 181, 178, 189
    ]

    var body: some View {
        StudioChartContainer("Reach over time", detail: "Daily accounts reached · Last \(period) days") {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudioSpace.md) {
                    legend("Current period", color: palette.chartPrimary, symbol: "circle.fill")
                    legend("Previous period", color: palette.chartSecondary, symbol: "line.diagonal")
                }
                VStack(alignment: .leading, spacing: StudioSpace.xxs) {
                    legend("Current period", color: palette.chartPrimary, symbol: "circle.fill")
                    legend("Previous period", color: palette.chartSecondary, symbol: "line.diagonal")
                }
            }

            Chart {
                ForEach(Array(observations.suffix(period).enumerated()), id: \.offset) { day, count in
                    AreaMark(x: .value("Day", day + 1), yStart: .value("Baseline", 900), yEnd: .value("Accounts", count * 10))
                        .foregroundStyle(.linearGradient(
                            colors: [palette.chartPrimary.opacity(0.27), palette.chartPrimary.opacity(0.015)],
                            startPoint: .top, endPoint: .bottom
                        ))
                        .interpolationMethod(.monotone)
                        .accessibilityHidden(true)
                    LineMark(x: .value("Day", day + 1), y: .value("Accounts", count * 10), series: .value("Period", "Current period"))
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(palette.chartPrimary)
                        .interpolationMethod(.monotone)
                        .accessibilityLabel("Current period, day \(day + 1)")
                        .accessibilityValue("\(count * 10) accounts")
                }

                ForEach(Array(previous.suffix(period).enumerated()), id: \.offset) { day, count in
                    LineMark(x: .value("Day", day + 1), y: .value("Accounts", count * 10), series: .value("Period", "Previous period"))
                        .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [4, 5]))
                        .foregroundStyle(palette.chartSecondary)
                        .interpolationMethod(.monotone)
                        .accessibilityLabel("Previous period, day \(day + 1)")
                        .accessibilityValue("\(count * 10) accounts")
                }

                if let last = observations.last {
                    PointMark(x: .value("Day", period), y: .value("Accounts", last * 10))
                        .foregroundStyle(palette.chartPrimary)
                        .symbolSize(44)
                        .accessibilityHidden(true)
                }
            }
            .chartXScale(domain: 0...(period + 1))
            .chartXAxis {
                AxisMarks(preset: .aligned, values: [1, period / 2, period]) { value in
                    AxisValueLabel(centered: false, collisionResolution: .disabled) {
                        if let day = value.as(Int.self) {
                            Text("Day \(day)").font(StudioType.caption).foregroundStyle(palette.chartAxis)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: [1000, 1500, 2000, 2500]) { _ in
                    AxisGridLine().foregroundStyle(palette.chartGrid)
                    AxisValueLabel().foregroundStyle(palette.chartAxis)
                }
            }
            .chartYScale(domain: 900...2600)
            .frame(height: height)
        }
    }

    private func legend(_ title: String, color: Color, symbol: String) -> some View {
        Label {
            Text(title).foregroundStyle(palette.textSecondary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
        }
        .font(StudioType.captionEmphasis)
    }
}

struct OverviewShowcase_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            OverviewShowcase()
                .preferredColorScheme(.light)
                .frame(width: 1200, height: 820)
                .previewDisplayName("Light")
            OverviewShowcase()
                .preferredColorScheme(.dark)
                .frame(width: 1200, height: 820)
                .previewDisplayName("Dark")
            OverviewShowcase()
                .preferredColorScheme(.light)
                .frame(width: 540, height: 800)
                .previewDisplayName("Compact")
        }
    }
}
#endif
