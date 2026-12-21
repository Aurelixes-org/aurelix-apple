import AppState
import AurelixShared
import SwiftUI

private enum ProxySortOrder: CaseIterable {
    case original
    case latency
    case name

    var next: ProxySortOrder {
        switch self {
        case .original: return .latency
        case .latency: return .name
        case .name: return .original
        }
    }

    var systemImage: String {
        switch self {
        case .original: return "line.3.horizontal.decrease"
        case .latency: return "speedometer"
        case .name: return "textformat.abc"
        }
    }
}

struct ProxiesView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var proxyStore: ProxyStore
    @EnvironmentObject private var i18n: I18nStore

    @State private var expandedGroups: Set<String> = []
    @State private var initializedExpansion = false
    @State private var searchVisibleGroups: Set<String> = []
    @State private var searchByGroup: [String: String] = [:]
    @State private var sortOrder: ProxySortOrder = .original
    @State private var switchToastMessage: String?
    @State private var switchToastTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                headerBar
                Rectangle().fill(AurelixTheme.rule).frame(height: 1)

                if proxyStore.groups.isEmpty {
                    emptyState(
                        icon: "tray",
                        title: i18n.text(.proxiesEmptyGroupsTitle),
                        subtitle: i18n.text(.proxiesEmptyGroupsSubtitle)
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(proxyStore.groups) { group in
                                groupAccordionCard(group)
                            }
                        }
                        .padding(18)
                    }
                }
            }

            if let toast = switchToastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AurelixTheme.accentText)
                    Text(toast)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(AurelixTheme.ink)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(AurelixTheme.surfaceElevated, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(AurelixTheme.accentText.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.32), radius: 12, x: 0, y: 4)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: switchToastMessage)
        .onAppear {
            seedDefaultExpansionIfNeeded()
        }
        .onChange(of: proxyStore.groups.map(\.name)) { _ in
            seedDefaultExpansionIfNeeded()
        }
    }

    private func triggerSwitchToast(for nodeName: String) {
        switchToastTask?.cancel()
        let display = ProxyRegionFlag.displayName(for: nodeName)
        switchToastMessage = i18n.format(.proxiesSwitchedFormat, display)
        switchToastTask = Task {
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled else { return }
            switchToastMessage = nil
        }
    }

    // MARK: - Top Header Bar (Routing Mode + Refresh)

    private var headerBar: some View {
        HStack(spacing: 12) {
            VantageSegmentedControl(
                options: ProxyMode.allCases,
                selection: Binding(
                    get: { appStore.proxyMode },
                    set: { newMode in
                        Task { await appStore.setProxyMode(newMode) }
                    }
                )
            ) { mode in
                localizedProxyMode(mode)
            }

            Spacer()

            Button {
                Task { await appStore.refreshProxies() }
            } label: {
                Label(i18n.text(.refresh), systemImage: "arrow.clockwise")
            }
            .buttonStyle(VantageSecondaryButtonStyle(compact: true))
            .disabled(proxyStore.isLoading || appStore.accountStore.isBusy)
        }
        .padding(.horizontal, 18)
        .frame(height: AurelixTheme.topBarHeight)
        .background(AurelixTheme.canvas.ignoresSafeArea(edges: .top))
    }

    // MARK: - Collapsible Group Card (Clash Verge Layout in Vantage Style)

    private func groupAccordionCard(_ group: MihomoProxyNode) -> some View {
        let isExpanded = expandedGroups.contains(group.name)
        let nodes = displayedNodes(in: group)
        let totalCount = group.all?.count ?? 0
        let isSearching = searchVisibleGroups.contains(group.name)

        return VStack(spacing: 0) {
            // Group Header Row
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(group.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AurelixTheme.ink)

                    HStack(spacing: 8) {
                        Text(group.type)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(AurelixTheme.accentText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(AurelixTheme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(AurelixTheme.accentText.opacity(0.25), lineWidth: 1)
                            )

                        if let now = group.now {
                            Text(ProxyRegionFlag.displayName(for: now))
                                .font(.system(size: 12))
                                .foregroundStyle(AurelixTheme.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleExpand(group.name)
                }

                Spacer()

                // Compact Action Icons
                HStack(spacing: 6) {
                    if proxyStore.testingGroupName == group.name {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.mini)
                            Text(i18n.text(.proxiesTesting))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(AurelixTheme.accentText)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(AurelixTheme.accent.opacity(0.16), in: Capsule())
                    } else {
                        GroupIconButton(
                            systemImage: "wifi",
                            helpText: i18n.text(.proxiesTestGroup),
                            disabled: proxyStore.testingGroupName != nil
                        ) {
                            Task { await appStore.testGroupDelay(group.name) }
                        }
                    }

                    GroupIconButton(
                        systemImage: sortOrder.systemImage,
                        helpText: i18n.isChinese ? "切换排序" : "Cycle sort order",
                        isActive: sortOrder != .original
                    ) {
                        sortOrder = sortOrder.next
                    }

                    GroupIconButton(
                        systemImage: "magnifyingglass",
                        helpText: i18n.text(.proxiesSearchPlaceholder),
                        isActive: isSearching
                    ) {
                        withAnimation(.easeOut(duration: 0.15)) {
                            if isSearching {
                                searchVisibleGroups.remove(group.name)
                                searchByGroup[group.name] = ""
                            } else {
                                searchVisibleGroups.insert(group.name)
                                expandedGroups.insert(group.name)
                            }
                        }
                    }

                    // Node count pill
                    Text("\(totalCount)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(AurelixTheme.accentText)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(AurelixTheme.accent.opacity(0.18), in: Capsule())

                    GroupIconButton(
                        systemImage: isExpanded ? "chevron.up" : "chevron.down",
                        helpText: isExpanded ? (i18n.isChinese ? "收起" : "Collapse") : (i18n.isChinese ? "展开" : "Expand")
                    ) {
                        toggleExpand(group.name)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            if isExpanded {
                if proxyStore.testingGroupName == group.name {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(AurelixTheme.accentText)
                        .frame(height: 2)
                } else {
                    Rectangle()
                        .fill(AurelixTheme.rule)
                        .frame(height: 1)
                }

                VStack(spacing: 12) {
                    if isSearching {
                        VantageSearchField(
                            placeholder: i18n.text(.proxiesSearchPlaceholder),
                            text: Binding(
                                get: { searchByGroup[group.name] ?? "" },
                                set: { searchByGroup[group.name] = $0 }
                            )
                        )
                    }

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(minimum: 220), spacing: 10),
                            GridItem(.flexible(minimum: 220), spacing: 10),
                        ],
                        spacing: 10
                    ) {
                        ForEach(nodes, id: \.self) { nodeName in
                            let nodeObj = proxyStore.nodesByName[nodeName]
                            CompactProxyNodeCard(
                                nodeName: nodeName,
                                subtitleNow: nodeObj?.isGroup == true ? nodeObj?.now : nil,
                                nodeType: formatNodeType(nodeObj?.type),
                                isSelected: group.now == nodeName,
                                delay: proxyStore.delays[nodeName],
                                isTesting: proxyStore.testingProxyName == nodeName || proxyStore.testingGroupName == group.name,
                                isFavorite: proxyStore.isFavorite(proxy: nodeName, in: group.name),
                                canTestDelay: true,
                                timeoutLabel: i18n.text(.proxiesTimeout),
                                favoriteHelp: proxyStore.isFavorite(proxy: nodeName, in: group.name)
                                    ? i18n.text(.proxiesUnpinFavoriteHelp)
                                    : i18n.text(.proxiesPinFavoriteHelp),
                                testHelp: i18n.text(.proxiesTestNodeHelp),
                                onSelect: {
                                    guard group.now != nodeName else { return }
                                    triggerSwitchToast(for: nodeName)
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
                }
                .padding(14)
            }
        }
        .background(AurelixTheme.surface, in: RoundedRectangle(cornerRadius: AurelixTheme.panelRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.panelRadius, style: .continuous)
                .strokeBorder(AurelixTheme.rule, lineWidth: 1)
        )
    }

    // MARK: - Helpers

    private func seedDefaultExpansionIfNeeded() {
        guard !initializedExpansion, let first = proxyStore.groups.first else { return }
        expandedGroups.insert(first.name)
        initializedExpansion = true
    }

    private func toggleExpand(_ groupName: String) {
        withAnimation(.easeOut(duration: 0.16)) {
            if expandedGroups.contains(groupName) {
                expandedGroups.remove(groupName)
            } else {
                expandedGroups.insert(groupName)
            }
        }
    }

    private func displayedNodes(in group: MihomoProxyNode) -> [String] {
        var list = group.all ?? []
        let query = (searchByGroup[group.name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            list = list.filter { $0.localizedCaseInsensitiveContains(query) }
        }

        switch sortOrder {
        case .original:
            return list
        case .name:
            return list.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        case .latency:
            return list.sorted { lhs, rhs in
                let lDelay = proxyStore.delays[lhs] ?? Int.max
                let rDelay = proxyStore.delays[rhs] ?? Int.max
                let lVal = lDelay > 0 ? lDelay : Int.max - 1
                let rVal = rDelay > 0 ? rDelay : Int.max - 1
                if lVal != rVal { return lVal < rVal }
                return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
            }
        }
    }

    private func formatNodeType(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "vless": return "Vless"
        case "vmess": return "VMess"
        case "hysteria2": return "Hysteria2"
        case "trojan": return "Trojan"
        case "ss", "shadowsocks": return "Shadowsocks"
        case "urltest": return "URLTest"
        case "selector": return "Selector"
        case "direct": return "Direct"
        case "reject": return "Reject"
        default: return raw
        }
    }

    private func localizedProxyMode(_ mode: ProxyMode) -> String {
        switch mode {
        case .rule: return i18n.text(.proxyModeRule)
        case .global: return i18n.text(.proxyModeGlobal)
        case .direct: return i18n.text(.proxyModeDirect)
        }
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

            Button {
                Task { await appStore.refreshProxies() }
            } label: {
                Label(i18n.text(.planSyncAndApply), systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(VantagePrimaryButtonStyle(compact: true))
            .disabled(appStore.accountStore.isBusy)
            .padding(.top, 4)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct GroupIconButton: View {
    let systemImage: String
    let helpText: String
    var isActive: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isActive ? AurelixTheme.accentText : AurelixTheme.inkSecondary)
                .frame(width: 26, height: 26)
                .background(
                    isActive ? AurelixTheme.accent.opacity(0.16) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
        .help(helpText)
    }
}

private struct CompactProxyNodeCard: View {
    let nodeName: String
    let subtitleNow: String?
    let nodeType: String?
    let isSelected: Bool
    let delay: Int?
    let isTesting: Bool
    let isFavorite: Bool
    let canTestDelay: Bool
    let timeoutLabel: String
    let favoriteHelp: String
    let testHelp: String
    let onSelect: () -> Void
    let onTestDelay: () -> Void
    let onToggleFavorite: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if !ProxyRegionFlag.containsFlagEmoji(nodeName),
                       let flag = ProxyRegionFlag.flag(for: nodeName) {
                        Text(flag)
                            .font(.system(size: 14))
                    }

                    Text(nodeName)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(AurelixTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(AurelixTheme.accentText)
                            .transition(.scale.combined(with: .opacity))
                    }
                }

                HStack(spacing: 6) {
                    if let subtitleNow {
                        Text(ProxyRegionFlag.displayName(for: subtitleNow))
                            .font(.system(size: 11))
                            .foregroundStyle(AurelixTheme.inkSecondary)
                            .lineLimit(1)
                    }

                    if let nodeType {
                        Text(nodeType)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(AurelixTheme.inkSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AurelixTheme.surfaceControl, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(AurelixTheme.rule, lineWidth: 1)
                            )
                    }
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                if isFavorite || isHovered {
                    Button(action: onToggleFavorite) {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .font(.system(size: 11))
                            .foregroundStyle(isFavorite ? AurelixTheme.warning : AurelixTheme.inkMuted)
                    }
                    .buttonStyle(.plain)
                    .help(favoriteHelp)
                }

                Button(action: onTestDelay) {
                    if isTesting {
                        ProgressView()
                            .controlSize(.mini)
                    } else if let delay {
                        Text(delay > 0 ? "\(delay) ms" : timeoutLabel)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(delayColor(delay))
                    } else {
                        Image(systemName: "bolt.horizontal")
                            .font(.system(size: 11.5))
                            .foregroundStyle(isHovered ? AurelixTheme.inkSecondary : AurelixTheme.inkMuted.opacity(0.65))
                    }
                }
                .buttonStyle(.plain)
                .disabled(!canTestDelay)
                .help(testHelp)
            }
        }
        .padding(.leading, isSelected ? 13 : 12)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .background(
            isSelected ? AurelixTheme.accent.opacity(0.14) : AurelixTheme.surfaceElevated,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(alignment: .leading) {
            if isSelected {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(AurelixTheme.accentText)
                    .frame(width: 3)
                    .padding(.vertical, 4)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isSelected ? AurelixTheme.accentText.opacity(0.45) : AurelixTheme.rule,
                    lineWidth: 1
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(.easeOut(duration: 0.16), value: isSelected)
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture(perform: onSelect)
    }

    private func delayColor(_ delay: Int) -> Color {
        if delay <= 0 { return AurelixTheme.inkMuted }
        if delay < 120 { return AurelixTheme.success }
        if delay < 250 { return AurelixTheme.warning }
        return AurelixTheme.danger
    }
}
