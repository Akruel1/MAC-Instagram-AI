import Foundation
import Persistence

/// Shared envelope for Instagram tool results — always includes provenance & completeness.
public struct InstagramToolEnvelope<T: Codable & Sendable>: Codable, Sendable {
    public var ok: Bool
    public var tool: String
    public var provenance: String
    public var observedAt: Date
    public var completeness: String
    public var notes: [String]
    public var data: T?
    public var error: String?

    public init(
        ok: Bool,
        tool: String,
        provenance: String,
        observedAt: Date = Date(),
        completeness: String,
        notes: [String] = [],
        data: T? = nil,
        error: String? = nil
    ) {
        self.ok = ok
        self.tool = tool
        self.provenance = provenance
        self.observedAt = observedAt
        self.completeness = completeness
        self.notes = notes
        self.data = data
        self.error = error
    }
}

public struct ObservedMetricFact: Codable, Sendable, Equatable {
    public var name: String
    public var value: Double?
    public var period: String
    public var completeness: String
    public var status: String // complete | missing | unavailable | unsupported | actual_zero

    public init(name: String, value: Double?, period: String, completeness: MetricCompleteness) {
        self.name = name
        self.value = value
        self.period = period
        self.completeness = completeness.rawValue
        if completeness == .complete, let value, value == 0 {
            self.status = "actual_zero"
        } else {
            switch completeness {
            case .complete: self.status = "complete"
            case .missing: self.status = "missing"
            case .unavailable: self.status = "unavailable"
            case .partial: self.status = "partial"
            }
        }
    }

    public static func unsupported(_ name: String, period: String = "n/a") -> ObservedMetricFact {
        var fact = ObservedMetricFact(name: name, value: nil, period: period, completeness: .unavailable)
        fact.status = "unsupported"
        return fact
    }
}

public struct InstagramAccountToolData: Codable, Sendable {
    public var accountId: String
    public var username: String
    public var accountType: String?
    public var name: String?
    public var biography: String?
    public var website: String?
    public var followersCount: Int?
    public var followsCount: Int?
    public var mediaCount: Int?
    public var boundAccountOnly: Bool
}

public struct InstagramAnalyticsToolData: Codable, Sendable {
    public var accountId: String
    public var periodStart: Date
    public var periodEnd: Date
    public var days: Int
    public var metrics: [ObservedMetricFact]
    public var missingMetrics: [String]
    public var metaDelayNote: String
}

public struct InstagramMediaListToolData: Codable, Sendable {
    public var accountId: String
    public var items: [InstagramMediaToolItem]
    public var nextCursor: String?
    public var hasMore: Bool
    public var limit: Int
}

public struct InstagramMediaToolItem: Codable, Sendable {
    public var id: String
    public var mediaType: String
    public var mediaProductType: String?
    public var productClass: String
    public var captionPreview: String?
    public var permalink: String?
    public var timestamp: String?
    public var childrenCount: Int?
    public var carouselChildrenInsightsUnavailable: Bool
}

public struct InstagramMediaInsightsToolData: Codable, Sendable {
    public var accountId: String
    public var mediaId: String
    public var mediaIdMasked: String
    public var mediaType: String
    public var mediaProductType: String?
    public var productClass: String
    public var permalink: String?
    public var captionPreview: String?
    public var metrics: [ObservedMetricFact]
    public var unsupportedMetrics: [String]
    public var notes: [String]
    public var querySignature: String?
    public var failureKind: String?
    public var diagnostics: InstagramGraphDiagnostics?
}

/// Compact batch result for compare / multi-media insights — avoids 10 identical raw errors.
public struct InstagramMediaInsightsBatchSummary: Codable, Sendable {
    public var accountId: String
    public var totalMediaExamined: Int
    public var successfulMedia: Int
    public var failedMedia: Int
    public var coveragePercent: Double
    public var missingMetrics: [String]
    public var failureReasons: [String: Int]
    public var suppressedRepeatedFailures: Bool
    public var items: [InstagramMediaInsightsToolData]
    public var notes: [String]
}

public struct InstagramMediaRankItem: Codable, Sendable {
    public var mediaId: String
    public var permalink: String?
    public var mediaType: String
    public var productClass: String
    public var captionPreview: String?
    public var metricName: String
    public var metricValue: Double
    public var completeness: String
}

public struct InstagramRankToolData: Codable, Sendable {
    public var accountId: String
    public var metricName: String
    public var ranked: [InstagramMediaRankItem]
    public var excludedWithoutMetric: [String]
    public var sampledMediaCount: Int
    public var incompleteSample: Bool
    public var successfulInsights: Int
    public var failedInsights: Int
    public var coveragePercent: Double
    public var failureReasons: [String: Int]
    public var suppressedRepeatedFailures: Bool
    public var notes: [String]
}

public struct InstagramComparePeriodsToolData: Codable, Sendable {
    public var accountId: String
    public var metricName: String
    public var current: ObservedMetricFact
    public var previous: ObservedMetricFact
    public var delta: Double?
    public var notes: [String]
}

public struct InstagramAudienceToolData: Codable, Sendable {
    public var accountId: String
    public var metrics: [ObservedMetricFact]
    public var rawNotes: [String]
    public var available: Bool
}
