import CryptoKit
import Foundation
import Security

/// RFC 7636 PKCE (S256) challenge + random CSRF `state` for desktop OAuth flows.
public struct PKCEChallenge: Sendable, Equatable {
    public let codeVerifier: String
    public let codeChallenge: String
    public let codeChallengeMethod: String
    public let state: String

    public init(
        codeVerifier: String,
        codeChallenge: String,
        codeChallengeMethod: String = "S256",
        state: String
    ) {
        self.codeVerifier = codeVerifier
        self.codeChallenge = codeChallenge
        self.codeChallengeMethod = codeChallengeMethod
        self.state = state
    }

    public static func generate() throws -> PKCEChallenge {
        let verifier = try randomBase64URLString(byteCount: 32)
        let state = try randomBase64URLString(byteCount: 32)
        let challenge = deriveS256Challenge(from: verifier)
        return PKCEChallenge(
            codeVerifier: verifier,
            codeChallenge: challenge,
            codeChallengeMethod: "S256",
            state: state
        )
    }

    public static func deriveS256Challenge(from codeVerifier: String) -> String {
        let digest = SHA256.hash(data: Data(codeVerifier.utf8))
        return base64URLEncode(Data(digest))
    }

    public static func verify(codeVerifier: String, against codeChallenge: String) -> Bool {
        deriveS256Challenge(from: codeVerifier) == codeChallenge
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func randomBase64URLString(byteCount: Int) throws -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        guard status == errSecSuccess else {
            throw AurelixServiceError.keychainError(status)
        }
        return base64URLEncode(Data(bytes))
    }
}
