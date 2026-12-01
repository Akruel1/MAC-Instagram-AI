import Foundation

/// Instagram API with Unified Login (Facebook Login for Business) public constants.
/// SUAT and App Secret must never appear in the macOS client.
public enum InstagramUnifiedConfig: Sendable {
    /// Meta App ID shared with the Cloudflare Worker.
    public static let metaAppID = "29012597965101326"

    /// Facebook Login for Business configuration ID from Meta Dashboard.
    public static let configurationID = "1696582119148070"

    /// HTTPS redirect URI controlled by the Worker (must match Meta Dashboard).
    public static let redirectURI =
        "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev/oauth/callback"

    public static let graphAPIVersion = "v27.0"
    public static let graphBaseURL = URL(string: "https://graph.facebook.com/\(graphAPIVersion)")!

    /// Official login dialog host for Unified Login (not www.instagram.com/oauth/authorize).
    public static let loginDialogBaseURL = URL(string: "https://www.facebook.com/dialog/oauth")!

    public static let workerBaseURL =
        URL(string: "https://instagram-ai-studio-token-exchange.tecca5864.workers.dev")!

    public static var createSessionURL: URL {
        workerBaseURL.appendingPathComponent("v1/unified/session")
    }

    public static func sessionURL(_ sessionID: String) -> URL {
        workerBaseURL
            .appendingPathComponent("v1/unified/session")
            .appendingPathComponent(sessionID)
    }

    public static func completeSessionURL(_ sessionID: String) -> URL {
        sessionURL(sessionID).appendingPathComponent("complete")
    }

    public static var proxyURL: URL {
        workerBaseURL.appendingPathComponent("v1/unified/proxy")
    }

    public static var disconnectURL: URL {
        workerBaseURL.appendingPathComponent("v1/unified/disconnect")
    }

    /// Permissions expected from the Meta configuration (read-only phase).
    /// Actual grants come from the Dashboard configuration, not client-requested scopes.
    public static let expectedPermissions: [String] = [
        "instagram_basic",
        "instagram_manage_insights"
    ]
}
