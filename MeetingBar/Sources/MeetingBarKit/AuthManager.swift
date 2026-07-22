import Foundation
import AppKit
import MeetingBarCore

@MainActor
final class AuthManager: ObservableObject {
    @Published private(set) var isAuthenticated: Bool

    private let store: TokenStore

    init(store: TokenStore = KeychainTokenStore()) {
        self.store = store
        self.isAuthenticated = store.load() != nil
    }

    /// Returns a valid access token, refreshing if needed. Throws if not authenticated.
    func currentAccessToken() async throws -> String {
        guard var tokens = store.load() else { throw AuthError.notAuthenticated }
        if PKCE.needsRefresh(expiry: tokens.expiry, now: Date()) {
            tokens = try await refresh(tokens.refreshToken)
            store.save(tokens)
        }
        return tokens.accessToken
    }

    /// Interactive PKCE authorization: system browser + loopback redirect capture.
    func authenticate() async throws {
        let verifier = PKCE.makeVerifier()
        let challenge = PKCE.challenge(for: verifier)

        let listener = LoopbackListener()
        let port = try await listener.start()
        let redirectURI = "http://127.0.0.1:\(port)"

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            .init(name: "client_id", value: Config.googleClientID),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Config.scope),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
        ]
        NSWorkspace.shared.open(components.url!)

        let code = try await listener.waitForCode()
        let tokens = try await exchange(code: code, verifier: verifier, redirectURI: redirectURI)
        store.save(tokens)
        isAuthenticated = true
    }

    func signOut() {
        store.clear()
        isAuthenticated = false
    }

    // MARK: - Token endpoint

    private func exchange(code: String, verifier: String, redirectURI: String) async throws -> TokenSet {
        try await tokenRequest(params: [
            "client_id": Config.googleClientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI,
        ])
    }

    private func refresh(_ refreshToken: String) async throws -> TokenSet {
        var tokens = try await tokenRequest(params: [
            "client_id": Config.googleClientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ])
        // Google does not resend the refresh token on refresh; keep the existing one.
        if tokens.refreshToken.isEmpty { tokens.refreshToken = refreshToken }
        return tokens
    }

    private func tokenRequest(params: [String: String]) async throws -> TokenSet {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = params
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AuthError.tokenRequestFailed
        }
        let body = try JSONDecoder().decode(TokenResponse.self, from: data)
        return TokenSet(
            accessToken: body.access_token,
            refreshToken: body.refresh_token ?? "",
            expiry: Date().addingTimeInterval(TimeInterval(body.expires_in))
        )
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int
    }

    enum AuthError: Error { case notAuthenticated, noAuthCode, tokenRequestFailed, listenerFailed, timedOut }
}

extension CharacterSet {
    static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "+&=")
        return set
    }()
}
