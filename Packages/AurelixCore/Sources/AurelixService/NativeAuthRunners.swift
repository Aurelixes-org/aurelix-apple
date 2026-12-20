import AppKit
import AuthenticationServices
import Foundation

/// Runs `ASWebAuthenticationSession` for desktop OAuth flows (`aurelix://auth/callback`).
@MainActor
public final class OAuthWebAuthSessionRunner: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var activeSession: ASWebAuthenticationSession?

    public override init() {
        super.init()
    }

    public func authenticate(
        url: URL,
        callbackURLScheme: String = AurelixContractConstants.callbackScheme
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = Self.makeSession(
                url: url,
                callbackURLScheme: callbackURLScheme,
                continuation: continuation,
                onComplete: { [weak self] in
                    Task { @MainActor in
                        self?.activeSession = nil
                    }
                }
            )

            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session

            if !session.start() {
                self.activeSession = nil
                continuation.resume(throwing: AurelixServiceError.networkError("Failed to start ASWebAuthenticationSession."))
            }
        }
    }

    /// Created in a `nonisolated` context so Swift 6 does not attach a `@MainActor`
    /// `_dispatch_assert_queue` check to `ASWebAuthenticationSession`'s background XPC callback.
    private nonisolated static func makeSession(
        url: URL,
        callbackURLScheme: String,
        continuation: CheckedContinuation<URL, Error>,
        onComplete: @escaping @Sendable () -> Void
    ) -> ASWebAuthenticationSession {
        ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: callbackURLScheme
        ) { callbackURL, error in
            onComplete()

            if let error {
                let nsError = error as NSError
                if nsError.domain == ASWebAuthenticationSessionErrorDomain,
                   nsError.code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                    continuation.resume(throwing: AurelixServiceError.cancelled)
                } else {
                    continuation.resume(throwing: AurelixServiceError.networkError(error.localizedDescription))
                }
                return
            }

            guard let callbackURL else {
                continuation.resume(throwing: AurelixServiceError.invalidOAuthCode)
                return
            }
            continuation.resume(returning: callbackURL)
        }
    }

    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
    }
}

/// Runs native Sign in with Apple (`ASAuthorizationAppleIDProvider`) on macOS.
public struct AppleSignInCredentialResult: Sendable, Equatable {
    public let identityToken: String
    public let authorizationCode: String?

    public init(identityToken: String, authorizationCode: String?) {
        self.identityToken = identityToken
        self.authorizationCode = authorizationCode
    }
}

@MainActor
public final class AppleSignInRunner: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<AppleSignInCredentialResult, Error>?

    public override init() {
        super.init()
    }

    public func signIn() async throws -> AppleSignInCredentialResult {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let provider = ASAuthorizationAppleIDProvider()
            let request = provider.createRequest()
            request.requestedScopes = [.email, .fullName]

            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    public func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
    }

    public func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken,
              let identityToken = String(data: tokenData, encoding: .utf8) else {
            continuation?.resume(throwing: AurelixServiceError.invalidCredentials("Apple Sign-In did not return an identity token."))
            continuation = nil
            return
        }

        let authCode = credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        continuation?.resume(returning: AppleSignInCredentialResult(identityToken: identityToken, authorizationCode: authCode))
        continuation = nil
    }

    public func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        let nsError = error as NSError
        if nsError.domain == ASAuthorizationError.errorDomain,
           nsError.code == ASAuthorizationError.canceled.rawValue {
            continuation?.resume(throwing: AurelixServiceError.cancelled)
        } else {
            continuation?.resume(throwing: AurelixServiceError.networkError(error.localizedDescription))
        }
        continuation = nil
    }
}
