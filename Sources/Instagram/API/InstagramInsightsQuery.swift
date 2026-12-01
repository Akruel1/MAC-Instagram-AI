import Foundation
import Core

/// Instagram Insights surfaces — do not mix request shapes across these.
public enum InstagramDataSurface: String, Sendable {
    case accountInsights
    case mediaInsights
    case mediaFields
}

public enum InstagramInsightsMetricType: String, Sendable {
    case totalValue = "total_value"
    case timeSeries = "time_series"
}

/// Compatibility tables for Instagram User (account) insights.
/// Source: Meta Instagram User Insights (v27) — total_value-only vs dual-type metrics.
public enum InstagramAccountInsightsCatalog: Sendable {
    /// Metrics that require `metric_type=total_value` (time_series unsupported).
    public static let totalValueOnly: Set<String> = [
        "views", "likes", "comments", "saves", "shares",
        "accounts_engaged", "total_interactions", "replies", "reposts",
        "profile_links_taps", "follows_and_unfollows"
    ]

    /// Metrics that support both `total_value` and `time_series`.
    public static let dualType: Set<String> = [
        "reach"
    ]

    /// Deprecated — do not request on modern Graph versions.
    public static let deprecated: Set<String> = [
        "impressions"
    ]

    public static func requiresTotalValue(_ metric: String) -> Bool {
        totalValueOnly.contains(metric.lowercased())
    }

    public static func supportsTimeSeries(_ metric: String) -> Bool {
        dualType.contains(metric.lowercased())
    }
}

public struct InstagramInsightsQueryPlan: Sendable, Equatable {
    public var surface: InstagramDataSurface
    public var metrics: [String]
    public var period: String
    public var metricType: InstagramInsightsMetricType?
    public var since: Date?
    public var until: Date?

    public init(
        surface: InstagramDataSurface,
        metrics: [String],
        period: String,
        metricType: InstagramInsightsMetricType?,
        since: Date? = nil,
        until: Date? = nil
    ) {
        self.surface = surface
        self.metrics = metrics
        self.period = period
        self.metricType = metricType
        self.since = since
        self.until = until
    }

    public func queryItems() -> [String: String] {
        var query: [String: String] = [
            "metric": metrics.joined(separator: ",")
        ]
        // Empty period → omit. Media Insights default is omit (Meta auto-lifetime).
        if !period.isEmpty {
            query["period"] = period
        }
        // Media Insights must never send Account Insights metric_type.
        if surface != .mediaInsights, let metricType {
            query["metric_type"] = metricType.rawValue
        }
        if let since {
            query["since"] = String(Int(since.timeIntervalSince1970))
        }
        if let until {
            query["until"] = String(Int(until.timeIntervalSince1970))
        }
        return query
    }

    public var signature: String {
        let metricKey = metrics.joined(separator: ",")
        let periodKey = surface == .mediaInsights && period.isEmpty ? "auto_lifetime" : period
        let typeKey = metricType?.rawValue ?? "none"
        return "\(surface.rawValue)|\(metricKey)|period=\(periodKey)|metric_type=\(typeKey)"
    }
}

public enum InstagramInsightsQueryBuilder: Sendable {
    /// Build one or more account-insights requests that Meta will accept.
    /// total_value-only metrics are never mixed into a time_series request.
    public static func accountPlans(
        requestedMetrics: [String],
        period: String = "day",
        preferTimeSeriesForReach: Bool = false,
        since: Date? = nil,
        until: Date? = nil
    ) -> [InstagramInsightsQueryPlan] {
        let cleaned = requestedMetrics
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && !InstagramAccountInsightsCatalog.deprecated.contains($0) }

        var totalValueMetrics: [String] = []
        var timeSeriesMetrics: [String] = []

