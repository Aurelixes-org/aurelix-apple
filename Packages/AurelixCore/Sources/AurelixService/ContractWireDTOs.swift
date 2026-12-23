import Foundation

public enum AurelixContractConstants {
    /// Synced from `Contracts/manifest.json` (`@aurelix/contracts` packageVersion).
    public static let contractVersion = "0.1.0"
    public static let callbackScheme = "aurelix"
    public static let oauthRedirectURI = "aurelix://auth/callback"
    public static let subscriptionClientName = "aurelix-macos"
    public static let apiBaseURLEnvKey = "AURELIX_API_BASE_URL"
    public static let defaultAPIBaseURL = URL(string: "https://aurelixes.link")!

    /// Resolves the fixed Control API base URL from:
    /// 1. Runtime environment variable `AURELIX_API_BASE_URL`
    /// 2. Build-time `Info.plist` key `AURELIX_API_BASE_URL`
    /// 3. Fallback `defaultAPIBaseURL` (`https://aurelixes.link`)
    public static func resolveAPIBaseURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> URL {
        if let envValue = environment[apiBaseURLEnvKey],
           let url = normalizedHTTPURL(from: envValue) {
            return url
        }
        if let plistValue = bundle.object(forInfoDictionaryKey: apiBaseURLEnvKey) as? String,
           let url = normalizedHTTPURL(from: plistValue) {
            return url
        }
        return defaultAPIBaseURL
    }

    private static func normalizedHTTPURL(from raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }
}

public enum ContractJSONCoding {
    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = parseISO8601(string) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date string: \(string)"
            )
        }
        return decoder
    }

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatISO8601(date))
        }
        return encoder
    }

    public static func parseISO8601(_ string: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }

    public static func formatISO8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

// MARK: - Wire DTOs mirroring Contracts/client-schemas.json & /v1/client/*

struct ClientPasswordLoginRequestDTO: Encodable, Sendable {
    let email: String
    let password: String
    let device: DeviceMetadata
}

struct ClientOAuthExchangeRequestDTO: Encodable, Sendable {
    let code: String
    let codeVerifier: String
    let redirectUri: String
    let device: DeviceMetadata
}

struct ClientAppleLoginRequestDTO: Encodable, Sendable {
    let identityToken: String
    let authorizationCode: String?
    let device: DeviceMetadata
}

struct ClientRefreshRequestDTO: Encodable, Sendable {
    let refreshToken: String
    let hwid: String
}

struct ClientLogoutRequestDTO: Encodable, Sendable {
    let refreshToken: String?
    let hwid: String
}

struct ClientAuthTokensDTO: Decodable, Sendable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
    let tokenType: String?

    func toDomain() -> AuthTokens {
        AuthTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: expiresAt,
            tokenType: tokenType ?? "Bearer"
        )
    }
}

struct ClientUserDTO: Decodable, Sendable {
    let id: String
    let email: String
    let status: String?

    func toDomain() -> UserProfile {
        UserProfile(id: id, email: email, status: status ?? "active")
    }
}

/// Mirrors `subscriptionCredentialsSchema` in `Contracts/client-schemas.json`.
struct SubscriptionCredentialsDTO: Decodable, Sendable {
    let url: String?
    let token: String?
    let rotatedAt: Date?
    let nextRotationAt: Date?

    func toDomain() -> SubscriptionCredentials {
        SubscriptionCredentials(
            url: url,
            token: token,
            rotatedAt: rotatedAt,
            nextRotationAt: nextRotationAt
        )
    }
}

/// Mirrors `usageSummarySchema` in `Contracts/client-schemas.json`.
struct UsageSummaryDTO: Decodable, Sendable {
    let rawUplinkBytes: String
    let rawDownlinkBytes: String
    let rawTotalBytes: String
    let billedUplinkBytes: String
    let billedDownlinkBytes: String
    let billedTotalBytes: String
    let collectedAt: Date
    let complete: Bool
    let stale: Bool
    let period: String

    func toDomain() -> UsageSummary {
        UsageSummary(
            rawUplinkBytes: Int64(rawUplinkBytes) ?? 0,
            rawDownlinkBytes: Int64(rawDownlinkBytes) ?? 0,
            rawTotalBytes: Int64(rawTotalBytes) ?? 0,
            billedUplinkBytes: Int64(billedUplinkBytes) ?? 0,
            billedDownlinkBytes: Int64(billedDownlinkBytes) ?? 0,
            billedTotalBytes: Int64(billedTotalBytes) ?? 0,
            collectedAt: collectedAt,
            complete: complete,
            stale: stale,
            period: period
        )
    }
}

