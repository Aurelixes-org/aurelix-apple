import AurelixShared
import Foundation
import MihomoCore

public enum ProfileSyncOutcome: Sendable, Equatable {
    case updated(StoredProfile)
    case notModified(StoredProfile)

    public var profile: StoredProfile {
        switch self {
        case .updated(let profile), .notModified(let profile):
            return profile
        }
    }

    public var didChangeContent: Bool {
        if case .updated = self { return true }
        return false
    }
}

public struct ProfileIndex: Codable, Sendable, Equatable {
    public var activeProfileId: String?
    public var profiles: [StoredProfile]

    public init(activeProfileId: String? = nil, profiles: [StoredProfile] = []) {
        self.activeProfileId = activeProfileId
        self.profiles = profiles
    }
}

/// Manages Mihomo YAML profiles under `~/Library/Application Support/Aurelix/profiles/`,
/// including ETag conditional downloads, YAML validation, `subscription-userinfo` metadata,
/// and atomic index persistence.
public actor ProfileManager {
    private let paths: AppPaths
    private var index: ProfileIndex?

    public init(paths: AppPaths = .default) {
        self.paths = paths
    }

    public func loadIndex() -> ProfileIndex {
        if let index {
            return index
        }

        if let data = try? Data(contentsOf: paths.profilesIndexFile),
           let decoded = try? ContractJSONCoding.makeDecoder().decode(ProfileIndex.self, from: data) {
            self.index = decoded
            return decoded
        }

        // Migrate legacy M1 `profiles/active.yaml` if present.
        let legacyFile = paths.profilesDirectory.appendingPathComponent("active.yaml")
        if FileManager.default.fileExists(atPath: legacyFile.path) {
            let migrated = StoredProfile(
                id: "legacy-active",
                name: "Imported Profile",
                fileName: "active.yaml",
                source: .localImport
            )
            let migratedIndex = ProfileIndex(activeProfileId: migrated.id, profiles: [migrated])
            self.index = migratedIndex
            try? saveIndex(migratedIndex)
            return migratedIndex
        }

        let empty = ProfileIndex()
        self.index = empty
        return empty
    }

    public func listProfiles() -> [StoredProfile] {
        loadIndex().profiles
    }

    public func activeProfile() -> StoredProfile? {
        let current = loadIndex()
        if let activeId = current.activeProfileId,
           let match = current.profiles.first(where: { $0.id == activeId }) {
            return match
        }
        return current.profiles.first
    }

    public func fileURL(for profile: StoredProfile) -> URL {
        paths.profilesDirectory.appendingPathComponent(profile.fileName, isDirectory: false)
    }

    public func activeProfileFileURL() -> URL? {
        guard let active = activeProfile() else { return nil }
        let url = fileURL(for: active)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func readYAML(for profileId: String) throws -> String {
        let current = loadIndex()
        guard let profile = current.profiles.first(where: { $0.id == profileId }) else {
            throw AurelixServiceError.profileNotFound(profileId)
        }
        let url = fileURL(for: profile)
        return try String(contentsOf: url, encoding: .utf8)
    }

    @discardableResult
    public func setActiveProfile(id: String) throws -> StoredProfile {
        var current = loadIndex()
        guard let profile = current.profiles.first(where: { $0.id == id }) else {
            throw AurelixServiceError.profileNotFound(id)
        }
        current.activeProfileId = id
        try saveIndex(current)
        return profile
    }

    public func deleteProfile(id: String) throws {
        var current = loadIndex()
        guard let idx = current.profiles.firstIndex(where: { $0.id == id }) else {
            throw AurelixServiceError.profileNotFound(id)
        }
        let removed = current.profiles.remove(at: idx)
        let url = fileURL(for: removed)
        try? FileManager.default.removeItem(at: url)

        if current.activeProfileId == id {
            current.activeProfileId = current.profiles.first?.id
        }
        try saveIndex(current)
    }

    @discardableResult
    public func importLocalYAML(_ yaml: String, name: String) throws -> StoredProfile {
        try MihomoConfigBuilder.validateYAML(yaml)
        try paths.ensureDirectoriesExist()

        let id = UUID().uuidString.lowercased()
        let fileName = "\(id).yaml"
        let destination = paths.profilesDirectory.appendingPathComponent(fileName, isDirectory: false)
        try yaml.write(to: destination, atomically: true, encoding: .utf8)

        let now = Date()
        let profile = StoredProfile(
            id: id,
            name: name.isEmpty ? "Local Profile" : name,
            fileName: fileName,
            source: .localImport,
            updatedAt: now,
            lastCheckedAt: now
        )

        var current = loadIndex()
        current.profiles.insert(profile, at: 0)
        current.activeProfileId = profile.id
        try saveIndex(current)
        return profile
    }

    public func syncDirectSubscription(
        url: URL,
        name: String? = nil,
        api: AurelixAPIProtocol,
        forceRefresh: Bool = false
    ) async throws -> ProfileSyncOutcome {
        let source = ProfileSource.subscriptionURL(url.absoluteString)
        let current = loadIndex()
        let existing = current.profiles.first(where: { $0.source == source })
        let etag = forceRefresh ? nil : existing?.etag

        let result = try await api.fetchDirectSubscription(url: url, ifNoneMatch: etag)
        return try applyFetchResult(
            result,
            source: source,
            existing: existing,
            fallbackName: name ?? url.host ?? "Subscription"
        )
    }

    public func syncMembershipSubscription(
        membershipId: String,
        planName: String? = nil,
        accessToken: String,
        api: AurelixAPIProtocol,
        forceRefresh: Bool = false
    ) async throws -> ProfileSyncOutcome {
        let source = ProfileSource.membership(membershipId: membershipId)
        let current = loadIndex()
        let existing = current.profiles.first(where: { $0.source == source })
        let etag = forceRefresh ? nil : existing?.etag

        let result = try await api.fetchSubscription(
            membershipId: membershipId,
            accessToken: accessToken,
            ifNoneMatch: etag
        )
        return try applyFetchResult(
            result,
            source: source,
            existing: existing,
            fallbackName: planName ?? "Aurelix Subscription"
        )
    }

    // MARK: - Internals

    private func applyFetchResult(
        _ result: SubscriptionFetchResult,
        source: ProfileSource,
        existing: StoredProfile?,
        fallbackName: String
    ) throws -> ProfileSyncOutcome {
        let now = Date()
        var current = loadIndex()

        switch result {
        case .notModified(let returnedETag):
            guard var profile = existing else {
                throw AurelixServiceError.decodingError("Received 304 Not Modified without an existing cached profile.")
            }
            profile.lastCheckedAt = now
            if let returnedETag {
                profile.etag = returnedETag
            }
            upsert(profile, into: &current, activate: true)
            try saveIndex(current)
            return .notModified(profile)

        case .updated(let payload):
            try MihomoConfigBuilder.validateYAML(payload.yamlContent)
            try paths.ensureDirectoriesExist()

            let profileId = existing?.id ?? UUID().uuidString.lowercased()
            let fileName = existing?.fileName ?? "\(profileId).yaml"
            let destination = paths.profilesDirectory.appendingPathComponent(fileName, isDirectory: false)
            try payload.yamlContent.write(to: destination, atomically: true, encoding: .utf8)

            let resolvedName: String
            if let existingName = existing?.name, !existingName.isEmpty {
                resolvedName = existingName
            } else if let suggested = payload.suggestedName, !suggested.isEmpty {
                resolvedName = suggested
            } else {
                resolvedName = fallbackName
            }

            let updated = StoredProfile(
                id: profileId,
                name: resolvedName,
                fileName: fileName,
                source: source,
                etag: payload.etag,
                updateIntervalHours: payload.updateIntervalHours,
                userInfo: payload.userInfo ?? existing?.userInfo,
                updatedAt: now,
                lastCheckedAt: now
            )

            upsert(updated, into: &current, activate: true)
            try saveIndex(current)
            return .updated(updated)
        }
    }

    private func upsert(_ profile: StoredProfile, into index: inout ProfileIndex, activate: Bool) {
        if let idx = index.profiles.firstIndex(where: { $0.id == profile.id }) {
            index.profiles[idx] = profile
        } else {
            index.profiles.insert(profile, at: 0)
        }
        if activate {
            index.activeProfileId = profile.id
        }
    }

    private func saveIndex(_ newIndex: ProfileIndex) throws {
        try paths.ensureDirectoriesExist()
        let encoder = ContractJSONCoding.makeEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(newIndex)
        try data.write(to: paths.profilesIndexFile, options: .atomic)
        self.index = newIndex
    }
}
