# Authentication, Session Security & HWID

## 1. v1 Login Architecture

Aurelix for macOS supports a unified, low-friction login experience where every login method converges to the same Keychain-stored `AuthTokens`:

1. **Native Email + Password (or Email Code)**: Direct HTTPS `POST` to Control with credentials + `DeviceMetadata` (`hwid`, OS version, CPU arch, app version).
2. **Sign in with Apple**: Native `ASAuthorizationAppleIDProvider` (Touch ID / system sheet, no browser jump) → sends `identityToken` + `DeviceMetadata` to Control.
3. **Third-Party OAuth (Google / GitHub / etc.)**: Native `ASWebAuthenticationSession` modal sheet (callback `aurelix://auth/callback`) → exchanges one-time `code` + PKCE `code_verifier` + `DeviceMetadata` with Control.

## 2. Security Invariants (RFC 8252 Desktop Best Practices)

| Threat | Mitigation |
| :--- | :--- |
| **Custom URL Scheme Hijacking** | Mandatory **PKCE (S256)**: `code_verifier` stays strictly in memory; only `code_challenge` is sent in the auth URL. `ASWebAuthenticationSession` also delivers the callback directly to the calling process. |
| **`code` Replay / Leakage** | Control issues `>= 256-bit` cryptographically random, **single-use** (atomic consume), **short-lived** (60–120s TTL) authorization codes. Long-lived tokens are never placed in callback URLs. |
| **CSRF / Login Injection** | Per-attempt random `state` verified strictly on callback. |
| **Token Theft / Session Sharing** | Tokens are bound to `(user_id, hwid)` on Control with **Refresh Token Rotation** (each refresh invalidates the previous refresh token; reuse detection revokes the device session). Stored in macOS Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. |

## 3. HWID Collection & Threat Model Boundary

- **Generation**: Read `IOPlatformUUID` via IOKit + fixed application salt → `SHA-256` hex digest (`hwid`).
- **Device Metadata**: macOS version, CPU architecture (`arm64` / `x86_64`), App version/build, and localized host name.
- **Honest Security Boundary**:
  - `hwid` is a **stable device identifier** for device-slot quota management, session auditing, and remote device revocation — **not** a secret authentication factor (a root user on their own Mac can always inspect/modify outbound requests).
  - Combining `hwid` device quotas with **Refresh Token Rotation** neutralizes practical abuse: forging distinct HWIDs exhausts device slots, while cloning one HWID across multiple machines causes refresh-token collisions and immediate session revocation.
