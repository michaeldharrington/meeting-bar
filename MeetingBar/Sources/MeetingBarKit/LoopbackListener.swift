import Foundation
import Network

/// One-shot local HTTP listener that captures the OAuth `code` from the loopback redirect.
final class LoopbackListener {
    private var listener: NWListener?
    private var codeContinuation: CheckedContinuation<String, Error>?
    private var finished = false

    /// Starts on an ephemeral 127.0.0.1 port and returns that port number.
    func start() async throws -> UInt16 {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        return try await withCheckedThrowingContinuation { cont in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let port = listener.port?.rawValue {
                        cont.resume(returning: port)
                    } else {
                        cont.resume(throwing: AuthManager.AuthError.listenerFailed)
                    }
                case .failed(let error):
                    cont.resume(throwing: error)
                default:
                    break
                }
            }
            listener.start(queue: .main)
        }
    }

    /// Suspends until the browser hits the redirect (or the timeout elapses),
    /// then returns the `code`. Cancels the listener on completion either way.
    func waitForCode(timeout: TimeInterval = 180) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            self.codeContinuation = cont
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.finish(with: .failure(AuthManager.AuthError.timedOut))
            }
        }
    }

    /// Resumes the waiting continuation exactly once and tears down the listener.
    private func finish(with result: Result<String, Error>) {
        guard !finished else { return }
        finished = true
        listener?.cancel()
        listener = nil
        switch result {
        case .success(let code): codeContinuation?.resume(returning: code)
        case .failure(let error): codeContinuation?.resume(throwing: error)
        }
        codeContinuation = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let code = Self.parseCode(from: request)

            let body = "Meeting Bar is connected. You can close this tab."
            let response = """
            HTTP/1.1 200 OK\r
            Content-Type: text/plain\r
            Content-Length: \(body.utf8.count)\r
            Connection: close\r
            \r
            \(body)
            """
            connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })

            if let code {
                self.finish(with: .success(code))
            } else {
                self.finish(with: .failure(AuthManager.AuthError.noAuthCode))
            }
        }
    }

    /// Parses `code` from the request line: "GET /?code=XYZ&... HTTP/1.1".
    static func parseCode(from request: String) -> String? {
        guard let firstLine = request.split(separator: "\r\n", omittingEmptySubsequences: false).first
        else { return nil }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let path = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(path)") else { return nil }
        return comps.queryItems?.first(where: { $0.name == "code" })?.value
    }
}
