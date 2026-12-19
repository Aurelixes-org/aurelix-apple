import AurelixShared
import Foundation
import MihomoCore

@MainActor
public final class ConnectionStore: ObservableObject {
    @Published public private(set) var connections: [MihomoConnection] = []
    @Published public private(set) var uploadTotal: Int64 = 0
    @Published public private(set) var downloadTotal: Int64 = 0
    @Published public private(set) var isStreaming = false
    @Published public var isPaused = false

    private var streamTask: Task<Void, Never>?

    public init() {}

    public func startStreaming(using client: MihomoClient) {
        stopStreaming()
        isStreaming = true
        streamTask = Task { [weak self] in
            let stream = client.streamConnections()
            do {
                for try await snapshot in stream {
                    guard !Task.isCancelled else { break }
                    guard let self else { break }
                    if !self.isPaused {
                        self.uploadTotal = snapshot.uploadTotal
                        self.downloadTotal = snapshot.downloadTotal
                        self.connections = snapshot.connections ?? []
                    }
                }
            } catch {
                // Stream closed when kernel stops or page disappears.
            }
            if !Task.isCancelled {
                self?.isStreaming = false
            }
        }
    }

    public func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
    }

    public func clear() {
        connections = []
        uploadTotal = 0
        downloadTotal = 0
    }

    public func closeConnection(id: String, using client: MihomoClient) async throws {
        try await client.closeConnection(id: id)
        connections.removeAll { $0.id == id }
    }

    public func closeAll(using client: MihomoClient) async throws {
        try await client.closeAllConnections()
        connections.removeAll()
    }
}
