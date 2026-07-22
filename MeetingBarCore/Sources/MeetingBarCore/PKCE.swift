import Foundation
import CryptoKit

public enum PKCE {
    /// Random high-entropy code verifier, base64url of 32 random bytes (43 chars).
    public static func makeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    /// code_challenge = base64url(SHA256(verifier)).
    public static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URL(Data(digest))
    }

    /// True when the access token is expired or within a 60s safety buffer.
    public static func needsRefresh(expiry: Date, now: Date) -> Bool {
        now >= expiry.addingTimeInterval(-60)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
