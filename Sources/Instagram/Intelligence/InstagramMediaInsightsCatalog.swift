import Foundation

/// Media Insights catalog for Instagram API with Unified Login (`graph.facebook.com` IG Media).
/// Source: Meta Instagram Media Insights reference (v27) — metrics by `media_product_type`.
///
/// Important distinctions:
/// - `media_type`: IMAGE | VIDEO | CAROUSEL_ALBUM | …
/// - `media_product_type`: FEED | REELS | STORY | AD — surface the object was published to
/// - Album **children** have no Insights; only the parent `CAROUSEL_ALBUM` id may.
/// - Media Insights period is auto-`lifetime` and must not carry Account Insights `metric_type`.
public enum InstagramMediaInsightsCatalog: Sendable {
    public enum ProductType: String, Sendable, Codable {
        case feed = "FEED"
        case reels = "REELS"
        case story = "STORY"
        case unknown = "UNKNOWN"
    }

    /// Default organic FEED metrics (IMAGE / VIDEO / CAROUSEL parent).
    public static let feedMetrics: [String] = [
        "reach", "views", "likes", "comments", "saved", "shares", "total_interactions"
    ]

    /// Default organic REELS metrics (excludes facebook/crossposted metrics that throw when not shared).
    public static let reelsMetrics: [String] = [
        "reach", "views", "likes", "comments", "saved", "shares", "total_interactions"
    ]

    /// Default STORY metrics without breakdown-only metrics (`navigation` needs its own request).
    public static let storyMetrics: [String] = [
        "reach", "views", "replies", "shares", "total_interactions"
    ]

    /// Smaller fallback when a full metric set returns Graph #100 Invalid parameter.
    public static let coreOrganicMetrics: [String] = [
        "reach", "likes", "comments"
    ]

    /// Minimal probe metric present on FEED / REELS / STORY.
    public static let minimalMetrics: [String] = ["reach"]

    /// Deprecated / login-type restricted / high-risk auto-request exclusions.
    public static let excluded: Set<String> = [
        "impressions", // deprecated for media after 2024-07-02
        "video_views", // removed v21+
        "total_likes", "total_comments", "total_views", // Facebook Login only
        "facebook_views", "crossposted_views", // throw when media not shared to Facebook
        "ig_reels_avg_watch_time", "ig_reels_video_view_total_time", "reels_skip_rate" // opt-in only
    ]

    /// Full compatibility matrix: metric → product types (Meta Media Insights table).
    public static let metricProductMatrix: [String: Set<ProductType>] = [
        "comments": [.feed, .reels],
        "likes": [.feed, .reels],
        "saved": [.feed, .reels],
        "reach": [.feed, .reels, .story],
        "views": [.feed, .reels, .story],
        "shares": [.feed, .reels, .story],
        "total_interactions": [.feed, .reels, .story],
        "reposts": [.feed, .reels, .story],
        "follows": [.feed, .story],
        "profile_visits": [.feed, .story],
        "profile_activity": [.feed, .story],
        "replies": [.story],
        "navigation": [.story],
        "link_clicks": [.story],
        "ig_reels_avg_watch_time": [.reels],
        "ig_reels_video_view_total_time": [.reels],
        "reels_skip_rate": [.reels],
        "crossposted_views": [.reels],
        "facebook_views": [.feed, .reels, .story]
    ]

    public static func productType(mediaType: String, mediaProductType: String?) -> ProductType {
        if let product = mediaProductType?.uppercased() {
            if product == "REELS" { return .reels }
            if product == "STORY" { return .story }
            if product == "FEED" || product == "AD" { return .feed }
        }
        switch mediaType.uppercased() {
        case "REELS": return .reels
        case "STORY": return .story
        case "IMAGE", "VIDEO", "CAROUSEL_ALBUM": return .feed
        default: return .unknown
        }
    }

    public static func supportedMetrics(for product: ProductType) -> [String] {
        switch product {
        case .feed: return feedMetrics
        case .reels: return reelsMetrics
        case .story: return storyMetrics
        case .unknown: return coreOrganicMetrics
        }
    }

    public static func isCompatible(_ metric: String, product: ProductType) -> Bool {
        let key = normalize(metric)
        if excluded.contains(key) { return false }
        if product == .unknown {
            return Set(coreOrganicMetrics).contains(key)
        }
        guard let allowed = metricProductMatrix[key] else { return false }
        return allowed.contains(product)
    }

    public static func filterRequested(
        _ requested: [String],
        for product: ProductType
    ) -> (supported: [String], unsupported: [String]) {
        let cleaned = requested
            .map(normalize)
            .filter { !$0.isEmpty }
        var supported: [String] = []
        var unsupported: [String] = []
        var seen = Set<String>()
        for metric in cleaned {
            if seen.contains(metric) { continue }
            seen.insert(metric)
            if isCompatible(metric, product: product) {
                supported.append(metric)
            } else {
                unsupported.append(metric)
            }
        }
        return (supported, unsupported)
    }

    public static func normalize(_ metric: String) -> String {
        let value = metric.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value == "saves" ? "saved" : value
    }

    /// Human-readable matrix rows for diagnostics / reports.
    public static var compatibilityMatrixRows: [(product: String, mediaTypes: String, metrics: String, notes: String)] {
        [
            ("FEED", "IMAGE, VIDEO, CAROUSEL_ALBUM (parent)", feedMetrics.joined(separator: ", "),
             "Children of albums have no Insights. Period auto-lifetime. No metric_type."),
            ("REELS", "VIDEO with media_product_type=REELS", reelsMetrics.joined(separator: ", "),
             "Omit facebook_views/crossposted_views unless shared. Period auto-lifetime."),
            ("STORY", "STORY product", storyMetrics.joined(separator: ", "),
             "~24h availability; <5 viewers → (#10). navigation needs dedicated breakdown request."),
            ("UNKNOWN", "unclassified", coreOrganicMetrics.joined(separator: ", "),
             "Conservative core organic set only.")
        ]
    }
}

/// Account-level audience-oriented metrics we may attempt (best-effort).
public enum InstagramAudienceInsightsCatalog: Sendable {
    /// Confirmed via Meta User Insights docs when demographics are enabled for the account.
    public static let attemptedMetrics: [String] = [
        "follower_demographics",
        "reached_audience_demographics",
        "engaged_audience_demographics"
    ]
}
