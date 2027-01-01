import AurelixShared
import Foundation

public enum AurelixServiceError: LocalizedError, Sendable, Equatable {
    case invalidCredentials(String?)
    case invalidOAuthCode
    case pkceVerificationFailed
    case oauthStateMismatch
    case deviceLimitExceeded(String?)
    case membershipInactive(String?)
    case tokenReuseDetected
    case clientUpgradeRequired(String)
    case unauthorized(String?)
    case networkError(String)
    case httpError(statusCode: Int, code: String?, message: String)
    case decodingError(String)
    case keychainError(Int32)
    case hwidUnavailable
    case invalidURL(String)
    case profileNotFound(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidCredentials(let message):
            return message ?? "Invalid email or password."
        case .invalidOAuthCode:
            return "Authorization code is invalid or expired. Please try signing in again."
        case .pkceVerificationFailed:
            return "PKCE security verification failed."
        case .oauthStateMismatch:
            return "OAuth state mismatch. The sign-in attempt was rejected for your security."
        case .deviceLimitExceeded(let message):
            return message ?? "Device limit reached for this plan. Unbind an existing device or switch to another plan."
        case .membershipInactive(let message):
            return message ?? "This plan is no longer active."
        case .tokenReuseDetected:
            return "Session security alert: a previously rotated refresh token was reused. Please sign in again."
        case .clientUpgradeRequired(let message):
            return message.isEmpty ? "Please update Aurelix for macOS to the latest version." : message
        case .unauthorized(let message):
            return message ?? "Your session has expired. Please sign in again."
        case .networkError(let reason):
            return "Network error: \(reason)"
        case .httpError(let statusCode, let code, let message):
            if let code, !code.isEmpty {
                return "Server error (\(statusCode) \(code)): \(message)"
            }
            return "Server error (\(statusCode)): \(message)"
        case .decodingError(let reason):
            return "Failed to decode server response: \(reason)"
        case .keychainError(let status):
            return "macOS Keychain error (OSStatus \(status))."
        case .hwidUnavailable:
            return "Unable to read hardware platform UUID (IOPlatformUUID)."
        case .invalidURL(let url):
            return "Invalid URL: \(url)"
        case .profileNotFound(let id):
            return "Profile not found: \(id)"
        case .cancelled:
            return "Sign-in was cancelled."
        }
    }
}

public enum APIEnvironmentMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case localDev = "local_dev"
    case live = "live"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .localDev: return "Local Dev"
        case .live: return "Live Control"
        }
    }
}

public enum DeviceArchitecture: Codable, Sendable, Equatable, Hashable {
    case arm64
    case x86_64
    case unknown(String)

    public var rawValue: String {
        switch self {
        case .arm64: return "arm64"
        case .x86_64: return "x86_64"
        case .unknown(let value): return value
        }
    }

