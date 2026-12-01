import Foundation
import Core

/// Client for the server-side Instagram token exchange.
/// App Secret stays on the exchange service — never in this macOS binary.
public struct InstagramTokenExchangeClient: Sendable {
    public struct ExchangeResult: Sendable, Equatable, Codable {
        public var accessToken: String
        public var userID: String?
        public var permissions: [String]
        public var expiresIn: TimeInterval?
        public var tokenType: String?

        public init(
            accessToken: String,
            userID: String? = nil,
            permissions: [String] = [],
            expiresIn: TimeInterval? = nil,
            tokenType: String? = nil
        ) {
            self.accessToken = accessToken
            self.userID = userID
            self.permissions = permissions
            self.expiresIn = expiresIn
            self.tokenType = tokenType
        }
    }

    private let baseURL: URL
    private let http: HTTPClient

    public init(baseURL: URL, http: HTTPClient = URLSessionHTTPClient()) {
        self.baseURL = baseURL
        self.http = http
    }

    public func exchange(code: String, redirectURI: String) async throws -> ExchangeResult {
        let cleaned = code.hasSuffix("#_") ? String(code.dropLast(2)) : code
        var request = URLRequest(url: baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let body: [String: String] = [
            "code": cleaned,
            "redirect_uri": redirectURI,
            "client_id": InstagramPublicConfig.appID
        ]
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await http.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppError.network("Invalid token exchange response")
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let text = String(data: data, encoding: .utf8)
            // Never log full bodies that might contain tokens; classifier uses status + short body.
            throw ErrorClassifier.classifyHTTP(status: httpResponse.statusCode, body: text)
        }

        struct Envelope: Decodable {
            let access_token: String
            let user_id: FlexString?
            let permissions: FlexPermissions?
            let expires_in: TimeInterval?
            let token_type: String?
        }
        let decoded = try JSONDecoder().decode(Envelope.self, from: data)
        return ExchangeResult(
            accessToken: decoded.access_token,
            userID: decoded.user_id?.value,
            permissions: decoded.permissions?.values ?? [],
            expiresIn: decoded.expires_in,
            tokenType: decoded.token_type
        )
    }
}

private struct FlexString: Decodable {
    let value: String
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let s = try? container.decode(String.self) {
            value = s
        } else if let i = try? container.decode(Int64.self) {
            value = String(i)
        } else {
            throw DecodingError.typeMismatch(String.self, .init(codingPath: decoder.codingPath, debugDescription: "Expected string or int"))
        }
    }
}

private struct FlexPermissions: Decodable {
    let values: [String]
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let s = try? container.decode(String.self) {
            values = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        } else if let arr = try? container.decode([String].self) {
            values = arr
        } else {
            values = []
        }
    }
}