        for metric in cleaned {
            if InstagramAccountInsightsCatalog.requiresTotalValue(metric) {
                totalValueMetrics.append(metric)
            } else if InstagramAccountInsightsCatalog.supportsTimeSeries(metric), preferTimeSeriesForReach {
                timeSeriesMetrics.append(metric)
            } else {
                // Dual-type (e.g. reach) defaults to total_value when mixed with interaction totals.
                totalValueMetrics.append(metric)
            }
        }

        var plans: [InstagramInsightsQueryPlan] = []
        if !totalValueMetrics.isEmpty {
            plans.append(
                InstagramInsightsQueryPlan(
                    surface: .accountInsights,
                    metrics: totalValueMetrics,
                    period: period,
                    metricType: .totalValue,
                    since: since,
                    until: until
                )
            )
        }
        if !timeSeriesMetrics.isEmpty {
            plans.append(
                InstagramInsightsQueryPlan(
                    surface: .accountInsights,
                    metrics: timeSeriesMetrics,
                    period: period,
                    metricType: .timeSeries,
                    since: since,
                    until: until
                )
            )
        }
        return plans
    }

    /// Media insights — separate surface from account insights / media fields.
    /// Default: omit `period` (Meta auto-lifetime) and never set `metric_type`.
    public static func mediaPlan(metrics: [String], period: String? = nil) -> InstagramInsightsQueryPlan {
        InstagramInsightsQueryPlan(
            surface: .mediaInsights,
            metrics: metrics.map { InstagramMediaInsightsCatalog.normalize($0) },
            period: period ?? "",
            metricType: nil
        )
    }

    /// Typed attempt ladder for a media product: primary compatible set → strictly narrower fallbacks.
    /// Never widens the metric set after a failure (that re-triggers the same Graph #100 pattern).
    public static func mediaAttemptPlans(
        product: InstagramMediaInsightsCatalog.ProductType,
        requestedMetrics: [String]?
    ) -> [InstagramInsightsQueryPlan] {
        let defaults = InstagramMediaInsightsCatalog.supportedMetrics(for: product)
        let requested = (requestedMetrics?.isEmpty == false) ? requestedMetrics! : defaults
        let primary = InstagramMediaInsightsCatalog.filterRequested(requested, for: product).supported
        var plans: [InstagramInsightsQueryPlan] = []
        var seen = Set<String>()

        func append(_ metrics: [String]) {
            guard !metrics.isEmpty else { return }
            let plan = mediaPlan(metrics: metrics)
            if seen.insert(plan.signature).inserted {
                plans.append(plan)
            }
        }

        append(primary)

        let primarySet = Set(primary)
        let core = InstagramMediaInsightsCatalog.filterRequested(
            InstagramMediaInsightsCatalog.coreOrganicMetrics,
            for: product
        ).supported.filter { primarySet.contains($0) }
        if core.count < primary.count {
            append(core)
        }

        let minimal = InstagramMediaInsightsCatalog.filterRequested(
            InstagramMediaInsightsCatalog.minimalMetrics,
            for: product
        ).supported.filter { primarySet.contains($0) }
        let lastCount = plans.last?.metrics.count ?? primary.count
        if !minimal.isEmpty, minimal.count < lastCount {
            append(minimal)
        }
        return plans
    }
}

/// Structured Graph failure kinds for tool diagnostics (not auth by default for #100).
public enum InstagramGraphFailureKind: String, Sendable, Codable {
    case unsupportedField = "unsupported_field"
    case unsupportedMetric = "unsupported_metric"
    case invalidParameter = "invalid_parameter"
    case missingPermission = "missing_permission"
    case unavailableInsights = "unavailable_insights"
    case expiredMedia = "expired_media"
    case invalidAccountId = "invalid_account_id"
    case expiredAuthorization = "expired_authorization"
    case rateLimited = "rate_limited"
    case networkError = "network_error"
    case unknown = "unknown"
}