    public init(rawValue: String) {
        switch rawValue {
        case "arm64": self = .arm64
        case "x86_64": self = .x86_64
        default: self = .unknown(rawValue)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct DeviceMetadata: Codable, Sendable, Equatable {
    public let hwid: String
    public let osVersion: String
    public let arch: DeviceArchitecture
    public let appVersion: String
    public let deviceName: String

    public init(
        hwid: String,
        osVersion: String,
        arch: DeviceArchitecture,
        appVersion: String,
        deviceName: String
    ) {
        self.hwid = hwid
        self.osVersion = osVersion
        self.arch = arch
        self.appVersion = appVersion
        self.deviceName = deviceName
    }
}

public struct AuthTokens: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: Date
    public let tokenType: String

    public init(
        accessToken: String,
        refreshToken: String,
        expiresAt: Date,
        tokenType: String = "Bearer"
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.tokenType = tokenType
    }

    public func isExpired(
        now: Date = Date(),
        leeway: TimeInterval = AppDefaults.Timing.tokenExpiryLeewaySeconds
    ) -> Bool {
        expiresAt.timeIntervalSince(now) <= leeway
    }
}

public enum OAuthProvider: Sendable, Equatable, Hashable {
    case web
    case google
    case github
    case custom(String)

    public var queryValue: String? {
        switch self {
        case .web: return nil
        case .google: return "google"
        case .github: return "github"
        case .custom(let value): return value
        }
    }

    public var displayName: String {
        switch self {
        case .web: return "Browser"
        case .google: return "Google"
        case .github: return "GitHub"
        case .custom(let value): return value.capitalized
        }
    }
}

public struct UserProfile: Codable, Sendable, Equatable {
    public let id: String
    public let email: String
    public let status: String

    public init(id: String, email: String, status: String) {
        self.id = id
        self.email = email
        self.status = status
    }
}

public struct SubscriptionCredentials: Codable, Sendable, Equatable {
    public let url: String?
    public let token: String?
    public let rotatedAt: Date?
    public let nextRotationAt: Date?

    public init(
        url: String?,
        token: String?,
        rotatedAt: Date?,
        nextRotationAt: Date?
    ) {
        self.url = url
        self.token = token
        self.rotatedAt = rotatedAt
        self.nextRotationAt = nextRotationAt
    }
}

public enum MembershipStatus: Codable, Sendable, Equatable, Hashable {
    case pending
    case applied
    case partial
    case expired
    case planClosed
    case userDisabled
    case quotaExhausted
    case cancelled
    case unknown(String)

    public var rawValue: String {
        switch self {
        case .pending: return "pending"
        case .applied: return "applied"
        case .partial: return "partial"
        case .expired: return "expired"
        case .planClosed: return "plan-closed"
        case .userDisabled: return "user-disabled"
        case .quotaExhausted: return "quota-exhausted"
        case .cancelled: return "cancelled"
        case .unknown(let value): return value
        }
    }

    public init(rawValue: String) {
        switch rawValue {
        case "pending": self = .pending
        case "applied": self = .applied
        case "partial": self = .partial
        case "expired": self = .expired
        case "plan-closed": self = .planClosed
        case "user-disabled": self = .userDisabled
        case "quota-exhausted": self = .quotaExhausted
        case "cancelled": self = .cancelled
        default: self = .unknown(rawValue)
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum MembershipServiceState: Codable, Sendable, Equatable, Hashable {
    case active
    case preparing
    case limited
    case pausing
    case paused
    case expired
    case cancelled
    case unknown(String)

    public var rawValue: String {
        switch self {
        case .active: return "active"
        case .preparing: return "preparing"
        case .limited: return "limited"
        case .pausing: return "pausing"
        case .paused: return "paused"
        case .expired: return "expired"
        case .cancelled: return "cancelled"
        case .unknown(let value): return value
        }
    }

    public init(rawValue: String) {
        switch rawValue {
        case "active": self = .active
        case "preparing": self = .preparing
        case "limited": self = .limited
        case "pausing": self = .pausing
        case "paused": self = .paused
        case "expired": self = .expired
        case "cancelled": self = .cancelled
        default: self = .unknown(rawValue)
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum PlanType: Codable, Sendable, Equatable, Hashable {
    case shared
    case dedicated
    case unknown(String)

    public var rawValue: String {
        switch self {
        case .shared: return "shared"
        case .dedicated: return "dedicated"
        case .unknown(let value): return value
        }
    }

    public init(rawValue: String) {
        switch rawValue {
        case "shared": self = .shared
        case "dedicated": self = .dedicated
        default: self = .unknown(rawValue)
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum SubscriptionType: Codable, Sendable, Equatable, Hashable {
    case oneTime
    case subscription
    case unknown(String)

    public var rawValue: String {
        switch self {
        case .oneTime: return "one-time"
        case .subscription: return "subscription"
        case .unknown(let value): return value
        }
    }

    public init(rawValue: String) {
        switch rawValue {
        case "one-time": self = .oneTime
        case "subscription": self = .subscription
        default: self = .unknown(rawValue)
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct UsageSummary: Codable, Sendable, Equatable {
    public let rawUplinkBytes: Int64
    public let rawDownlinkBytes: Int64
    public let rawTotalBytes: Int64
    public let billedUplinkBytes: Int64
    public let billedDownlinkBytes: Int64
    public let billedTotalBytes: Int64
    public let collectedAt: Date
    public let complete: Bool
    public let stale: Bool
    public let period: String

    public init(
        rawUplinkBytes: Int64,
        rawDownlinkBytes: Int64,
        rawTotalBytes: Int64,
        billedUplinkBytes: Int64,
        billedDownlinkBytes: Int64,
        billedTotalBytes: Int64,
        collectedAt: Date,
        complete: Bool,
        stale: Bool,
        period: String
    ) {
        self.rawUplinkBytes = rawUplinkBytes
        self.rawDownlinkBytes = rawDownlinkBytes
        self.rawTotalBytes = rawTotalBytes
        self.billedUplinkBytes = billedUplinkBytes
        self.billedDownlinkBytes = billedDownlinkBytes
        self.billedTotalBytes = billedTotalBytes
        self.collectedAt = collectedAt
        self.complete = complete
        self.stale = stale
        self.period = period
    }
}

public struct SubscriptionPlan: Codable, Sendable, Equatable, Identifiable {
    public var id: String { membershipId }

    public let membershipId: String
    public let planId: String?
    public let planName: String
    public let planNameEn: String?
    public let planType: PlanType?
    public let subscriptionType: SubscriptionType?
    public let startsAt: Date
    public let expiresAt: Date
    public let monthlyTrafficBytes: Int64?
    public let usedTrafficBytes: Int64?
    public let connectionCode: String
    public let status: MembershipStatus
    public let serviceState: MembershipServiceState?
    public let usage: UsageSummary?
    public let rotatedAt: Date?
    public let nextRotationAt: Date?
    public let deviceLimit: Int?
    public let boundDeviceCount: Int?

    public init(
        membershipId: String,
        planId: String? = nil,
        planName: String,
        planNameEn: String? = nil,
        planType: PlanType? = nil,
        subscriptionType: SubscriptionType? = nil,
        startsAt: Date,
        expiresAt: Date,
        monthlyTrafficBytes: Int64?,
        usedTrafficBytes: Int64?,
        connectionCode: String,
        status: MembershipStatus,
        serviceState: MembershipServiceState? = nil,
        usage: UsageSummary? = nil,
        rotatedAt: Date? = nil,
        nextRotationAt: Date? = nil,
        deviceLimit: Int? = nil,
        boundDeviceCount: Int? = nil
    ) {
        self.membershipId = membershipId
        self.planId = planId
        self.planName = planName
        self.planNameEn = planNameEn
        self.planType = planType
        self.subscriptionType = subscriptionType
        self.startsAt = startsAt
        self.expiresAt = expiresAt
        self.monthlyTrafficBytes = monthlyTrafficBytes
        self.usedTrafficBytes = usedTrafficBytes
        self.connectionCode = connectionCode
        self.status = status
        self.serviceState = serviceState
        self.usage = usage
        self.rotatedAt = rotatedAt
        self.nextRotationAt = nextRotationAt
        self.deviceLimit = deviceLimit
        self.boundDeviceCount = boundDeviceCount
    }

    public var isActive: Bool {
        if let serviceState {
            switch serviceState {
            case .active, .limited, .preparing:
                return true
            case .pausing, .paused, .expired, .cancelled, .unknown:
                return false
            }
        }
        switch status {
        case .applied, .partial, .pending:
            return true
        case .expired, .planClosed, .userDisabled, .quotaExhausted, .cancelled, .unknown:
            return false
        }
    }

    /// True when the plan is paused specifically because its monthly traffic quota is exhausted
    /// (rather than expired, cancelled, closed, or disabled).
    public var isQuotaExhausted: Bool {
        status == .quotaExhausted
    }

    /// Plans shown in the Overview plan list: includes active plans as well as unexpired plans
    /// that are only paused due to exhausted traffic quota so users can see usage and buy traffic packs.
    public var isVisibleInPlanList: Bool {
        if isActive {
            return true
        }
        return isQuotaExhausted && expiresAt > Date()
    }

    /// `nil` or `0` means unlimited devices; positive integer is the hard device cap for this plan.
    public var effectiveDeviceLimit: Int? {
        guard let deviceLimit, deviceLimit > 0 else { return nil }
        return deviceLimit
    }

    /// Separates base plan quota usage from traffic pack deduction, clamping any
    /// quota-reconcile grace-window overspill to actual traffic pack usage.
    ///
    /// - Parameters:
    ///   - trafficPackDebitedBytes: Exact traffic pack bytes deducted for this membership in its
    ///     current billing period (from `GET /v1/client/traffic?kind=usage`). When `nil`, falls
    ///     back to `trafficAccount?.usedBytes ?? 0`.
    ///   - trafficAccount: Fallback account summary used only when `trafficPackDebitedBytes == nil`.
    ///   - fallbackUserInfo: Fallback `subscription-userinfo` when `monthlyTrafficBytes` is absent.
    public func quotaBreakdown(
        trafficPackDebitedBytes: Int64? = nil,
        trafficAccount: TrafficAccountSummary? = nil,
        fallbackUserInfo: SubscriptionUserInfo? = nil
    ) -> PlanQuotaBreakdown? {
        let packUsedCap = trafficPackDebitedBytes ?? trafficAccount?.usedBytes ?? 0
        if let total = monthlyTrafficBytes, total > 0 {
            let used = usedTrafficBytes ?? usage?.billedTotalBytes ?? 0
            return PlanQuotaBreakdown(
                baseTotalBytes: total,
                rawTotalUsedBytes: used,
                trafficPackUsedCapBytes: packUsedCap
            )
        }
        if let userInfo = fallbackUserInfo, userInfo.total > 0 {
            return PlanQuotaBreakdown(
                baseTotalBytes: userInfo.total,
                rawTotalUsedBytes: userInfo.usedBytes,
                trafficPackUsedCapBytes: packUsedCap
            )
        }
        return nil
    }
}

/// Separates a plan's base monthly quota usage from traffic pack deduction.
/// Any grace-window overspill beyond `baseTotalBytes + trafficPackUsedCapBytes` is clamped
/// so displayed totals stay within the user's actual plan + traffic pack allowance.
public struct PlanQuotaBreakdown: Sendable, Equatable {
    public let baseTotalBytes: Int64
    public let rawTotalUsedBytes: Int64
    public let trafficPackUsedCapBytes: Int64

    public init(
        baseTotalBytes: Int64,
        rawTotalUsedBytes: Int64,
        trafficPackUsedCapBytes: Int64 = 0
    ) {
        self.baseTotalBytes = max(0, baseTotalBytes)
        self.rawTotalUsedBytes = max(0, rawTotalUsedBytes)
        self.trafficPackUsedCapBytes = max(0, trafficPackUsedCapBytes)
    }

    /// Bytes counted against the plan's included quota, clamped to `[0, baseTotalBytes]`.
    public var baseUsedBytes: Int64 {
        min(rawTotalUsedBytes, baseTotalBytes)
    }

    /// Remaining bytes inside the plan's included quota.
    public var baseRemainingBytes: Int64 {
        max(0, baseTotalBytes - baseUsedBytes)
    }

    /// Fraction in `[0, 1]` of the plan's included quota consumed.
    public var baseUsageFraction: Double {
        guard baseTotalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(baseUsedBytes) / Double(baseTotalBytes)))
    }

    /// True once usage reaches or exceeds the plan's included quota.
    public var isBaseExhausted: Bool {
        baseTotalBytes > 0 && baseUsedBytes >= baseTotalBytes
    }

    /// Usage deducted from traffic packs for this plan, capped by actual account traffic pack usage
    /// so grace-window overspill before cutoff is not shown as phantom fractional overage.
    public var trafficPackUsedBytes: Int64 {
        let rawOverage = max(0, rawTotalUsedBytes - baseTotalBytes)
        return min(rawOverage, trafficPackUsedCapBytes)
    }

    /// Displayed total usage for this period (`baseUsedBytes + trafficPackUsedBytes`).
    public var displayTotalUsedBytes: Int64 {
        baseUsedBytes + trafficPackUsedBytes
    }

    /// Proportionally clamps uplink/downlink when grace-window overspill is trimmed so
    /// `uplink + downlink == displayTotalUsedBytes`.
    public func displayDirections(rawUplink: Int64, rawDownlink: Int64) -> (uplink: Int64, downlink: Int64) {
        let up = max(0, rawUplink)
        let down = max(0, rawDownlink)
        let rawSum = up + down
        guard rawSum > displayTotalUsedBytes, rawSum > 0 else {
            return (up, down)
        }
        let ratio = Double(displayTotalUsedBytes) / Double(rawSum)
        let cappedUp = min(displayTotalUsedBytes, Int64((Double(up) * ratio).rounded()))
        let cappedDown = max(0, displayTotalUsedBytes - cappedUp)
        return (cappedUp, cappedDown)
    }
}

public struct TrafficPackEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { operationId }

    public let operationId: String
    public let deltaBytes: Int64
    public let remainingBytes: Int64
    public let createdAt: Date

    public init(
        operationId: String,
        deltaBytes: Int64,
        remainingBytes: Int64,
        createdAt: Date
    ) {
        self.operationId = operationId
        self.deltaBytes = max(0, deltaBytes)
        self.remainingBytes = max(0, remainingBytes)
        self.createdAt = createdAt
    }

    public var usedBytes: Int64 {
        max(0, deltaBytes - remainingBytes)
    }

    public var usageFraction: Double {
        guard deltaBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(deltaBytes)))
    }
}

public struct TrafficAccountSummary: Codable, Sendable, Equatable {
    public let balanceBytes: Int64
    public let entries: [TrafficPackEntry]

    public init(balanceBytes: Int64, entries: [TrafficPackEntry]) {
        self.balanceBytes = max(0, balanceBytes)
        self.entries = entries
    }

    /// Total capacity across purchased traffic packs (falls back to `balanceBytes` if entries are absent).
    public var totalBytes: Int64 {
        let entriesTotal = entries.reduce(Int64(0)) { $0 + $1.deltaBytes }
        return max(entriesTotal, balanceBytes)
    }

    /// Total bytes consumed from the account traffic pack pool.
    public var usedBytes: Int64 {
        max(0, totalBytes - balanceBytes)
    }

    /// Usage fraction in `[0, 1]` across the traffic pack pool.
    public var usageFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    /// True when the account has purchased traffic packs or a non-zero remaining balance.
    public var hasTrafficPacks: Bool {
        totalBytes > 0 || !entries.isEmpty
    }
}

/// A single traffic-pack debit ledger entry (`kind == "usage"`) scoped to a membership and billing month.
public struct TrafficUsageEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { operationId }

    public let operationId: String
    public let revision: Int
    public let membershipId: String
    public let period: String
    /// Positive bytes deducted from the account's traffic pack pool (excludes waived grace overspill).
    public let debitedBytes: Int64
    public let createdAt: Date

    public init(
        operationId: String,
        revision: Int,
        membershipId: String,
        period: String,
        debitedBytes: Int64,
        createdAt: Date
    ) {
        self.operationId = operationId
        self.revision = revision
        self.membershipId = membershipId
        self.period = period
        self.debitedBytes = max(0, debitedBytes)
        self.createdAt = createdAt
    }

    /// Aggregates total traffic pack bytes deducted for each membership in its target `YYYY-MM` period.
    public static func debitedBytesByMembership(
        from entries: [TrafficUsageEntry],
        periodsByMembership: [String: String]
    ) -> [String: Int64] {
        var totals: [String: Int64] = [:]
        for entry in entries {
            guard let expectedPeriod = periodsByMembership[entry.membershipId],
                  entry.period == expectedPeriod else {
                continue
            }
            totals[entry.membershipId, default: 0] += entry.debitedBytes
        }
        return totals
    }
}

public struct AccountSummary: Codable, Sendable, Equatable {
    public let user: UserProfile
    public let subscription: SubscriptionCredentials?
    public let memberships: [SubscriptionPlan]
    public let deviceLimit: Int?
    public let traffic: TrafficAccountSummary?

    public init(
        user: UserProfile,
        subscription: SubscriptionCredentials?,
        memberships: [SubscriptionPlan],
        deviceLimit: Int? = nil,
        traffic: TrafficAccountSummary? = nil
    ) {
        self.user = user
        self.subscription = subscription
        self.memberships = memberships
        self.deviceLimit = deviceLimit
        self.traffic = traffic
    }

    public var primaryMembership: SubscriptionPlan? {
        memberships.first(where: \.isActive) ?? memberships.first
    }
}

public struct ClientDevice: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let membershipId: String?
    public let hwid: String
    public let deviceName: String
    public let osVersion: String
    public let arch: DeviceArchitecture
    public let appVersion: String
    public let lastSeenAt: Date
    public let createdAt: Date
    public let isCurrent: Bool

    public init(
        id: String,
        membershipId: String? = nil,
        hwid: String,
        deviceName: String,
        osVersion: String,
        arch: DeviceArchitecture,
        appVersion: String,
        lastSeenAt: Date,
        createdAt: Date,
        isCurrent: Bool
    ) {
        self.id = id
        self.membershipId = membershipId
        self.hwid = hwid
        self.deviceName = deviceName
        self.osVersion = osVersion
        self.arch = arch
        self.appVersion = appVersion
        self.lastSeenAt = lastSeenAt
        self.createdAt = createdAt
        self.isCurrent = isCurrent
    }
}

public struct SubscriptionUserInfo: Codable, Sendable, Equatable {
    public let upload: Int64
    public let download: Int64
    public let total: Int64
    public let expire: Date?

    public init(
        upload: Int64,
        download: Int64,
        total: Int64,
        expire: Date?
    ) {
        self.upload = max(0, upload)
        self.download = max(0, download)
        self.total = max(0, total)
        self.expire = expire
    }

    public var usedBytes: Int64 {
        upload + download
    }

    public var remainingBytes: Int64 {
        max(0, total - usedBytes)
    }

    public var usageFraction: Double {
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(total)))
    }

    public func isExpired(now: Date = Date()) -> Bool {
        guard let expire else { return false }
        return expire <= now
    }
}

public struct SubscriptionPayload: Sendable, Equatable {
    public let yamlContent: String
    public let userInfo: SubscriptionUserInfo?
    public let updateIntervalHours: Int?
    public let etag: String?
    public let suggestedName: String?

    public init(
        yamlContent: String,
        userInfo: SubscriptionUserInfo? = nil,
        updateIntervalHours: Int? = nil,
        etag: String? = nil,
        suggestedName: String? = nil
    ) {
        self.yamlContent = yamlContent
        self.userInfo = userInfo
        self.updateIntervalHours = updateIntervalHours
        self.etag = etag
        self.suggestedName = suggestedName
    }
}

public enum SubscriptionFetchResult: Sendable, Equatable {
    case updated(SubscriptionPayload)
    case notModified(etag: String?)
}

public enum ProfileSource: Codable, Sendable, Equatable, Hashable {
    case membership(membershipId: String)
    case subscriptionURL(String)
    case localImport
}

public struct StoredProfile: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public let fileName: String
    public let source: ProfileSource
    public var etag: String?
    public var updateIntervalHours: Int?
    public var userInfo: SubscriptionUserInfo?
    public var updatedAt: Date
    public var lastCheckedAt: Date

    public init(
        id: String,
        name: String,
        fileName: String,
        source: ProfileSource,
        etag: String? = nil,
        updateIntervalHours: Int? = nil,
        userInfo: SubscriptionUserInfo? = nil,
        updatedAt: Date = Date(),
        lastCheckedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.fileName = fileName
        self.source = source
        self.etag = etag
        self.updateIntervalHours = updateIntervalHours
        self.userInfo = userInfo
        self.updatedAt = updatedAt
        self.lastCheckedAt = lastCheckedAt
    }
}

public enum ByteCountDisplayFormatter {
    /// Uses SI decimal units (1 GB = 1,000,000,000 bytes) to match Aurelix Web & Control quotas.
    public static func formatBytes(_ bytes: Int64) -> String {
        let value = Double(max(0, bytes))
        let kb = 1000.0
        let mb = kb * 1000.0
        let gb = mb * 1000.0
        let tb = gb * 1000.0

        if value < kb {
            return String(format: "%.0f B", value)
        } else if value < mb {
            return String(format: "%.1f KB", value / kb)
        } else if value < gb {
            return String(format: "%.2f MB", value / mb)
        } else if value < tb {
            let gbVal = value / gb
            if abs(gbVal.rounded() - gbVal) < 0.005 {
                return String(format: "%.0f GB", gbVal.rounded())
            }
            return String(format: "%.2f GB", gbVal)
        } else {
            return String(format: "%.2f TB", value / tb)
        }
    }
}
