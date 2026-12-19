import AppState
import AurelixShared
import SwiftUI

struct ProxiesView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var proxyStore: ProxyStore
    @EnvironmentObject private var i18n: I18nStore

    @State private var searchText = ""
    @State private var selectedGroupName: String?

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(AurelixTheme.rule).frame(height: 1)

            if !appStore.lifecycleState.isRunning {
                emptyState(
                    icon: "bolt.slash",
                    title: i18n.text(.proxiesEmptyKernelTitle),
                    subtitle: i18n.text(.proxiesEmptyKernelSubtitle)
                )
            } else if proxyStore.groups.isEmpty {
                emptyState(
                    icon: "tray",
                    title: i18n.text(.proxiesEmptyGroupsTitle),
                    subtitle: i18n.text(.proxiesEmptyGroupsSubtitle)
                )
            } else {
                contentList
            }
        }
        .onAppear {
            if selectedGroupName == nil {
                selectedGroupName = proxyStore.groups.first?.name
            }
        }
        .onChange(of: proxyStore.groups.map(\.name)) { names in
            if let current = selectedGroupName, !names.contains(current) {
                selectedGroupName = names.first
            } else if selectedGroupName == nil {
                selectedGroupName = names.first
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            VantageSearchField(placeholder: i18n.text(.proxiesSearchPlaceholder), text: $searchText)
                .frame(maxWidth: 260)

            Spacer()

            if let group = activeGroup {
                Button {
                    Task { await appStore.testGroupDelay(group.name) }
                } label: {
                    Label(
                        proxyStore.testingGroupName == group.name
                            ? i18n.text(.proxiesTesting)
                            : i18n.text(.proxiesTestGroup),
                        systemImage: "speedometer"
                    )
                }
                .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                .disabled(proxyStore.testingGroupName != nil)
            }

            Button {
                Task { await appStore.refreshProxies() }
            } label: {
                Label(i18n.text(.refresh), systemImage: "arrow.clockwise")
            }
            .buttonStyle(VantageSecondaryButtonStyle(compact: true))
            .disabled(!appStore.lifecycleState.isRunning || proxyStore.isLoading)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(AurelixTheme.surface)
    }

    private var activeGroup: MihomoProxyNode? {
        if let name = selectedGroupName,
           let match = proxyStore.groups.first(where: { $0.name == name }) {
            return match
        }
        return proxyStore.groups.first
    }

    private var contentList: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(proxyStore.groups) { group in
                        let isSelected = activeGroup?.name == group.name
                        Button {
                            selectedGroupName = group.name
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(group.name)
                                        .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                                        .foregroundStyle(isSelected ? AurelixTheme.ink : AurelixTheme.inkSecondary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(group.type)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(AurelixTheme.inkMuted)
                                }
                                if let now = group.now {
                                    Text(now)
                                        .font(.system(size: 11))
                                        .foregroundStyle(isSelected ? AurelixTheme.accent : AurelixTheme.inkMuted)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? AurelixTheme.surfaceElevated : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(isSelected ? AurelixTheme.ruleStrong : Color.clear, lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
            .frame(width: 215)
            .background(AurelixTheme.surface)

            Rectangle().fill(AurelixTheme.rule).frame(width: 1)

            if let group = activeGroup {
                let filteredNodes = filteredNodeNames(in: group)
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 215, maximum: 320), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(filteredNodes, id: \.self) { nodeName in
                            ProxyNodeCard(
                                nodeName: nodeName,
                                nodeType: proxyStore.nodesByName[nodeName]?.type,
                                isSelected: group.now == nodeName,
                                delay: proxyStore.delays[nodeName],
                                isTesting: proxyStore.testingProxyName == nodeName,
                                isFavorite: proxyStore.isFavorite(proxy: nodeName, in: group.name),
                                pingLabel: i18n.text(.proxiesPing),
                                timeoutLabel: i18n.text(.proxiesTimeout),
                                favoriteHelp: proxyStore.isFavorite(proxy: nodeName, in: group.name)
                                    ? i18n.text(.proxiesUnpinFavoriteHelp)
                                    : i18n.text(.proxiesPinFavoriteHelp),
                                testHelp: i18n.text(.proxiesTestNodeHelp),
                                onSelect: {
                                    Task { await appStore.selectProxy(nodeName, in: group.name) }
                                },
                                onTestDelay: {
                                    Task { await appStore.testProxyDelay(nodeName) }
                                },
                                onToggleFavorite: {
                                    proxyStore.toggleFavorite(proxy: nodeName, in: group.name)
                                }
                            )
                        }
                    }
                    .padding(18)
                }
            }
        }
    }

    private func filteredNodeNames(in group: MihomoProxyNode) -> [String] {
        let all = group.all ?? []
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 10) {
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
                .frame(maxWidth: 340)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ProxyNodeCard: View {
    let nodeName: String
    let nodeType: String?
    let isSelected: Bool
    let delay: Int?
    let isTesting: Bool
    let isFavorite: Bool
    let pingLabel: String
    let timeoutLabel: String
    let favoriteHelp: String
    let testHelp: String
    let onSelect: () -> Void
    let onTestDelay: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 7) {
                Circle()
                    .fill(isSelected ? AurelixTheme.accent : AurelixTheme.ruleStrong)
                    .frame(width: 7, height: 7)
                    .padding(.top, 5)

                Text(nodeName)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(AurelixTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Button(action: onToggleFavorite) {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .font(.system(size: 11))
                        .foregroundStyle(isFavorite ? AurelixTheme.warning : AurelixTheme.inkMuted)
                }
                .buttonStyle(.plain)
                .help(favoriteHelp)
            }

            HStack {
                if let nodeType {
                    Text(nodeType)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(AurelixTheme.inkMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AurelixTheme.surfaceControl, in: Capsule())
                }

                Spacer()

                Button(action: onTestDelay) {
                    if isTesting {
                        ProgressView()
                            .controlSize(.mini)
                    } else if let delay {
                        Text(delay > 0 ? "\(delay) ms" : timeoutLabel)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(delayColor(delay))
                    } else {
                        Text(pingLabel)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(AurelixTheme.inkMuted)
                    }
                }
                .buttonStyle(.plain)
                .help(testHelp)
            }
        }
        .padding(12)
        .background(
            isSelected ? AurelixTheme.surfaceElevated : AurelixTheme.surface,
            in: RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous)
                .strokeBorder(
                    isSelected ? AurelixTheme.accent.opacity(0.65) : AurelixTheme.rule,
                    lineWidth: 1
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous))
        .onTapGesture(perform: onSelect)
    }

    private func delayColor(_ delay: Int) -> Color {
        if delay <= 0 { return AurelixTheme.inkMuted }
        if delay < 120 { return AurelixTheme.success }
        if delay < 300 { return AurelixTheme.warning }
        return AurelixTheme.danger
    }
}
