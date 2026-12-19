import AurelixShared
import Foundation
import MihomoCore

@MainActor
public final class LogStore: ObservableObject {
    @Published public private(set) var entries: [MihomoLogEntry] = []
    @Published public var isPaused = false

    private let maxEntries: Int
    private var streamTask: Task<Void, Never>?

    public init(maxEntries: Int = 2000) {
        self.maxEntries = maxEntries
    }

    public func append(level: String, message: String) {
        guard !isPaused else { return }
        entries.append(MihomoLogEntry(type: level, payload: message))
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    public func clear() {
        entries.removeAll()
    }

    public func startStreaming(using client: MihomoClient, level: String = "info") {
        stopStreaming()
        streamTask = Task { [weak self] in
            let stream = client.streamLogs(level: level)
            do {
                for try await entry in stream {
                    guard !Task.isCancelled else { break }
                    guard let self, !self.isPaused else { continue }
                    self.entries.append(entry)
                    if self.entries.count > self.maxEntries {
                        self.entries.removeFirst(self.entries.count - self.maxEntries)
                    }
                }
            } catch {
                // Expected when kernel restarts/stops.
            }
        }
    }

    public func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
    }
}
