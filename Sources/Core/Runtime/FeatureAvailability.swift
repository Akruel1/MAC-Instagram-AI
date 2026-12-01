import Foundation

public enum CredentialAvailability: String, Sendable, Equatable, Codable {
    case loading
    case configured
    case notConfigured
    case accessDenied
    case error
}

public struct FeatureAvailability: Sendable, Equatable, Codable {
    public var claudeCredentialState: CredentialAvailability
    public var instagramCredentialState: CredentialAvailability
    public var claudeConfigured: Bool
    public var metaAppConfigured: Bool
    public var instagramAuthenticated: Bool
    public var ffmpegAvailable: Bool
    public var nodeAvailable: Bool
    public var pythonAvailable: Bool
    public var hermesAvailable: Bool
    public var mcpEnabled: Bool

    public init(
        claudeConfigured: Bool = false,
        claudeCredentialState: CredentialAvailability? = nil,
        instagramCredentialState: CredentialAvailability? = nil,
        metaAppConfigured: Bool = false,
        instagramAuthenticated: Bool = false,
        ffmpegAvailable: Bool = false,
        nodeAvailable: Bool = false,
        pythonAvailable: Bool = false,
        hermesAvailable: Bool = false,
        mcpEnabled: Bool = true
    ) {
        self.claudeConfigured = claudeConfigured
        self.claudeCredentialState = claudeCredentialState ?? (claudeConfigured ? .configured : .notConfigured)
        self.instagramCredentialState = instagramCredentialState ?? (instagramAuthenticated ? .configured : .notConfigured)
        self.metaAppConfigured = metaAppConfigured
        self.instagramAuthenticated = instagramAuthenticated
        self.ffmpegAvailable = ffmpegAvailable
        self.nodeAvailable = nodeAvailable
        self.pythonAvailable = pythonAvailable
        self.hermesAvailable = hermesAvailable
        self.mcpEnabled = mcpEnabled
    }
}
