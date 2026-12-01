import Foundation

/// Public Instagram Login identifiers safe to ship in the client binary.
/// App Secret must NEVER appear here or anywhere in the macOS app.
public enum InstagramPublicConfig: Sendable {
    /// Shared Instagram App ID for all Instagram AI Studio users.
    public static let appID = "29012597965101326"

    /// Loopback redirect used by the desktop OAuth listener.
    /// Must match Meta App Dashboard → Instagram → Business login → OAuth redirect URIs exactly.
    public static let redirectURI = "http://127.0.0.1:8765/oauth/callback"

    public static let authorizeURL = URL(string: "https://www.instagram.com/oauth/authorize")!
    public static let shortLivedTokenURL = URL(string: "https://api.instagram.com/oauth/access_token")!
    public static let longLivedTokenURL = URL(string: "https://graph.instagram.com/access_token")!
    public static let refreshTokenURL = URL(string: "https://graph.instagram.com/refresh_access_token")!

    /// Permissions for shipped features (read-only). Publishing/messaging scopes are omitted.
    /// `instagram_business_manage_insights` is required by Analytics sync; Meta may withhold it until App Review.
    public static let connectScopes: [String] = [
        "instagram_business_basic",
        "instagram_business_manage_insights"
    ]

    public static let insightsScope = "instagram_business_manage_insights"

    /// Production token-exchange HTTPS URL (Cloudflare Worker).
    /// Override at runtime with `INSTAGRAM_TOKEN_EXCHANGE_URL` if needed.
    public static let bundledTokenExchangeURL =
        URL(string: "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/v1/instagram/exchange")
}
