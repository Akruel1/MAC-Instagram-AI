import Foundation
import Persistence

/// Honest display labels for observed Instagram metrics — never fabricates values.
public enum ObservedMetricDisplay: Sendable {
    public static func label(status: String, value: Double?) -> String {
        switch status {
        case "actual_zero":
            return "0"
        case "complete":
            if let value { return formatNumber(value) }
            return "—"
        case "missing":
            return "—"
        case "unavailable":
            return "Недоступно"
        case "unsupported":
            return "Не поддерживается"
        default:
            if let value { return formatNumber(value) }
            return "—"
        }
    }

    public static func label(metric: ObservedMetric) -> String {
        if metric.completeness == .complete, let value = metric.value {
            if value == 0 { return "0" }
            return formatNumber(value)
        }
        switch metric.completeness {
        case .complete:
            return metric.value.map(formatNumber) ?? "—"
        case .missing:
            return "—"
        case .unavailable:
            return "Недоступно"
        case .partial:
            return metric.value.map(formatNumber) ?? "—"
        }
    }

    public static func label(fact: ObservedMetricFact) -> String {
        label(status: fact.status, value: fact.value)
    }

    public static func shouldWarnForZero(status: String) -> Bool {
        // Confirmed zeros are valid observations — never decorate with warning glyphs.
        status != "actual_zero" && status != "complete"
    }

    public static func explainFailureKind(_ kind: String?) -> String? {
        guard let kind, !kind.isEmpty else { return nil }
        switch kind {
        case "invalid_parameter", InstagramGraphFailureKind.invalidParameter.rawValue:
            return nil
        case "expired_media", InstagramGraphFailureKind.expiredMedia.rawValue:
            return metaPreConversionExplanation
        case "unavailable_insights", InstagramGraphFailureKind.unavailableInsights.rawValue:
            return "Insights для этой публикации недоступны (пустой набор данных Meta — это не ноль)."
        case "unsupported_metric", InstagramGraphFailureKind.unsupportedMetric.rawValue:
            return "Запрошенная метрика не поддерживается для этого типа публикации."
        case "missing_permission", InstagramGraphFailureKind.missingPermission.rawValue:
            return "Недостаточно разрешений Instagram Insights."
        default:
            return nil
        }
    }

    public static func explainMetaSubcode(_ subcode: Int?) -> String? {
        guard let subcode else { return nil }
        if subcode == 2108006 {
            return metaPreConversionExplanation
        }
        return nil
    }

    public static let metaPreConversionExplanation =
        "Статистика недоступна: публикация создана до перехода аккаунта на профессиональный (business/creator). Meta error 2108006."

    public static func coverageSummary(
        examined: Int,
        successful: Int,
        failed: Int,
        failureReasons: [String: Int]
    ) -> String {
        var lines = [
            "Публикаций в выборке: \(examined)",
            "С доступными Insights: \(successful)",
            "Без Insights: \(failed)"
        ]
        if !failureReasons.isEmpty {
            let reasons = failureReasons
                .sorted { $0.key < $1.key }
                .map { key, count -> String in
                    if key.contains("2108006") || key == "expired_media" {
                        return "\(count)× до перехода на professional (\(key))"
                    }
                    return "\(count)× \(key)"
                }
                .joined(separator: "; ")
            lines.append("Причины: \(reasons)")
        }
        return lines.joined(separator: "\n")
    }

    private static func formatNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.2f", value)
    }
}
