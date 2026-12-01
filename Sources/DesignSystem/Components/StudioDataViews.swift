import SwiftUI

/// Already formatted by the caller, including any appropriate units.
public enum StudioMetricReading: Equatable {
    case observed(String)
    case partial(String?)
    case missing

    public var displayText: String {
        switch self {
        case .observed(let value): return value
        case .partial(let value): return value ?? "—"
        case .missing: return "—"
        }
    }

    public var spokenValue: String {
        switch self {
        case .observed(let value): return value
        case .partial(let value): return value.map { "\($0), partial data" } ?? "Partial data, value unavailable"
        case .missing: return "No data"
        }
    }

    public var availabilityText: String? {
        switch self {
        case .observed: return nil
        case .partial: return "Partial data"
        case .missing: return "No data"
        }
    }
}

public struct StudioMetricValue: View {
    public let reading: StudioMetricReading

    @Environment(\.studioPalette) private var palette

    public init(_ reading: StudioMetricReading) {
        self.reading = reading
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xxs) {
            Text(reading.displayText)
                .font(StudioType.kpi)
                .lineLimit(1)
                .minimumScaleFactor(0.62)
                .foregroundStyle(reading.displayText == "—" ? palette.textTertiary : palette.textPrimary)
            if let availability = reading.availabilityText {
                StudioInlineStatus(availability, kind: reading == .missing ? .neutral : .warning)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.spokenValue)
    }
}

private struct DataPanel: ViewModifier {
    var highlighted = false

    @Environment(\.studioPalette) private var palette

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(StudioSpace.md)
            .foregroundStyle(palette.textPrimary)
            .background {
                RoundedRectangle(cornerRadius: StudioRadius.panel)
                    .fill(palette.bgElevated)
                    .overlay {
                        if highlighted {
                            RoundedRectangle(cornerRadius: StudioRadius.panel)
                                .fill(.linearGradient(
                                    colors: [palette.accentMuted, palette.bgElevated],
                                    startPoint: .topLeading, endPoint: .bottomTrailing
                                ))
                        }
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: StudioRadius.panel)
                    .strokeBorder(palette.border, lineWidth: StudioSpace.borderWidth)
                    .allowsHitTesting(false)
            }
    }
}

public struct StudioMetricCard: View {
    public enum Trend {
        case rising(String), falling(String), steady(String)

        fileprivate var label: String {
            switch self {
            case .rising(let label), .falling(let label), .steady(let label): return label
            }
        }

        fileprivate var symbol: String {
            switch self {
            case .rising: return "arrow.up.right"
            case .falling: return "arrow.down.right"
            case .steady: return "arrow.right"
            }
        }

        fileprivate var accessibilityLabel: String {
            switch self {
            case .rising: return "Up \(label)"
            case .falling: return "Down \(label)"
            case .steady: return "Steady, \(label)"
            }
        }
    }

    private let title: String
    private let value: StudioMetricReading
    private let detail: String
    private let systemImage: String?
    private let trend: Trend?
    @Environment(\.studioPalette) private var palette

    public init(
        _ title: String,
        value: StudioMetricReading,
        detail: String,
        systemImage: String? = nil,
        trend: Trend? = nil
    ) {
        self.title = title
        self.value = value
        self.detail = detail
        self.systemImage = systemImage
        self.trend = trend
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            HStack(spacing: StudioSpace.xs) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(StudioType.callout)
                        .foregroundStyle(palette.accent)
                        .frame(width: 26, height: 26)
                        .background(palette.accentMuted, in: RoundedRectangle(cornerRadius: StudioRadius.control))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(StudioType.metricLabel)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            StudioMetricValue(value)
            if let trend, case .observed = value {
                Label(trend.label, systemImage: trend.symbol)
                    .font(StudioType.captionEmphasis)
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, StudioSpace.xs)
                    .padding(.vertical, StudioSpace.xxs)
                    .background(palette.accentMuted, in: Capsule())
                    .accessibilityLabel(trend.accessibilityLabel)
            }
            Text(detail).font(StudioType.caption).foregroundStyle(palette.textTertiary)
        }
        .frame(minHeight: 122, alignment: .topLeading)
        .modifier(DataPanel())
        .accessibilityElement(children: .combine)
    }
}

public struct StudioChartContainer<Content: View>: View {
    private let title: String
    private let detail: String
    private let content: Content
    @Environment(\.studioPalette) private var palette

    public init(_ title: String, detail: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.sm) {
            VStack(alignment: .leading, spacing: StudioSpace.xxs) {
                Text(title).font(StudioType.title).accessibilityAddTraits(.isHeader)
                Text(detail).font(StudioType.callout).foregroundStyle(palette.textSecondary)
            }
            content
        }
        .modifier(DataPanel())
    }
}

public struct StudioFeedbackState: View {
    public enum Kind { case loading, empty, error }
    private let kind: Kind
    private let title: String
    private let detail: String
    @Environment(\.studioPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ kind: Kind, title: String, detail: String) {
        self.kind = kind
        self.title = title
        self.detail = detail
    }

    public var body: some View {
        HStack(alignment: .top, spacing: StudioSpace.sm) {
            Group {
                switch kind {
                case .loading:
                    if reduceMotion { Image(systemName: "hourglass") }
                    else { ProgressView().controlSize(.small) }
                case .empty: Image(systemName: "tray")
                case .error: Image(systemName: "exclamationmark.triangle").foregroundStyle(palette.danger)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: StudioSpace.xxs) {
                Text(title).font(StudioType.headline)
                Text(detail).font(StudioType.body).foregroundStyle(palette.textSecondary)
            }
        }
        .modifier(DataPanel())
        .accessibilityElement(children: .combine)
    }
}

public struct StudioInsightCard: View {
    private let title: String
    private let summary: String
    private let actionTitle: String
    private let action: () -> Void
    @Environment(\.studioPalette) private var palette

    public init(_ title: String, summary: String, actionTitle: String, action: @escaping () -> Void) {
        self.title = title
        self.summary = summary
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.sm) {
            HStack(alignment: .center, spacing: StudioSpace.xs) {
                Image(systemName: "sparkles")
                    .font(StudioType.headline)
                    .foregroundStyle(palette.accent)
                    .frame(width: 32, height: 32)
                    .background(palette.accentMuted, in: RoundedRectangle(cornerRadius: StudioRadius.control))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: StudioSpace.xxs) {
                    StudioSectionLabel("AI insight")
                    Text(title)
                        .font(StudioType.headline)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            Text(summary)
                .font(StudioType.body)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            StudioToolbarButton(actionTitle, systemImage: "chevron.right", action: action)
        }
        .modifier(DataPanel(highlighted: true))
    }
}
