import AurelixService
import AurelixShared
import Foundation
import PrivilegedHelperClient

/// Maps domain/service/helper errors to typed `AppNotice` cases so business logic
/// never hardcodes user-facing English or Chinese copy.
enum AppNoticeMapper {
    static func map(_ error: Error) -> AppNotice {
        if let serviceError = error as? AurelixServiceError {
            switch serviceError {
            case .invalidCredentials:
                return .invalidCredentials
            case .invalidOAuthCode, .pkceVerificationFailed, .oauthStateMismatch:
                return .oauthSecurityFailed
            case .deviceLimitExceeded:
                return .deviceLimitExceeded(planName: nil, limit: nil)
            case .membershipInactive:
                return .planInactive
            case .tokenReuseDetected:
                return .tokenReuseDetected
            case .unauthorized:
                return .sessionExpired
            case .networkError(let detail):
                return .networkError(detail: detail)
            case .invalidURL(let url):
                return .invalidURL(url)
            case .httpError(let statusCode, _, let message):
                return .serverError(statusCode: statusCode, message: message)
            default:
                return .raw(serviceError.localizedDescription)
            }
        }

        if let coreError = error as? AurelixError {
            switch coreError {
            case .mihomoBinaryNotFound:
                return .kernelUnavailable
            case .kernelNotReady:
                return .kernelNotReady
            case .invalidYAML:
                return .invalidConfigYAML
            case .systemProxyFailed(let detail):
                return .systemProxyFailed(detail: detail)
            default:
                return .raw(coreError.localizedDescription)
            }
        }

        if let helperError = error as? HelperServiceInstallError {
            switch helperError {
            case .daemonDidNotStart:
                return .helperDaemonDidNotStart
            case .privilegedCommandFailed(let detail):
                return .helperInstallFailed(detail: detail)
            case .bundledHelperMissing(let path):
                return .helperInstallFailed(detail: path)
            case .userCancelled:
                return .raw("")
            }
        }

        if let ipcError = error as? PrivilegedHelperError {
            switch ipcError {
            case .protocolIncompatible, .decodingFailed:
                return .helperUpdateRequired
            case .socketNotFound(let path):
                return .helperUnavailable(detail: path)
            case .connectionFailed(let reason):
                return .helperUnavailable(detail: reason)
            case .helperRejected(let message):
                return .helperRejected(detail: message)
            }
        }

        return .raw(error.localizedDescription)
    }
}
