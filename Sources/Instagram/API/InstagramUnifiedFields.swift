import Foundation

/// Field / metric allowlists for Instagram API with Unified Login (`graph.facebook.com` IG User).
/// `account_type` exists on Instagram Login `/me` (graph.instagram.com) but NOT on IG User for Unified Login.
public enum InstagramUnifiedFields: Sendable {
    /// Safe IG User fields for Unified Login profile reads.
    public static let accountProfile =
        "id,username,name,biography,website,followers_count,follows_count,media_count"

    /// Minimal identity fields — enough for FK parent upsert without optional metadata.
    public static let accountIdentity = "id,username"

    /// Media object fields (not Insights).
    public static let mediaObject =
        "id,media_type,media_product_type,caption,permalink,timestamp,thumbnail_url,children{id}"

    /// Fields that must never be requested on Unified Login IG User objects.
    public static let unsupportedAccountFields: Set<String> = [
        "account_type"
    ]

    public static let unknownAccountType = "unknown"
}