/// Sanitized Graph diagnostics — never includes tokens/secrets.
public struct InstagramGraphDiagnostics: Sendable, Codable, Equatable {
    public var kind: InstagramGraphFailureKind
    public var httpStatus: Int?
    public var metaCode: Int?
    public var metaSubcode: Int?
    public var message: String
    public var fbtraceId: String?
    public var endpoint: String?
    public var mediaIdMasked: String?
    public var mediaType: String?
    public var mediaProductType: String?
    public var requestedMetrics: [String]?
    public var queryParameters: [String: String]?
    public var querySignature: String?

    public static func maskMediaID(_ id: String) -> String {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 8 else { return "****" }
        return String(trimmed.prefix(4)) + "…" + String(trimmed.suffix(4))
    }
}

public enum InstagramGraphErrorClassifier: Sendable {
    public static func classifyInsightsFailure(status: Int, body: String?) -> AppError {
        classifyGraphFailure(status: status, body: body, surface: .accountInsights)
    }

    /// Classifies Meta Graph failures for Unified Login without treating field-compatibility as auth.
    public static func classifyGraphFailure(
        status: Int,
        body: String?,
        surface: InstagramDataSurface? = nil
    ) -> AppError {
        let diagnostics = diagnose(status: status, body: body, surface: surface)
        return appError(from: diagnostics)
    }

    public static func diagnose(
        status: Int,
        body: String?,
        surface: InstagramDataSurface? = nil,
        endpoint: String? = nil,
        mediaID: String? = nil,
        mediaType: String? = nil,
        mediaProductType: String? = nil,
        requestedMetrics: [String]? = nil,
        queryParameters: [String: String]? = nil,
        querySignature: String? = nil
    ) -> InstagramGraphDiagnostics {
        let text = body ?? ""
        let meta = extractMetaError(text)
        let message = meta.message ?? sanitize(text)
        var kind = failureKind(status: status, message: message, code: meta.code, surface: surface)
        if meta.subcode == 2108006 {
            kind = .expiredMedia
        }
        let safeQuery = queryParameters?.filter { $0.key.lowercased() != "access_token" }
        return InstagramGraphDiagnostics(
            kind: kind,
            httpStatus: status,
            metaCode: meta.code,
            metaSubcode: meta.subcode,
            message: short(message),
            fbtraceId: meta.fbtraceId,
            endpoint: endpoint,
            mediaIdMasked: mediaID.map(InstagramGraphDiagnostics.maskMediaID),
            mediaType: mediaType,
            mediaProductType: mediaProductType,
            requestedMetrics: requestedMetrics,
            queryParameters: safeQuery,
            querySignature: querySignature
        )
    }

    public static func failureKind(
        status: Int,
        message: String,
        code: Int? = nil,
        surface: InstagramDataSurface? = nil
    ) -> InstagramGraphFailureKind {
        if status == 401
            || message.localizedCaseInsensitiveContains("session has expired")
            || message.localizedCaseInsensitiveContains("invalid oauth")
            || message.localizedCaseInsensitiveContains("error validating access token") {
            return .expiredAuthorization
        }
        if status == 429 || message.localizedCaseInsensitiveContains("rate limit") {
            return .rateLimited
        }
        if extractNonexistingField(message) != nil
            || message.localizedCaseInsensitiveContains("nonexisting field")
            || message.localizedCaseInsensitiveContains("non-existing field") {
            return .unsupportedField
        }
        if message.localizedCaseInsensitiveContains("invalid parameter") {
            return .invalidParameter
        }
        if message.localizedCaseInsensitiveContains("metric_type")
            || (message.localizedCaseInsensitiveContains("total_value") && surface == .accountInsights) {
            return .invalidParameter
        }
        if message.localizedCaseInsensitiveContains("unsupported")
            && message.localizedCaseInsensitiveContains("metric") {
            return .unsupportedMetric
        }
        if message.localizedCaseInsensitiveContains("not enough viewers")
            || message.localizedCaseInsensitiveContains("insights are not available")
            || (code == 10 && message.localizedCaseInsensitiveContains("viewers")) {
            return .unavailableInsights
        }
        if code == 100 && (message.localizedCaseInsensitiveContains("invalid parameter")) {
            // Live Meta often returns bare "Invalid parameter" with subcode 2108006
            // (media posted before business conversion). Prefer expiredMedia when hinted.
        }
        if message.localizedCaseInsensitiveContains("posted before")
            || message.localizedCaseInsensitiveContains("business account conversion")
            || message.localizedCaseInsensitiveContains("story insights") && message.localizedCaseInsensitiveContains("expired") {
            return .expiredMedia
        }
        if status == 403
            || message.localizedCaseInsensitiveContains("(#10)")
            || message.localizedCaseInsensitiveContains("permission") {
            return .missingPermission
        }
        if message.localizedCaseInsensitiveContains("invalid user id")
            || (message.localizedCaseInsensitiveContains("does not exist")
                && message.localizedCaseInsensitiveContains("user")) {
            return .invalidAccountId
        }
        if code == 100 || message.localizedCaseInsensitiveContains("(#100)") {
            return .invalidParameter
        }
        if status >= 500 {
            return .networkError
        }
        return .unknown
    }

