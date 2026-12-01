import Foundation
import Network
import Core

public struct OAuthLoopbackCallback: Sendable, Equatable {
    public let url: URL
    public let code: String?
    public let state: String?
    public let error: String?
    public let errorDescription: String?
}

public protocol OAuthCallbackListening: Sendable {
    func start(port: UInt16, path: String, expectedState: String, onReady: @escaping @Sendable () -> Void) async throws -> OAuthLoopbackCallback
    func cancel() async
}

/// Localhost HTTP listener for Instagram OAuth redirects (desktop Authorization Code flow).
public actor OAuthLoopbackServer: OAuthCallbackListening {
    public typealias Callback = OAuthLoopbackCallback

    private var listener: NWListener?
    private var continuation: CheckedContinuation<Callback, Error>?

    public init() {}

    public func start(port: UInt16 = 8765, path: String = "/oauth/callback", expectedState: String, onReady: @escaping @Sendable () -> Void = {}) async throws -> Callback {
        if listener != nil {
            throw AppError.configuration("OAuth loopback server is already running")
        }

        let parameters = NWParameters.tcp
        let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        self.listener = listener

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Callback, Error>) in
            self.continuation = cont

            listener.newConnectionHandler = { [weak self] connection in
                Task { await self?.handle(connection: connection, path: path, expectedState: expectedState) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    onReady()
                case .failed(let error):
                    Task { await self?.fail(AppError.network("OAuth loopback failed: \(error.localizedDescription)")) }
                default:
                    break
                }
            }
            listener.start(queue: .global(qos: .userInitiated))
        }
    }

    public func cancel() async {
        listener?.cancel()
        listener = nil
        if let continuation {
            self.continuation = nil
            continuation.resume(throwing: AppError.cancelled)
        }
    }

    private func fail(_ error: Error) {
        listener?.cancel()
        listener = nil
        if let continuation {
            self.continuation = nil
            continuation.resume(throwing: error)
        }
    }

    private func succeed(_ callback: Callback) {
        listener?.cancel()
        listener = nil
        if let continuation {
            self.continuation = nil
            continuation.resume(returning: callback)
        }
    }

    private func handle(connection: NWConnection, path: String, expectedState: String) {
        connection.start(queue: .global(qos: .userInitiated))
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, _, error in
            Task {
                if let error {
                    await self.fail(AppError.network(error.localizedDescription))
                    connection.cancel()
                    return
                }
                guard let data, let request = String(data: data, encoding: .utf8) else {
                    await self.respond(connection, status: 400, body: "Bad Request")
                    await self.fail(AppError.authentication("Malformed OAuth callback"))
                    return
                }

                let firstLine = request.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? ""
                let parts = firstLine.split(separator: " ")
                guard parts.count >= 2 else {
                    await self.respond(connection, status: 400, body: "Bad Request")
                    await self.fail(AppError.authentication("Malformed OAuth callback"))
                    return
                }
                let target = String(parts[1])
                guard let url = URL(string: "http://127.0.0.1:8765\(target)") else {
                    await self.respond(connection, status: 400, body: "Bad Request")
                    await self.fail(AppError.authentication("Invalid OAuth callback URL"))
                    return
                }
                guard url.path == path else {
                    await self.respond(connection, status: 404, body: "Not Found")
                    connection.cancel()
                    return
                }

                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let map = Dictionary(uniqueKeysWithValues: items.compactMap { item -> (String, String)? in
                    guard let value = item.value else { return nil }
                    return (item.name, value)
                })

                if let state = map["state"], state != expectedState {
                    await self.respond(connection, status: 400, body: "Invalid state")
                    await self.fail(AppError.authentication("Invalid OAuth state"))
                    return
                }

                var code = map["code"]
                if let raw = code, raw.hasSuffix("#_") {
                    code = String(raw.dropLast(2))
                } else if let raw = code, let hash = raw.firstIndex(of: "#") {
                    code = String(raw[..<hash])
                }

                let callback = Callback(
                    url: url,
                    code: code,
                    state: map["state"],
                    error: map["error"],
                    errorDescription: map["error_description"]?.replacingOccurrences(of: "+", with: " ")
                )

                let html = """
                <!doctype html><html><body style="font-family:-apple-system;padding:40px">
                <h2>Instagram AI Studio</h2>
                <p>Authorization complete. You can return to the app.</p>
                </body></html>
                """
                await self.respond(connection, status: 200, body: html, contentType: "text/html; charset=utf-8")
                await self.succeed(callback)
            }
        }
    }

    private func respond(
        _ connection: NWConnection,
        status: Int,
        body: String,
        contentType: String = "text/plain; charset=utf-8"
    ) {
        let reason = status == 200 ? "OK" : "Error"
        let payload = Data(body.utf8)
        let header = """
        HTTP/1.1 \(status) \(reason)\r
        Content-Type: \(contentType)\r
        Content-Length: \(payload.count)\r
        Connection: close\r
        \r

        """
        var message = Data(header.utf8)
        message.append(payload)
        connection.send(content: message, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
