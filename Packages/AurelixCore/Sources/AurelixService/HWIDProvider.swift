import CryptoKit
import Foundation
import IOKit

public protocol HWIDProviding: Sendable {
    func hwid() throws -> String
    func deviceMetadata() throws -> DeviceMetadata
}

/// Computes a stable macOS hardware device identifier:
/// `SHA-256(IOPlatformUUID + ":" + appSalt)` (64-char lowercase hex).
public struct HWIDProvider: HWIDProviding, Sendable {
    public static let defaultSalt = "link.aurelixes.macos.hwid.v1"

    private let appSalt: String
    private let platformUUIDReader: @Sendable () -> String?
    private let appVersionProvider: @Sendable () -> String
    private let deviceNameProvider: @Sendable () -> String

    public init(
        appSalt: String = HWIDProvider.defaultSalt,
        platformUUIDReader: @escaping @Sendable () -> String? = HWIDProvider.readIOPlatformUUID,
        appVersionProvider: @escaping @Sendable () -> String = HWIDProvider.defaultAppVersion,
        deviceNameProvider: @escaping @Sendable () -> String = HWIDProvider.defaultDeviceName
    ) {
        self.appSalt = appSalt
        self.platformUUIDReader = platformUUIDReader
        self.appVersionProvider = appVersionProvider
        self.deviceNameProvider = deviceNameProvider
    }

    public func hwid() throws -> String {
        guard let rawUUID = platformUUIDReader()?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !rawUUID.isEmpty else {
            throw AurelixServiceError.hwidUnavailable
        }
        return Self.computeHWID(platformUUID: rawUUID, salt: appSalt)
    }

    public func deviceMetadata() throws -> DeviceMetadata {
        let resolvedHWID = try hwid()
        let osVersion = Self.currentOSVersion()
        let arch = Self.currentArchitecture()
        let appVersion = appVersionProvider()
        let deviceName = deviceNameProvider()

        return DeviceMetadata(
            hwid: resolvedHWID,
            osVersion: osVersion,
            arch: arch,
            appVersion: appVersion,
            deviceName: deviceName
        )
    }

    public static func computeHWID(platformUUID: String, salt: String = defaultSalt) -> String {
        let input = Data("\(platformUUID):\(salt)".utf8)
        let digest = SHA256.hash(data: input)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func readIOPlatformUUID() -> String? {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("IOPlatformExpertDevice")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        guard let cfProperty = IORegistryEntryCreateCFProperty(
            service,
            kIOPlatformUUIDKey as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return nil
        }

        return cfProperty as? String
    }

    public static func currentOSVersion() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    public static func currentArchitecture() -> DeviceArchitecture {
        #if arch(arm64)
        return .arm64
        #elseif arch(x86_64)
        return .x86_64
        #else
        return .unknown("unknown")
        #endif
    }

    public static func defaultShortAppVersion() -> String {
        if let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !short.isEmpty {
            return short
        }
        return "0.1.0-dev"
    }

    public static func defaultAppVersion() -> String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        switch (short, build) {
        case let (s?, b?) where !s.isEmpty && !b.isEmpty:
            return "\(s) (\(b))"
        case let (s?, _) where !s.isEmpty:
            return s
        default:
            return "0.1.0-dev"
        }
    }

    public static func defaultDeviceName() -> String {
        let localized = Host.current().localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let localized, !localized.isEmpty {
            return localized
        }
        return ProcessInfo.processInfo.hostName
    }
}
