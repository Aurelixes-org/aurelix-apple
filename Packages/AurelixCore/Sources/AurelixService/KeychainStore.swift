import Foundation
import Security

public protocol KeychainStoreProtocol: Sendable {
    func saveData(_ data: Data, forKey key: String) throws
    func loadData(forKey key: String) throws -> Data?
    func deleteValue(forKey key: String) throws
}

public extension KeychainStoreProtocol {
    func saveCodable<T: Encodable>(_ value: T, forKey key: String) throws {
        let data = try ContractJSONCoding.makeEncoder().encode(value)
        try saveData(data, forKey: key)
    }

    func loadCodable<T: Decodable>(_ type: T.Type, forKey key: String) throws -> T? {
        guard let data = try loadData(forKey: key) else { return nil }
        do {
            return try ContractJSONCoding.makeDecoder().decode(type, from: data)
        } catch {
            throw AurelixServiceError.decodingError(error.localizedDescription)
        }
    }
}

/// macOS Keychain storage backed by Security.framework with
/// `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
public struct KeychainStore: KeychainStoreProtocol, Sendable {
    public static let productionService = "link.aurelixes.macos"
    public static let developmentService = "link.aurelixes.macos.dev"

    public let service: String

    public init(service: String = KeychainStore.defaultService()) {
        self.service = service
    }

    /// Resolves the default Keychain service name, isolating Debug / `Aurelix-Dev` builds
    /// from the production `/Applications/Aurelix.app` Keychain entry so local development
    /// logins and logouts never revoke or overwrite the active production session.
    public static func defaultService(bundle: Bundle = .main) -> String {
        #if DEBUG
        let isDebug = true
        #else
        let isDebug = false
        #endif
        return resolveService(
            executableName: bundle.executableURL?.lastPathComponent,
            bundleName: bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
            isDebug: isDebug
        )
    }

    public static func resolveService(
        executableName: String?,
        bundleName: String?,
        isDebug: Bool
    ) -> String {
        if isDebug || executableName == "Aurelix-Dev" || bundleName == "Aurelix-Dev" {
            return developmentService
        }
        return productionService
    }

    public func saveData(_ data: Data, forKey key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data,
        ]

        let addStatus = SecItemAdd(query as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return
        }

        if addStatus == errSecDuplicateItem {
            let matchQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: key,
            ]
            let updateAttributes: [String: Any] = [
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                kSecValueData as String: data,
            ]
            let updateStatus = SecItemUpdate(matchQuery as CFDictionary, updateAttributes as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw AurelixServiceError.keychainError(updateStatus)
            }
            return
        }

        throw AurelixServiceError.keychainError(addStatus)
    }

    public func loadData(forKey key: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw AurelixServiceError.keychainError(status)
        }
        return result as? Data
    }

    public func deleteValue(forKey key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AurelixServiceError.keychainError(status)
        }
    }
}

/// Thread-safe in-memory Keychain implementation for tests and offline previews.
public final class InMemoryKeychainStore: KeychainStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]

    public init() {}

    public func saveData(_ data: Data, forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = data
    }

    public func loadData(forKey key: String) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    public func deleteValue(forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: key)
    }
}