/// Mirrors `membershipConnectionCodeSchema` in `Contracts/client-schemas.json`.
struct MembershipConnectionCodeDTO: Decodable, Sendable {
    let membershipId: String
    let planId: String?
    let planName: String
    let planNameEn: String?
    let planType: PlanType?
    let subscriptionType: SubscriptionType?
    let startsAt: Date
    let expiresAt: Date
    let monthlyTrafficBytes: String?
    let usedTrafficBytes: String?
    let usage: UsageSummaryDTO?
    let connectionCode: String
    let status: MembershipStatus
    let serviceState: MembershipServiceState?
    let rotatedAt: Date?
    let nextRotationAt: Date?
    let deviceLimit: Int?
    let boundDeviceCount: Int?

    func toDomain() -> SubscriptionPlan {
        SubscriptionPlan(
            membershipId: membershipId,
            planId: planId,
            planName: planName,
            planNameEn: planNameEn,
            planType: planType,
            subscriptionType: subscriptionType,
            startsAt: startsAt,
            expiresAt: expiresAt,
            monthlyTrafficBytes: monthlyTrafficBytes.flatMap(Int64.init),
            usedTrafficBytes: usedTrafficBytes.flatMap(Int64.init),
            connectionCode: connectionCode,
            status: status,
            serviceState: serviceState,
            usage: usage?.toDomain(),
            rotatedAt: rotatedAt,
            nextRotationAt: nextRotationAt,
            deviceLimit: deviceLimit,
            boundDeviceCount: boundDeviceCount
        )
    }
}

/// Mirrors `trafficAccountSchema` in `@aurelix/contracts/src/traffic.ts`.
struct TrafficAccountEntryDTO: Decodable, Sendable {
    let operationId: String
    let revision: Int?
    let kind: String
    let deltaBytes: String
    let remainingBytes: String?
    let membershipId: String?
    let period: String?
    let createdAt: Date

    func toPurchasePack() -> TrafficPackEntry? {
        guard kind == "purchase" else { return nil }
        return TrafficPackEntry(
            operationId: operationId,
            deltaBytes: Int64(deltaBytes) ?? 0,
            remainingBytes: remainingBytes.flatMap(Int64.init) ?? 0,
            createdAt: createdAt
        )
    }

    func toUsageEntry() -> TrafficUsageEntry? {
        guard kind == "usage",
              let membershipId, !membershipId.isEmpty,
              let period, !period.isEmpty else {
            return nil
        }
        let rawDelta = Int64(deltaBytes) ?? 0
        let debited: Int64 = rawDelta < 0
            ? (rawDelta == Int64.min ? Int64.max : -rawDelta)
            : rawDelta
        guard debited > 0 else { return nil }
        return TrafficUsageEntry(
            operationId: operationId,
            revision: revision ?? 0,
            membershipId: membershipId,
            period: period,
            debitedBytes: debited,
            createdAt: createdAt
        )
    }
}

struct TrafficAccountDTO: Decodable, Sendable {
    let balanceBytes: String
    let revision: Int?
    let entries: [TrafficAccountEntryDTO]
    let hasMore: Bool?

    func toDomain() -> TrafficAccountSummary {
        TrafficAccountSummary(
            balanceBytes: Int64(balanceBytes) ?? 0,
            entries: entries.compactMap { $0.toPurchasePack() }
        )
    }
}

/// Mirrors `clientAccountSummarySchema` (combining `accountCredentialsSchema` + `user` + `deviceLimit`).
struct ClientAccountSummaryDTO: Decodable, Sendable {
    let user: ClientUserDTO
    let subscription: SubscriptionCredentialsDTO?
    let memberships: [MembershipConnectionCodeDTO]
    let deviceLimit: Int?
    let traffic: TrafficAccountDTO?

    func toDomain() -> AccountSummary {
        AccountSummary(
            user: user.toDomain(),
            subscription: subscription?.toDomain(),
            memberships: memberships.map { $0.toDomain() },
            deviceLimit: deviceLimit,
            traffic: traffic?.toDomain()
        )
    }
}

struct ClientDeviceListDTO: Decodable, Sendable {
    let devices: [ClientDevice]
}

struct ClientBindDeviceRequestDTO: Encodable, Sendable {
    let membershipId: String
    let device: DeviceMetadata
}

struct ClientBindDeviceResponseDTO: Decodable, Sendable {
    let device: ClientDevice
}

struct ClientErrorResponseDTO: Decodable, Sendable {
    let code: String?
    let message: String?
}
