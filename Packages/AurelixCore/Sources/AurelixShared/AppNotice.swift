import Foundation

/// Typed, localization-ready user-facing notices and errors emitted by business logic.
/// All display copy is resolved in the UI i18n layer (`App/UI/i18n/`) according to the active language.
public enum AppNotice: Equatable, Sendable {
    // Connection eligibility & policy enforcement
    case accountDisabled
    case noActivePlan
    case planQuotaExhausted(planName: String)
    case deviceLimitExceeded(planName: String?, limit: Int?)
    case planInactive
    case autoDisconnectedAccountDisabled
    case autoDisconnectedPlanExpired
    case autoDisconnectedQuotaExhausted(planName: String)
    case autoDisconnectedDeviceUnbound(planName: String)

    // Settings & local controls
    case tunHelperRequired
    case helperUpdateRequired
    case helperUnavailable(detail: String)
    case helperRejected(detail: String)
    case invalidPortRange
    case invalidCustomRuleInput
    case launchAtLoginFailed(detail: String)
    case helperInstallFailed(detail: String)
    case helperDaemonDidNotStart

    // Account, auth & subscription
    case signInRequiredToSync
    case noActiveMembershipToSync
    case invalidCredentials
    case sessionExpired
    case oauthSecurityFailed
    case tokenReuseDetected
    case networkError(detail: String)
    case invalidURL(String)
    case invalidConfigYAML
    case kernelUnavailable
    case kernelNotReady
    case systemProxyFailed(detail: String)

    // Generic fallback for unexpected OS/server errors
    case serverError(statusCode: Int, message: String)
    case raw(String)
}
