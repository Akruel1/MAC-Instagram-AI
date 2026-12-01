#if DEBUG
import SwiftUI

struct StudioComponentGallery: View {
    var scrolls = true

    @State private var query = ""
    @State private var period = 14
    @State private var includeProvisional = true
    @State private var showCompleted = false
    @State private var showInsight = false
    @State private var selectedNavigation = "Overview"
    @State private var showAvailability = false
    @State private var increaseContrast = false

    var body: some View {
        Group {
            if scrolls {
                ScrollView { gallery }
            } else {
                gallery
            }
        }
        .transformEnvironment(\.studioPalette) { palette in
            if increaseContrast {
                palette = StudioPalette(scheme: palette.scheme, contrast: .increased)
            }
        }
        .studioPaletteEnvironment()
        .alert("Studio is coming soon", isPresented: $showAvailability) {
            Button("OK", role: .cancel) {}
        }
    }

    private var gallery: some View {
        GallerySurface {
            WorkspaceHeader(title: "Component gallery", status: "Synthetic data") {
                Toggle("Increase palette contrast", isOn: $increaseContrast)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: StudioSpace.lg) {
                    controls.frame(width: 284)
                    examples.frame(minWidth: 520)
                }
                VStack(alignment: .leading, spacing: StudioSpace.lg) {
                    controls
                    examples
                }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: StudioSpace.md) {
            StudioSectionLabel("Navigation")
            StudioSidebarItem(title: "Overview", systemImage: "rectangle.grid.2x2", isSelected: selectedNavigation == "Overview") {
                selectedNavigation = "Overview"
            }
            StudioSidebarItem(title: "Analytics", systemImage: "chart.bar", isSelected: selectedNavigation == "Analytics") {
                selectedNavigation = "Analytics"
            }
            StudioSidebarItem(title: "Studio", systemImage: "sparkles", isSelected: false, isEnabled: false) {
                showAvailability = true
            }

            StudioSectionLabel("Controls")
            StudioSearchField("Search observations", text: $query)
            StudioDateRangePicker(selection: $period)
            HStack {
                StudioToolbarButton("Refresh", systemImage: "arrow.clockwise", isPrimary: true) {
                    showCompleted.toggle()
                }
                StudioToolbarButton("Export", systemImage: "square.and.arrow.up", isEnabled: false) {}
                StudioIconButton("Clear search", systemImage: "xmark", isEnabled: !query.isEmpty) {
                    query = ""
                }
            }

            StudioSettingsRow("Include provisional observations", subtitle: "Show incomplete reporting periods in the workspace.") {
                Toggle("Include provisional observations", isOn: $includeProvisional)
                    .labelsHidden()
            }

            StudioSectionLabel("Statuses")
            HStack {
                StudioStatusPill("Connected", kind: .success)
                StudioStatusPill("Partial", kind: .warning)
                StudioStatusPill("Expired", kind: .danger)
            }
            StudioInlineStatus(
                showCompleted ? "Refresh finished" : "Awaiting refresh",
                kind: showCompleted ? .success : .neutral
            )
            StudioProgressBar(progress: showCompleted ? 1 : 0.64)

            GalleryTokens()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var examples: some View {
        VStack(alignment: .leading, spacing: StudioSpace.md) {
            StudioSectionLabel("Data")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: StudioSpace.sm, alignment: .top)], spacing: StudioSpace.sm) {
                StudioMetricCard("Accounts reached", value: .observed("1,234,567,890"), detail: "Versus prior period", systemImage: "chart.bar", trend: .rising("18.4%"))
                StudioMetricCard("New followers", value: .observed("0"), detail: "Confirmed zero", systemImage: "person.badge.plus", trend: .steady("0%"))
                if includeProvisional {
                    StudioMetricCard("Profile visits", value: .partial("7,412"), detail: "Two dates excluded", systemImage: "person.crop.rectangle")
                    StudioMetricCard("Story interactions", value: .partial(nil), detail: "Coverage incomplete", systemImage: "circle.dashed")
                }
                StudioMetricCard("Content interactions", value: .missing, detail: "Source did not return this metric", systemImage: "heart")
            }

            StudioPreviewReachChart(period: period, height: 155)

            StudioInsightCard(
                "Review reporting gaps",
                summary: showInsight
                    ? "The source omitted the first two days of this reporting period."
                    : "Coverage differs for profile visits and content interactions.",
                actionTitle: showInsight ? "Hide details" : "Show details"
            ) {
                showInsight.toggle()
            }

            StudioSectionLabel("Feedback")
            StudioFeedbackState(.loading, title: "Loading locally stored observations", detail: "Checking which dates are available.")
            StudioFeedbackState(.empty, title: "No observations match the search", detail: "Try another search or select a longer reporting period.")
            StudioFeedbackState(.error, title: "Unable to load observations", detail: "The local report could not be read. Try refreshing it.")
        }
    }
}

private struct GalleryTokens: View {
    @Environment(\.studioPalette) private var palette

    private var swatches: [(label: String, color: Color)] {
        [
            ("Content", palette.bgContent), ("Panel", palette.bgElevated),
            ("Sidebar", palette.bgSidebar), ("Hover", palette.fillHover),
            ("Pressed", palette.fillPressed), ("Selected", palette.fillSelected),
            ("Subtle", palette.fillSubtle), ("Divider", palette.divider),
            ("Control", palette.borderControl), ("Focus", palette.focusOutline),
            ("Accent", palette.accent), ("Info", palette.information)
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.sm) {
            StudioSectionLabel("Colors")
            Grid(alignment: .leading, horizontalSpacing: StudioSpace.sm, verticalSpacing: StudioSpace.xs) {
                ForEach(0..<3) { row in
                    GridRow {
                        ForEach(0..<4) { column in
                            let swatch = swatches[row * 4 + column]
                            VStack(alignment: .leading, spacing: StudioSpace.xxs) {
                                RoundedRectangle(cornerRadius: StudioRadius.control)
                                    .fill(swatch.color)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: StudioRadius.control)
                                            .strokeBorder(palette.border, lineWidth: StudioSpace.borderWidth)
                                    }
                                    .frame(height: 16)
                                    .accessibilityHidden(true)
                                Text(swatch.label)
                                    .font(StudioType.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                    }
                }
            }

            StudioSectionLabel("Typography")
            VStack(alignment: .leading, spacing: StudioSpace.xxs) {
                Text("Workspace title").font(StudioType.workspaceTitle)
                Text("Card title").font(StudioType.cardTitle)
                Text("Primary body").font(StudioType.body)
                Text("Secondary body")
                    .font(StudioType.secondaryBody)
                    .foregroundStyle(palette.textSecondary)
                Text("Metric label").font(StudioType.metricLabel)
                Text("Caption emphasis").font(StudioType.captionEmphasis)
                Text("observations.csv").font(StudioType.mono)
            }
            .foregroundStyle(palette.textPrimary)
        }
    }
}

private struct GallerySurface<Content: View>: View {
    @Environment(\.studioPalette) private var palette
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.md, content: content)
            .padding(StudioSpace.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(palette.bgContent)
    }
}

struct StudioComponentGallery_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            StudioComponentGallery()
                .preferredColorScheme(.light)
                .frame(width: 1100, height: 940)
                .previewDisplayName("Light")
            StudioComponentGallery()
                .preferredColorScheme(.dark)
                .frame(width: 1100, height: 940)
                .previewDisplayName("Dark")
            StudioComponentGallery()
                .preferredColorScheme(.light)
                .frame(width: 540, height: 800)
                .previewDisplayName("Compact")
        }
    }
}
#endif
