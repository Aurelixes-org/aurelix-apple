import AppState
import AurelixService
import AurelixShared
import SwiftUI

struct ConnectionsView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var connectionStore: ConnectionStore
    @EnvironmentObject private var i18n: I18nStore

    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 0) {
            TrafficSparklineHeader(
                trafficStore: appStore.trafficStore,
                activeConnectionCount: connectionStore.connections.count,
                totalUploadBytes: connectionStore.uploadTotal,
                totalDownloadBytes: connectionStore.downloadTotal
            )
            .padding(18)

            Rectangle().fill(AurelixTheme.rule).frame(height: 1)

            toolbar
            Rectangle().fill(AurelixTheme.rule).frame(height: 1)

            if !appStore.lifecycleState.isRunning {
                emptyState(
                    icon: "network.slash",
                    title: i18n.text(.connectionsEmptyKernelTitle),
                    subtitle: i18n.text(.connectionsEmptyKernelSubtitle)
                )
            } else if filteredConnections.isEmpty {
                emptyState(
                    icon: "arrow.left.arrow.right.circle",
                    title: searchText.isEmpty
                        ? i18n.text(.connectionsEmptyActiveTitle)
                        : i18n.text(.connectionsEmptySearchTitle),
                    subtitle: searchText.isEmpty
                        ? i18n.text(.connectionsEmptyActiveSubtitle)
                        : i18n.text(.connectionsEmptySearchSubtitle)
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredConnections) { conn in
                            ConnectionRowView(
                                connection: conn,
                                closeHelp: i18n.text(.connectionsCloseHelp)
                            ) {
                                Task { await appStore.closeConnection(id: conn.id) }
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
        .onAppear {
            appStore.startConnectionsStreaming()
        }
        .onDisappear {
            appStore.stopConnectionsStreaming()
        }
        .onChange(of: appStore.lifecycleState.isRunning) { running in
            if running {
                appStore.startConnectionsStreaming()
            } else {
                appStore.stopConnectionsStreaming()
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            VantageSearchField(placeholder: i18n.text(.connectionsSearchPlaceholder), text: $searchText)
                .frame(maxWidth: 320)

            Spacer()

            Button {
                connectionStore.isPaused.toggle()
            } label: {
                Label(
                    connectionStore.isPaused ? i18n.text(.resume) : i18n.text(.pause),
                    systemImage: connectionStore.isPaused ? "play.fill" : "pause.fill"
                )
            }
            .buttonStyle(VantageSecondaryButtonStyle(compact: true))

            Button {
                Task { await appStore.closeAllConnections() }
            } label: {
                Label(i18n.text(.closeAll), systemImage: "xmark.circle")
            }
            .buttonStyle(VantageDangerButtonStyle(compact: true))
            .disabled(!appStore.lifecycleState.isRunning || connectionStore.connections.isEmpty)
        }
        .padding(.horizontal, 18)
        .frame(height: AurelixTheme.topBarHeight)
        .background(AurelixTheme.canvas.ignoresSafeArea(edges: .top))
    }

    private var filteredConnections: [MihomoConnection] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return connectionStore.connections }
        return connectionStore.connections.filter { conn in
            let meta = conn.metadata
            return (meta.host?.localizedCaseInsensitiveContains(query) ?? false)
                || (meta.destinationIP?.localizedCaseInsensitiveContains(query) ?? false)
                || (meta.processPath?.localizedCaseInsensitiveContains(query) ?? false)
                || conn.rule.localizedCaseInsensitiveContains(query)
                || (conn.rulePayload?.localizedCaseInsensitiveContains(query) ?? false)
                || conn.chains.contains(where: { $0.localizedCaseInsensitiveContains(query) })
        }
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(AurelixTheme.inkMuted)
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AurelixTheme.ink)
            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(AurelixTheme.inkMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TrafficSparklineHeader: View {
    @ObservedObject var trafficStore: TrafficStore
    @EnvironmentObject private var i18n: I18nStore
    let activeConnectionCount: Int
    let totalUploadBytes: Int64
    let totalDownloadBytes: Int64

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 22) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i18n.text(.connectionsDownloadLabel))
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(AurelixTheme.inkMuted)
                        Text(trafficStore.formattedDownload)
                            .font(.system(size: 18, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(AurelixTheme.info)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(i18n.text(.connectionsUploadLabel))
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(AurelixTheme.inkMuted)
                        Text(trafficStore.formattedUpload)
                            .font(.system(size: 18, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(AurelixTheme.accentText)
                    }
                }

                HStack(spacing: 14) {
                    Text(i18n.format(.connectionsTotalDownFormat, ByteCountDisplayFormatter.formatBytes(max(totalDownloadBytes, trafficStore.sessionDownloadBytes))))
                    Text(i18n.format(.connectionsTotalUpFormat, ByteCountDisplayFormatter.formatBytes(max(totalUploadBytes, trafficStore.sessionUploadBytes))))
                    Text(i18n.format(.connectionsActiveCountFormat, activeConnectionCount))
                }
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(AurelixTheme.inkMuted)
            }

            Spacer()

            TrafficSparklineCanvas(points: trafficStore.history)
                .frame(width: 250, height: 56)
        }
        .vantagePanel(padding: 16)
    }
}

