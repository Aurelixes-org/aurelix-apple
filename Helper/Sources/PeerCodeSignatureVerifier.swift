import AurelixShared
import Darwin
import Foundation
import Security

/// Verifies every incoming Helper UDS peer connection using `LOCAL_PEERTOKEN`
/// and Security.framework `SecCodeCheckValidity`.
struct PeerCodeSignatureVerifier {
    private let requirement: SecRequirement?

    init() {
        let reqString = Self.buildRequirementString()
        var req: SecRequirement?
        let status = SecRequirementCreateWithString(reqString as CFString, [], &req)
        self.requirement = (status == errSecSuccess) ? req : nil
    }

    func verifyPeer(fileDescriptor fd: Int32) -> Result<pid_t, HelperVerificationError> {
        var token = audit_token_t()
        var tokenSize = socklen_t(MemoryLayout<audit_token_t>.size)
        let rc = getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &tokenSize)
        guard rc == 0, tokenSize == socklen_t(MemoryLayout<audit_token_t>.size) else {
            return .failure(.unableToReadPeerAuditToken(errno))
        }

        let tokenData = withUnsafeBytes(of: &token) { Data($0) }
        let attributes: [CFString: Any] = [
            kSecGuestAttributeAudit: tokenData,
        ]

        var guestCode: SecCode?
        let copyStatus = SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &guestCode)
        guard copyStatus == errSecSuccess, let guestCode else {
            return .failure(.unableToResolvePeerCode(copyStatus))
        }

        guard let requirement else {
            return .failure(.invalidRequirement)
        }

        let validityStatus = SecCodeCheckValidity(guestCode, [], requirement)
        guard validityStatus == errSecSuccess else {
            return .failure(.codeSignatureRejected(validityStatus))
        }

        var peerPID: pid_t = 0
        var pidSize = socklen_t(MemoryLayout<pid_t>.size)
        _ = getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &peerPID, &pidSize)
        return .success(peerPID)
    }

    /// Requires `identifier "link.aurelixes.macos"`, and when the helper itself
    /// is signed with a Developer ID Team ID, also enforces the exact same `subject.OU`
    /// and `anchor apple generic`.
    private static func buildRequirementString() -> String {
        let base = "identifier \"\(HelperConstants.appBundleIdentifier)\""
        if let teamID = currentProcessTeamIdentifier(), !teamID.isEmpty {
            return "\(base) and anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\""
        }
        return base
    }

    private static func currentProcessTeamIdentifier() -> String? {
        var selfCode: SecCode?
        guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let selfCode else {
            return nil
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, [], &staticCode) == errSecSuccess, let staticCode else {
            return nil
        }
        var signingInfo: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &signingInfo) == errSecSuccess,
              let info = signingInfo as? [String: Any] else {
            return nil
        }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
    }
}

enum HelperVerificationError: LocalizedError {
    case unableToReadPeerAuditToken(Int32)
    case unableToResolvePeerCode(OSStatus)
    case invalidRequirement
    case codeSignatureRejected(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unableToReadPeerAuditToken(let err):
            return "Unable to read peer audit token (errno \(err))."
        case .unableToResolvePeerCode(let status):
            return "Unable to resolve peer SecCode (OSStatus \(status))."
        case .invalidRequirement:
            return "Helper code-signing requirement could not be initialized."
        case .codeSignatureRejected(let status):
            return "Peer failed SecCodeCheckValidity (OSStatus \(status))."
        }
    }
}