    public static func appError(from diagnostics: InstagramGraphDiagnostics) -> AppError {
        let detail = diagnostics.message
        switch diagnostics.kind {
        case .expiredAuthorization:
            return .authentication("Instagram authorization expired or invalid — reconnect Unified Login. (\(detail))")
        case .rateLimited:
            return .rateLimited(retryAfter: nil)
        case .unsupportedField:
            let field = extractNonexistingField(detail).map { " '\($0)'" } ?? ""
            return .validation(
                "Instagram API compatibility error: field\(field) is not supported on this Graph object for Unified Login (v27). This is not an authorization failure."
            )
        case .unsupportedMetric:
            return .validation("Instagram unsupported metric for this object/period. (\(detail))")
        case .invalidParameter:
            return .validation(
                "Instagram Graph API (#100) invalid_parameter — Media/Account Insights query shape rejected. Check metrics and parameters for this object type. (\(detail))"
            )
        case .missingPermission:
            return .authorization("Instagram permission denied for this Graph call. (\(detail))")
        case .unavailableInsights:
            return .incomplete("Instagram insights unavailable for this media (empty or insufficient viewers). (\(detail))")
        case .expiredMedia:
            return .incomplete(
                "\(ObservedMetricDisplay.metaPreConversionExplanation) (\(detail))"
            )
        case .invalidAccountId:
            return .notFound("Invalid Instagram account ID. (\(detail))")
        case .networkError:
            return .network("Instagram Graph server/network error. (\(detail))")
        case .unknown:
            return .validation("Instagram Graph request failed. (\(detail))")
        }
    }

    public static func extractNonexistingField(_ message: String) -> String? {
        let patterns = [
            #"nonexisting field \(([^)]+)\)"#,
            #"non-existing field \(([^)]+)\)"#,
            #"unknown field \(([^)]+)\)"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: message) {
                return String(message[range])
            }
        }
        return nil
    }

    private static func extractMetaError(_ body: String) -> (message: String?, code: Int?, subcode: Int?, fbtraceId: String?) {
        guard let data = body.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (nil, nil, nil, nil)
        }
        let error = (json["error"] as? [String: Any]) ?? json
        let message = error["message"] as? String
        let code = error["code"] as? Int
        let subcode = error["error_subcode"] as? Int
        let fbtrace = error["fbtrace_id"] as? String
        return (message, code, subcode, fbtrace)
    }

    private static func sanitize(_ text: String) -> String {
        String(text.prefix(400))
            .replacingOccurrences(of: "access_token=[^&\\s\"]+", with: "access_token=[REDACTED]", options: .regularExpression)
    }

    private static func short(_ text: String) -> String {
        let cleaned = text
            .replacingOccurrences(of: "\\", with: "")
            .replacingOccurrences(of: "\"", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(cleaned.prefix(220))
    }
}
