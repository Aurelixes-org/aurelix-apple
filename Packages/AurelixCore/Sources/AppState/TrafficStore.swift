import AurelixShared
import Foundation
import MihomoCore

public struct TrafficHistoryPoint: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let timestamp: Date
    public let uploadBytesPerSec: Int64
    public let downloadBytesPerSec: Int64

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        uploadBytesPerSec: Int64,
        downloadBytesPerSec: Int64
    ) {
        self.id = id
        self.timestamp = timestamp
        self.uploadBytesPerSec = max(0, uploadBytesPerSec)
        self.downloadBytesPerSec = max(0, downloadBytesPerSec)
    }
}

@MainActor
public final class TrafficStore: ObservableObject {
    @Published public private(set) var uploadBytesPerSec: Int64 = 0
    @Published public private(set) var downloadBytesPerSec: Int64 = 0
    @Published public private(set) var sessionUploadBytes: Int64 = 0
    @Published public private(set) var sessionDownloadBytes: Int64 = 0
    @Published public private(set) var history: [TrafficHistoryPoint] = []

    private let maxHistoryPoints: Int
    private var streamTask: Task<Void, Never>?

    public init(maxHistoryPoints: Int = 60) {
        self.maxHistoryPoints = maxHistoryPoints
    }

    public var formattedUpload: String {
        ByteRateFormatter.formatRate(uploadBytesPerSec)
    }

    public var formattedDownload: String {
        ByteRateFormatter.formatRate(downloadBytesPerSec)
    }

    public var menuBarUpload: String {
        ByteRateFormatter.formatCompactIntegerRate(uploadBytesPerSec)
    }

    public var menuBarDownload: String {
        ByteRateFormatter.formatCompactIntegerRate(downloadBytesPerSec)
    }

    public var menuBarSummary: String {
        "↓ \(formattedDownload) ↑ \(formattedUpload)"
    }

    public func startStreaming(using client: MihomoClient) {
        stopStreaming()
        streamTask = Task { [weak self] in
            let stream = client.streamTraffic()
            do {
                for try await sample in stream {
                    guard !Task.isCancelled else { break }
                    self?.recordSample(sample)
                }
            } catch {
                // Stream closed when kernel stops or reloads.
            }
            if !Task.isCancelled {
                self?.resetRates()
            }
        }
    }

    public func recordSample(_ sample: MihomoTrafficSample, at timestamp: Date = Date()) {
        let up = max(0, sample.up)
        let down = max(0, sample.down)
        uploadBytesPerSec = up
        downloadBytesPerSec = down
        sessionUploadBytes += up
        sessionDownloadBytes += down

        history.append(
            TrafficHistoryPoint(
                timestamp: timestamp,
                uploadBytesPerSec: up,
                downloadBytesPerSec: down
            )
        )
        if history.count > maxHistoryPoints {
            history.removeFirst(history.count - maxHistoryPoints)
        }
    }

    public func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        resetRates()
    }

    public func resetSession() {
        resetRates()
        sessionUploadBytes = 0
        sessionDownloadBytes = 0
        history.removeAll()
    }

    private func resetRates() {
        uploadBytesPerSec = 0
        downloadBytesPerSec = 0
    }
}
