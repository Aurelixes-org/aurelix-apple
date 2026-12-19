import Foundation

/// Parses standard Clash/Mihomo subscription HTTP response headers:
/// - `subscription-userinfo: upload=<bytes>; download=<bytes>; total=<bytes>; expire=<unix_ts>`
/// - `profile-update-interval: <hours>`
/// - `content-disposition: attachment; filename="..."` / `filename*=UTF-8''...`
/// - `etag`
public enum SubscriptionHeaderParser {
    public static func parseUserInfo(_ headerValue: String?) -> SubscriptionUserInfo? {
        guard let headerValue, !headerValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        var upload: Int64?
        var download: Int64?
        var total: Int64?
        var expireTimestamp: TimeInterval?

        let parts = headerValue.split(separator: ";")
        for part in parts {
            let kv = part.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = kv[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rawValue = kv[1].trimmingCharacters(in: .whitespacesAndNewlines)

            switch key {
            case "upload":
                upload = parseInt64(rawValue)
            case "download":
                download = parseInt64(rawValue)
            case "total":
                total = parseInt64(rawValue)
            case "expire":
                if let seconds = Double(rawValue), seconds > 0 {
                    expireTimestamp = seconds
                }
            default:
                continue
            }
        }

        guard upload != nil || download != nil || total != nil || expireTimestamp != nil else {
            return nil
        }

        return SubscriptionUserInfo(
            upload: upload ?? 0,
            download: download ?? 0,
            total: total ?? 0,
            expire: expireTimestamp.map { Date(timeIntervalSince1970: $0) }
        )
    }

    public static func parseUpdateIntervalHours(_ headerValue: String?) -> Int? {
        guard let raw = headerValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              let hours = Int(raw),
              hours > 0 else {
            return nil
        }
        return hours
    }

    public static func parseSuggestedFilename(contentDisposition: String?) -> String? {
        guard let header = contentDisposition, !header.isEmpty else { return nil }

        // Prefer RFC 5987 `filename*=UTF-8''...`
        let segments = header.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        for segment in segments {
            let lower = segment.lowercased()
            if lower.hasPrefix("filename*=") {
                let value = String(segment.dropFirst("filename*=".count))
                if let range = value.range(of: "''") {
                    let encoded = String(value[range.upperBound...])
                    if let decoded = encoded.removingPercentEncoding, !decoded.isEmpty {
                        return sanitizeSuggestedName(decoded)
                    }
                }
            }
        }

        for segment in segments {
            let lower = segment.lowercased()
            if lower.hasPrefix("filename=") {
                var value = String(segment.dropFirst("filename=".count))
                if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                    value = String(value.dropFirst().dropLast())
                }
                if let decoded = value.removingPercentEncoding, !decoded.isEmpty {
                    return sanitizeSuggestedName(decoded)
                }
                if !value.isEmpty {
                    return sanitizeSuggestedName(value)
                }
            }
        }

        return nil
    }

    public static func headerValue(named name: String, in response: HTTPURLResponse) -> String? {
        let target = name.lowercased()
        for (key, value) in response.allHeaderFields {
            if let keyString = key as? String, keyString.lowercased() == target {
                if let stringValue = value as? String {
                    return stringValue
                }
                return "\(value)"
            }
        }
        return nil
    }

    private static func parseInt64(_ raw: String) -> Int64? {
        if let intVal = Int64(raw) {
            return intVal
        }
        if let doubleVal = Double(raw), doubleVal.isFinite {
            return Int64(doubleVal)
        }
        return nil
    }

    private static func sanitizeSuggestedName(_ name: String) -> String {
        let base = URL(fileURLWithPath: name).lastPathComponent
        return base.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
