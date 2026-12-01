import Foundation
import Instagram

struct AnalyticsDashboardData {
    struct Metric: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let aliases: [String]
    }

    struct Snapshot: Identifiable {
        let id: String
        let date: Date
        let value: Double
    }

    struct EngagementSlice: Identifiable {
        let id: String
        let title: String
        let value: Double
    }

    struct MediaPoint: Identifiable {
        let id: String
        let mediaType: String
        let value: Double
        let date: Date
    }

    enum EngagementState {
        case unavailable
        case partial
        case zero
        case available([EngagementSlice])
    }

    static let metrics: [Metric] = [
        .init(id: "views", title: "Views", symbol: "eye", aliases: ["views"]),
        .init(id: "reach", title: "Reach", symbol: "person.2", aliases: ["reach"]),
        .init(id: "likes", title: "Likes", symbol: "heart", aliases: ["likes"]),
        .init(id: "comments", title: "Comments", symbol: "bubble.left", aliases: ["comments"]),
        .init(id: "saves", title: "Saves", symbol: "bookmark", aliases: ["saves", "saved"]),
        .init(id: "shares", title: "Shares", symbol: "paperplane", aliases: ["shares"]),
        .init(id: "followers", title: "Followers", symbol: "person.crop.circle.badge.checkmark", aliases: ["followers", "follower_count", "followers_count"])
    ]

    let report: AnalyticsReport
    private let accountMetrics: [ObservedMetric]

    init(report: AnalyticsReport) {
        self.report = report
        self.accountMetrics = report.observedMetrics.filter { $0.mediaId == nil }
    }

    func latestMetric(for metric: Metric) -> ObservedMetric? {
        accountMetrics
            .filter { metric.aliases.contains($0.name.lowercased()) && $0.completeness != .missing && $0.completeness != .unavailable }
            .filter { metric in
                if metric.completeness == .partial, metric.value == nil { return true }
                return metric.value?.isFinite == true
            }
            .max { $0.observedAt < $1.observedAt }
    }

    func snapshots(for metric: Metric) -> [Snapshot] {
        let matching = accountMetrics.filter {
            metric.aliases.contains($0.name.lowercased())
                && $0.completeness == .complete
                && $0.value?.isFinite == true
                && $0.observedAt >= report.periodStart
                && $0.observedAt <= report.periodEnd
        }
        // Keep one real observation per capture timestamp. Never sum duplicate snapshots.
        let unique = Dictionary(matching.map { ($0.observedAt, $0) }, uniquingKeysWith: { first, _ in first })
        return unique
            .compactMap { date, metric in
                metric.value.map { Snapshot(id: "\(metric.name)-\(date.timeIntervalSince1970)", date: date, value: $0) }
            }
            .sorted { $0.date < $1.date }
    }

    var engagement: EngagementState {
        let definitions: [(String, [String])] = [
            ("Likes", ["likes"]), ("Comments", ["comments"]),
            ("Saves", ["saves", "saved"]), ("Shares", ["shares"])
        ]
        let values = definitions.map { title, aliases in
            (title, accountMetrics.filter { aliases.contains($0.name.lowercased()) })
        }
        guard values.contains(where: { !$0.1.isEmpty }) else { return .unavailable }

        // A composition is valid only when all parts came from the same account snapshot,
        // period and provenance. Missing components must not silently become zero.
        guard values.allSatisfy({ rows in rows.1.contains { $0.completeness == .complete && $0.value?.isFinite == true } }) else {
            return .partial
        }
        let selected = values.compactMap { title, rows -> (String, ObservedMetric)? in
            guard let metric = rows.filter({ $0.completeness == .complete && $0.value?.isFinite == true })
                .max(by: { $0.observedAt < $1.observedAt }) else { return nil }
            return (title, metric)
        }
        guard let reference = selected.first?.1,
              selected.allSatisfy({ _, metric in
                  metric.period == reference.period
                      && metric.provenance == reference.provenance
                      && abs(metric.observedAt.timeIntervalSince(reference.observedAt)) <= 1
              }) else { return .partial }

        guard selected.allSatisfy({ $0.1.value.map { $0 >= 0 } == true }) else { return .partial }
        let slices = selected.compactMap { title, metric in
            metric.value.map { EngagementSlice(id: title, title: title, value: $0) }
        }
        return slices.allSatisfy({ $0.value == 0 }) ? .zero : .available(slices)
    }

    var engagementRatePercent: Double? {
        guard let reachDefinition = Self.metrics.first(where: { $0.id == "reach" }) else { return nil }
        let interactionTotal: Double
        switch engagement {
        case .available(let slices): interactionTotal = slices.reduce(0) { $0 + $1.value }
        case .zero: interactionTotal = 0
        default: return nil
        }
        guard let reachMetric = latestMetric(for: reachDefinition),
              reachMetric.completeness == .complete,
              let reach = reachMetric.value,
              reach > 0,
              let interactionReference = latestEngagementSnapshot(),
              interactionReference.period == reachMetric.period,
              interactionReference.provenance == reachMetric.provenance,
              abs(interactionReference.observedAt.timeIntervalSince(reachMetric.observedAt)) <= 1 else {
            return nil
        }
        let rate = interactionTotal / reach * 100
        return rate.isFinite ? rate : nil
    }

    private func latestEngagementSnapshot() -> ObservedMetric? {
        ["likes", "comments", "saves", "saved", "shares"]
            .compactMap { name in
                accountMetrics.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                    .filter { $0.completeness == .complete && $0.value?.isFinite == true }
                    .max { $0.observedAt < $1.observedAt }
            }
            .max { $0.observedAt < $1.observedAt }
    }

    func mediaPoints(metricName: String) -> [MediaPoint] {
        let candidates = report.observedMetrics.filter {
            $0.mediaId != nil && $0.name.caseInsensitiveCompare(metricName) == .orderedSame
                && $0.completeness == .complete && $0.value?.isFinite == true
        }
        guard let reference = candidates.max(by: { $0.observedAt < $1.observedAt }) else { return [] }
        let comparable = candidates.filter {
            $0.period == reference.period
                && $0.provenance == reference.provenance
                && abs($0.observedAt.timeIntervalSince(reference.observedAt)) <= 60
        }
        let unique = Dictionary(comparable.compactMap { metric -> (String, ObservedMetric)? in
            guard let mediaID = metric.mediaId else { return nil }
            return (mediaID, metric)
        }, uniquingKeysWith: { first, second in
            first.observedAt >= second.observedAt ? first : second
        })
        let mediaTypes = Dictionary(report.mediaRanking.map { ($0.mediaId, $0.mediaType) }, uniquingKeysWith: { first, _ in first })
        return unique.compactMap { mediaID, metric in
            guard let value = metric.value else { return nil }
            return MediaPoint(
                id: mediaID,
                mediaType: mediaTypes[mediaID] ?? "Publication",
                value: value,
                date: metric.observedAt
            )
        }
        .sorted { $0.value > $1.value }
    }

    var accountObservationCount: Int { accountMetrics.count }

    var availableDateRange: ClosedRange<Date>? {
        guard let first = accountMetrics.map(\.observedAt).min(),
              let last = accountMetrics.map(\.observedAt).max() else { return nil }
        return first...last
    }
}