private struct TrafficSparklineCanvas: View {
    let points: [TrafficHistoryPoint]

    var body: some View {
        Canvas { context, size in
            guard points.count >= 2 else { return }
            let maxValue = max(
                1024.0,
                points.reduce(0.0) { acc, point in
                    max(acc, Double(max(point.downloadBytesPerSec, point.uploadBytesPerSec)))
                }
            )

            func makePath(value: (TrafficHistoryPoint) -> Int64) -> Path {
                var path = Path()
                let stepX = size.width / CGFloat(max(1, points.count - 1))
                for (idx, pt) in points.enumerated() {
                    let x = CGFloat(idx) * stepX
                    let normalized = CGFloat(Double(value(pt)) / maxValue)
                    let y = size.height - (normalized * (size.height - 6)) - 3
                    if idx == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                return path
            }

            let downPath = makePath { $0.downloadBytesPerSec }
            let upPath = makePath { $0.uploadBytesPerSec }

            context.stroke(downPath, with: .color(AurelixTheme.info), lineWidth: 1.6)
            context.stroke(upPath, with: .color(AurelixTheme.accentGlow), lineWidth: 1.5)
        }
        .background(AurelixTheme.surfaceControl, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(AurelixTheme.rule, lineWidth: 1)
        )
    }
}

private struct ConnectionRowView: View {
    let connection: MihomoConnection
    let closeHelp: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(displayHost)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(AurelixTheme.ink)
                        .lineLimit(1)

                    if let network = connection.metadata.network?.uppercased() {
                        Text(network)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(AurelixTheme.inkSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AurelixTheme.surfaceControl, in: Capsule())
                    }
                }

                HStack(spacing: 7) {
                    Text(connection.chains.reversed().joined(separator: " → "))
                        .foregroundStyle(AurelixTheme.accentText)
                    Text("•")
                        .foregroundStyle(AurelixTheme.ruleStrong)
                    Text(ruleDescription)
                        .foregroundStyle(AurelixTheme.inkMuted)
                    if let process = processName {
                        Text("•")
                            .foregroundStyle(AurelixTheme.ruleStrong)
                        Text(process)
                            .foregroundStyle(AurelixTheme.inkSecondary)
                    }
                }
                .font(.system(size: 11))
                .lineLimit(1)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("↓ \(ByteCountDisplayFormatter.formatBytes(connection.download))")
                    .foregroundStyle(AurelixTheme.info)
                Text("↑ \(ByteCountDisplayFormatter.formatBytes(connection.upload))")
                    .foregroundStyle(AurelixTheme.accentText)
            }
            .font(.system(size: 11, design: .monospaced))
            .monospacedDigit()

            Button(action: onClose) {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(AurelixTheme.inkMuted)
            }
            .buttonStyle(.plain)
            .help(closeHelp)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(AurelixTheme.surface, in: RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous)
                .strokeBorder(AurelixTheme.rule, lineWidth: 1)
        )
    }

    private var displayHost: String {
        let host = connection.metadata.host?.isEmpty == false
            ? connection.metadata.host!
            : (connection.metadata.destinationIP ?? "Unknown")
        if let port = connection.metadata.destinationPort, !port.isEmpty {
            return "\(host):\(port)"
        }
        return host
    }

    private var ruleDescription: String {
        if let payload = connection.rulePayload, !payload.isEmpty {
            return "\(connection.rule)(\(payload))"
        }
        return connection.rule
    }

    private var processName: String? {
        guard let path = connection.metadata.processPath, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path).lastPathComponent
    }
}
