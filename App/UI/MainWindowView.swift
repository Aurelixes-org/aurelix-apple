import AppState
import AurelixService
import AurelixShared
import SwiftUI

enum MainSidebarSection: String, CaseIterable, Identifiable {
    case overview
    case proxies
    case rules
    case connections
    case logs
    case settings

    var id: String { rawValue }

    var titleKey: I18nKey {
        switch self {
        case .overview: return .navOverview
        case .proxies: return .navProxies
        case .rules: return .navRules
        case .connections: return .navConnections
        case .logs: return .navLogs
        case .settings: return .navSettings
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .proxies: return "point.3.connected.trianglepath.dotted"
        case .rules: return "arrow.triangle.branch"
        case .connections: return "arrow.left.arrow.right.circle"
        case .logs: return "doc.plaintext"
        case .settings: return "gearshape"
        }
    }
}

struct MainWindowView: View {
    @ObservedObject var appStore: AppStore
    @EnvironmentObject private var i18n: I18nStore
    @State private var selectedSection: MainSidebarSection = .overview

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color(hex: 0x141415))
                            .frame(width: 26, height: 26)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
                            )
                        AurelixMarkShape()
                            .fill(AurelixTheme.accent)
                            .frame(width: 17, height: 17)
                    }

                    Text("Aurelix")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AurelixTheme.ink)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(height: AurelixTheme.topBarHeight)

                Rectangle()
                    .fill(AurelixTheme.rule)
                    .frame(height: 1)

                VStack(spacing: 4) {
                    ForEach(MainSidebarSection.allCases) { section in
                        SidebarNavButton(
                            title: i18n.text(section.titleKey),
                            systemImage: section.systemImage,
                            isSelected: selectedSection == section
                        ) {
                            selectedSection = section
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)

                Spacer()

                Rectangle()
                    .fill(AurelixTheme.rule)
                    .frame(height: 1)

                SidebarStatusFooter(
                    appStore: appStore,
                    trafficStore: appStore.trafficStore
                )
                .padding(14)
            }
            .background(AurelixTheme.paper)
            .navigationSplitViewColumnWidth(min: 196, ideal: 214, max: 240)
        } detail: {
            ZStack {
                AurelixTheme.canvas.ignoresSafeArea()

                Group {
                    switch selectedSection {
                    case .overview:
                        OverviewView(appStore: appStore, accountStore: appStore.accountStore)
                    case .proxies:
                        ProxiesView(appStore: appStore, proxyStore: appStore.proxyStore)
                    case .rules:
                        RulesView(appStore: appStore, ruleStore: appStore.ruleStore)
                    case .connections:
                        ConnectionsView(appStore: appStore, connectionStore: appStore.connectionStore)
                    case .logs:
                        LogsView(logStore: appStore.logStore)
                    case .settings:
                        SettingsView(appStore: appStore, accountStore: appStore.accountStore)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
        }
        .tint(AurelixTheme.accentText)
        .navigationTitle(i18n.text(selectedSection.titleKey))
        .toolbarBackground(.hidden, for: .windowToolbar)
    }
}

private struct SidebarNavButton: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? AurelixTheme.accentText : AurelixTheme.inkMuted)
                    .frame(width: 18)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? AurelixTheme.ink : AurelixTheme.inkSecondary)

                Spacer()

                if isSelected {
                    Circle()
                        .fill(AurelixTheme.accentText)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                isSelected ? AurelixTheme.surfaceElevated : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? AurelixTheme.rule : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Isolated subview so 1Hz traffic ticks only re-render the sidebar footer.
private struct SidebarStatusFooter: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var trafficStore: TrafficStore
    @EnvironmentObject private var i18n: I18nStore

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                Text(statusTitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AurelixTheme.ink)
                Spacer()
                if appStore.tunModeEnabled {
                    Text("TUN")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(AurelixTheme.accentInk)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(AurelixTheme.accent, in: Capsule())
                }
            }

            if isConnected {
                HStack(spacing: 10) {
                    Text("↓ \(trafficStore.formattedDownload)")
                        .foregroundStyle(AurelixTheme.info)
                    Text("↑ \(trafficStore.formattedUpload)")
                        .foregroundStyle(AurelixTheme.accentText)
                }
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
            } else if let email = appStore.accountStore.accountSummary?.user.email {
                Text(email)
                    .font(.system(size: 11))
                    .foregroundStyle(AurelixTheme.inkMuted)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isConnected: Bool {
        appStore.systemProxyEnabled || appStore.tunModeEnabled
    }

    private var statusTitle: String {
        if appStore.tunModeEnabled {
            return i18n.text(.statusTunProtected)
        }
        if appStore.systemProxyEnabled {
            return i18n.text(.statusProxyActive)
        }
        return i18n.text(.statusDisconnected)
    }

    private var statusColor: Color {
        if isConnected {
            return AurelixTheme.success
        }
        if case .failed = appStore.lifecycleState {
            return AurelixTheme.danger
        }
        return AurelixTheme.inkMuted
    }
}
