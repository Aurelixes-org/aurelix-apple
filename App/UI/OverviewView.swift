import AppKit
import AppState
import AurelixService
import AurelixShared
import SwiftUI

private enum PlanCardTab: String, CaseIterable, Identifiable {
    case plans
    case trafficPacks

    var id: String { rawValue }
}

private enum HelperUpdatePromptContext {
    case quickConnect
    case enableTun
}

struct OverviewView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var accountStore: AccountStore
    @EnvironmentObject private var i18n: I18nStore
    @AppStorage("aurelix.onboarding.promptedTunHelper") private var hasPromptedTunHelper = false

    @State private var selectedPlanTab: PlanCardTab = .plans
    @State private var isTogglingConnection = false
    @State private var isTogglingSystemProxy = false
    @State private var isTogglingTun = false
    @State private var isRefreshingAccount = false
    @State private var syncingPlanId: String?
    @State private var syncedPlanFeedbackId: String?
    @State private var showFirstConnectTunPrompt = false
    @State private var pendingHelperUpdateContext: HelperUpdatePromptContext?
    @State private var copiedTerminalProxy = false
    @State private var expandedDevicePlanIDs: Set<String> = []
    @State private var pendingUnbindDevice: ClientDevice?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let upgrade = accountStore.upgradeRequiredMessage {
                    VantageBannerNotice(
                        icon: "arrow.up.circle.fill",
                        foreground: AurelixTheme.warning,
                        background: AurelixTheme.warningBg,
                        message: "\(i18n.text(.updateRequiredPrefix)): \(upgrade)"
                    )
                }

                if let notice = appStore.lastErrorNotice ?? accountStore.lastErrorNotice {
                    VantageBannerNotice(
                        icon: "exclamationmark.triangle.fill",
                        foreground: AurelixTheme.danger,
                        background: AurelixTheme.dangerBg,
                        message: i18n.notice(notice),
                        onDismiss: {
                            appStore.dismissError()
                            accountStore.dismissError()
                        }
                    )
                }

                if appStore.recoveredStaleProxyOnLaunch {
                    VantageBannerNotice(
                        icon: "checkmark.shield.fill",
                        foreground: AurelixTheme.info,
                        background: AurelixTheme.infoBg,
                        message: i18n.text(.recoveredProxyNotice),
                        onDismiss: {
                            appStore.dismissRecoveredProxyNotice()
                        }
                    )
                }

                connectionHeroCard
                accountCard
                planCard
            }
            .padding(22)
        }
        .alert(i18n.text(.tunPromptTitle), isPresented: $showFirstConnectTunPrompt) {
            Button(i18n.text(.tunPromptInstallAndConnect)) {
                hasPromptedTunHelper = true
                Task {
                    isTogglingConnection = true
                    defer { isTogglingConnection = false }
                    let installed = await appStore.installHelper()
                    if installed {
                        let tunStarted = await appStore.setTunModeEnabled(true)
                        if tunStarted {
                            await appStore.setSystemProxyEnabled(true, skipEligibilityCheck: true)
                        }
                    } else if appStore.lastErrorNotice == nil {
                        await appStore.setSystemProxyEnabled(true)
                    }
                }
            }
            Button(i18n.text(.tunPromptUseSystemProxy), role: .cancel) {
                hasPromptedTunHelper = true
                Task {
                    isTogglingConnection = true
                    defer { isTogglingConnection = false }
                    await appStore.setSystemProxyEnabled(true)
                }
            }
        } message: {
            Text(i18n.text(.tunPromptMessage))
        }
        .alert(
            i18n.text(.tunUpdatePromptTitle),
            isPresented: Binding(
                get: { pendingHelperUpdateContext != nil },
                set: { if !$0 { pendingHelperUpdateContext = nil } }
            )
        ) {
            Button(i18n.text(.tunUpdatePromptAction)) {
                let context = pendingHelperUpdateContext
                pendingHelperUpdateContext = nil
                Task {
                    switch context {
                    case .quickConnect:
                        isTogglingConnection = true
                        defer { isTogglingConnection = false }
                        let updated = await appStore.installHelper()
                        if updated {
                            await appStore.toggleQuickConnect()
                        }
                    case .enableTun:
                        isTogglingTun = true
                        defer { isTogglingTun = false }
                        let updated = await appStore.installHelper()
                        if updated {
                            await appStore.setTunModeEnabled(true)
                        }
                    case .none:
                        break
                    }
                }
            }
            if pendingHelperUpdateContext == .quickConnect {
                Button(i18n.text(.tunUpdatePromptUseSystemProxy)) {
                    pendingHelperUpdateContext = nil
                    Task {
                        isTogglingConnection = true
                        defer { isTogglingConnection = false }
                        await appStore.setSystemProxyEnabled(true)
                    }
                }
            }
            Button(i18n.text(.cancel), role: .cancel) {
                pendingHelperUpdateContext = nil
            }
        } message: {
            Text(i18n.text(.tunUpdatePromptMessage))
        }
        .alert(
            i18n.text(.unbindCurrentConfirmTitle),
            isPresented: Binding(
                get: { pendingUnbindDevice != nil },
                set: { if !$0 { pendingUnbindDevice = nil } }
            )
        ) {
            Button(i18n.text(.unbindCurrentDevice), role: .destructive) {
                if let device = pendingUnbindDevice {
                    pendingUnbindDevice = nil
                    Task { await appStore.unbindDevice(device) }
                }
            }
            Button(i18n.text(.cancel), role: .cancel) {
                pendingUnbindDevice = nil
            }
        } message: {
            Text(i18n.text(.unbindCurrentConfirmMessage))
        }
    }

    // MARK: - Hero Connection Card

    private var isConnectionBusy: Bool {
        isTogglingConnection
            || appStore.lifecycleState == .starting
            || appStore.lifecycleState == .stopping
    }

    private var connectionHeroCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    Circle()
                        .fill(isProtected ? AurelixTheme.successBg : AurelixTheme.surfaceElevated)
                        .frame(width: 48, height: 48)
                    Circle()
                        .strokeBorder(isProtected ? AurelixTheme.success.opacity(0.45) : AurelixTheme.ruleStrong, lineWidth: 1)
                        .frame(width: 48, height: 48)
                    Image(systemName: isProtected ? "shield.checkered" : "network")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(isProtected ? AurelixTheme.success : AurelixTheme.inkMuted)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(connectionHeadline)
                            .font(.system(size: 18, weight: .regular))
                            .foregroundStyle(AurelixTheme.ink)

                        let isBusyTransition = isTogglingConnection
                            || appStore.lifecycleState == .starting
                            || appStore.lifecycleState == .stopping
                        VantageStatusPill(
                            text: isBusyTransition
                                ? (appStore.systemProxyEnabled ? i18n.text(.lifecycleStopping) : i18n.text(.lifecycleStarting))
                                : (isProtected ? i18n.text(.overviewOnlineBadge) : i18n.text(.overviewIdleBadge)),
                            foreground: isBusyTransition
                                ? AurelixTheme.warning
                                : (isProtected ? AurelixTheme.success : AurelixTheme.inkMuted),
                            background: isBusyTransition
                                ? AurelixTheme.warningBg
                                : (isProtected ? AurelixTheme.successBg : AurelixTheme.surfaceElevated),
                            dotColor: isBusyTransition
                                ? AurelixTheme.warning
                                : (isProtected ? AurelixTheme.success : AurelixTheme.inkMuted)
                        )
                    }

                    OverviewActiveNodeSubtitle(
                        proxyStore: appStore.proxyStore,
                        proxyMode: appStore.proxyMode
                    )
                }

                Spacer()

                if isProtected {
                    Button {
                        Task {
                            isTogglingConnection = true
                            defer { isTogglingConnection = false }
                            await appStore.toggleQuickConnect()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isConnectionBusy {
                                ProgressView()
                                    .controlSize(.small)
                                Text(i18n.text(.lifecycleStopping))
                            } else {
                                Image(systemName: "stop.fill")
                                Text(i18n.text(.overviewDisconnect))
                            }
                        }
                    }
                    .buttonStyle(VantageDangerButtonStyle())
                    .disabled(isConnectionBusy)
                } else {
                    Button {
                        Task {
                            isTogglingConnection = true
                            defer { isTogglingConnection = false }
                            let helperState = await appStore.verifyHelperStatus()
                            if helperState == .needsUpdate {
                                pendingHelperUpdateContext = .quickConnect
                                return
                            }
                            if helperState != .enabled && !hasPromptedTunHelper {
                                showFirstConnectTunPrompt = true
                                return
                            }
                            await appStore.toggleQuickConnect()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isConnectionBusy {
                                ProgressView()
                                    .controlSize(.small)
                                Text(i18n.text(.lifecycleStarting))
                            } else {
                                Image(systemName: "play.fill")
                                Text(i18n.text(.overviewConnect))
                            }
                        }
                    }
                    .buttonStyle(VantagePrimaryButtonStyle())
                    .disabled(isConnectionBusy)
                }
            }

            Rectangle()
                .fill(AurelixTheme.rule)
                .frame(height: 1)

            HStack(spacing: 16) {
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

                OverviewTrafficBadge(trafficStore: appStore.trafficStore)
            }

            Rectangle()
                .fill(AurelixTheme.rule)
                .frame(height: 1)

            // Independent System Proxy & TUN Mode quick controls + Terminal Proxy command copy
            HStack(spacing: 12) {
                heroToggleChip(
                    title: i18n.text(.overviewSystemProxyLabel),
                    isOn: Binding(
                        get: { appStore.systemProxyEnabled },
                        set: { enabled in
                            Task {
                                isTogglingSystemProxy = true
                                defer { isTogglingSystemProxy = false }
                                await appStore.setSystemProxyEnabled(enabled)
                            }
                        }
                    ),
                    isLoading: isTogglingSystemProxy,
                    disabled: isConnectionBusy || isTogglingSystemProxy
                )

                heroToggleChip(
                    title: i18n.text(.overviewTunModeLabel),
                    isOn: Binding(
                        get: { appStore.tunModeEnabled },
                        set: { enabled in
                            Task {
                                isTogglingTun = true
                                defer { isTogglingTun = false }
                                if enabled {
                                    let helperState = await appStore.verifyHelperStatus()
                                    if helperState == .needsUpdate {
                                        pendingHelperUpdateContext = .enableTun
                                        return
                                    }
                                    if helperState != .enabled {
                                        let installed = await appStore.installHelper()
                                        guard installed else { return }
                                    }
                                }
                                await appStore.setTunModeEnabled(enabled)
                            }
                        }
                    ),
                    isLoading: isTogglingTun,
                    disabled: isConnectionBusy || isTogglingTun
                )

                Spacer()

                Button {
                    copyTerminalProxyCommand()
                } label: {
                    Label(
                        copiedTerminalProxy
                            ? i18n.text(.overviewTerminalProxyCopied)
                            : i18n.text(.overviewTerminalProxyCopy),
                        systemImage: copiedTerminalProxy ? "checkmark" : "terminal"
                    )
                }
                .buttonStyle(VantageSecondaryButtonStyle(compact: true))
            }
        }
        .vantagePanel()
    }

    // MARK: - Standalone Account Card

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(i18n.text(.accountSectionTitle))
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(AurelixTheme.inkMuted)

                Spacer()

                Button {
                    Task {
                        isRefreshingAccount = true
                        defer { isRefreshingAccount = false }
                        let refreshed = await accountStore.refreshAccountAndDevices()
                        if refreshed {
                            await appStore.evaluateActiveConnectionPolicyNow()
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if isRefreshingAccount {
                            ProgressView()
                                .controlSize(.small)
                            Text(i18n.text(.refreshing))
                        } else {
                            Image(systemName: "arrow.clockwise")
                            Text(i18n.text(.refresh))
                        }
                    }
                }
                .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                .disabled(accountStore.isBusy || isRefreshingAccount)
            }

            if let summary = accountStore.accountSummary {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(summary.user.email)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(AurelixTheme.ink)

                            let isActive = summary.user.status.lowercased() == "active"
                            VantageStatusPill(
                                text: isActive ? i18n.text(.accountStatusActive) : summary.user.status.uppercased(),
                                foreground: isActive ? AurelixTheme.success : AurelixTheme.danger,
                                background: isActive ? AurelixTheme.successBg : AurelixTheme.dangerBg
                            )
                        }

                        Text("\(i18n.text(.accountUserIdPrefix)): \(summary.user.id)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(AurelixTheme.inkMuted)
                            .textSelection(.enabled)
                    }

                    Spacer()
                }

                Rectangle()
                    .fill(AurelixTheme.rule)
                    .frame(height: 1)

                HStack(spacing: 16) {
                    accountMetricItem(
                        label: i18n.text(.accountBoundDevices),
                        value: deviceQuotaText(summary: summary)
                    )

                    accountMetricItem(
                        label: i18n.text(.accountThisDevice),
                        value: accountStore.deviceMetadata?.deviceName ?? "Mac"
                    )

                    accountMetricItem(
                        label: i18n.text(.accountSubscriptionCredential),
                        value: summary.subscription?.token != nil
                            ? i18n.text(.accountCredentialActive)
                            : i18n.text(.accountCredentialNotIssued)
                    )

                    if let nextRotation = summary.subscription?.nextRotationAt {
                        accountMetricItem(
                            label: i18n.text(.accountNextRotation),
                            value: i18n.formatDate(nextRotation)
                        )
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(i18n.text(.accountLoading))
                        .font(.system(size: 12.5))
                        .foregroundStyle(AurelixTheme.inkMuted)
                }
            }
        }
        .vantagePanel()
    }

    // MARK: - Standalone Plan Card

    private var planCard: some View {
        let visibleMemberships = (accountStore.accountSummary?.memberships ?? []).filter(\.isVisibleInPlanList)
        let trafficPacks = accountStore.trafficAccount?.entries ?? []
        let trafficBalance = accountStore.trafficAccount?.balanceBytes ?? 0

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VantageSegmentedControl(
                    options: PlanCardTab.allCases,
                    selection: $selectedPlanTab
                ) { tab in
                    switch tab {
                    case .plans:
                        return "\(i18n.text(.planTabPlans)) (\(visibleMemberships.count))"
                    case .trafficPacks:
                        if accountStore.trafficAccount != nil {
                            return "\(i18n.text(.planTabTrafficPacks)) (\(trafficPacks.count))"
                        }
                        return i18n.text(.planTabTrafficPacks)
                    }
                }

                Spacer()

                if selectedPlanTab == .trafficPacks {
                    if trafficBalance > 0 {
                        VantageStatusPill(
                            text: i18n.format(.trafficPackTotalRemainingFormat, ByteCountDisplayFormatter.formatBytes(trafficBalance)),
                            foreground: AurelixTheme.accentText,
                            background: AurelixTheme.accent.opacity(0.16)
                        )
                    }
                    if !trafficPacks.isEmpty {
                        Button {
                            openPricingPage()
                        } label: {
                            Label(i18n.text(.trafficPackBuyAction), systemImage: "arrow.up.right")
                        }
                        .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                    }
                } else if !visibleMemberships.isEmpty {
                    Button {
                        openPricingPage()
                    } label: {
                        Label(i18n.text(.planBuyAction), systemImage: "arrow.up.right")
                    }
                    .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                }
            }

            switch selectedPlanTab {
            case .plans:
                if visibleMemberships.isEmpty {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(i18n.text(.planEmptyTitle))
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(AurelixTheme.ink)
                            Text(i18n.text(.planEmptySubtitle))
                                .font(.system(size: 12))
                                .foregroundStyle(AurelixTheme.inkMuted)
                        }
                        Spacer()
                        Button {
                            openPricingPage()
                        } label: {
                            Label(i18n.text(.planBuyAction), systemImage: "arrow.up.right")
                        }
                        .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                    }
                    .padding(.vertical, 4)
                } else {
                    VStack(spacing: 12) {
                        ForEach(visibleMemberships) { plan in
                            planRowView(plan)
                        }
                    }
                }

            case .trafficPacks:
                if trafficPacks.isEmpty {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(i18n.text(.trafficPackEmptyTitle))
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(AurelixTheme.ink)
                            Text(i18n.text(.trafficPackEmptySubtitle))
                                .font(.system(size: 12))
                                .foregroundStyle(AurelixTheme.inkMuted)
                        }
                        Spacer()
                        Button {
                            openPricingPage()
                        } label: {
                            Label(i18n.text(.trafficPackBuyAction), systemImage: "arrow.up.right")
                        }
                        .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                    }
                    .padding(.vertical, 4)
                } else {
                    VStack(spacing: 10) {
                        ForEach(trafficPacks) { pack in
                            trafficPackRowView(pack)
                        }
                    }
                }
            }
        }
        .vantagePanel()
    }

    private func trafficPackRowView(_ pack: TrafficPackEntry) -> some View {
        let isAvailable = pack.remainingBytes > 0

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(i18n.format(.trafficPackItemTitleFormat, ByteCountDisplayFormatter.formatBytes(pack.deltaBytes)))
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(AurelixTheme.ink)

                        VantageStatusPill(
                            text: isAvailable
                                ? i18n.text(.trafficPackAvailableBadge)
                                : i18n.text(.trafficPackDepletedBadge),
                            foreground: isAvailable ? AurelixTheme.success : AurelixTheme.danger,
                            background: isAvailable ? AurelixTheme.successBg : AurelixTheme.dangerBg
                        )
                    }

                    Text("\(i18n.text(.trafficPackPurchasedPrefix)): \(i18n.formatDateTime(pack.createdAt))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AurelixTheme.inkSecondary)
                }

                Spacer()

                Text(i18n.format(.planRemainingFormat, ByteCountDisplayFormatter.formatBytes(pack.remainingBytes)))
                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isAvailable ? AurelixTheme.accentText : AurelixTheme.danger)
            }

            VStack(alignment: .leading, spacing: 6) {
                quotaProgressBar(
                    fraction: pack.usageFraction,
                    hasUsage: pack.usedBytes > 0,
                    fillColor: !isAvailable
                        ? AurelixTheme.danger
                        : (pack.usageFraction > 0.85 ? AurelixTheme.warning : AurelixTheme.accent)
                )

                HStack {
                    Text(
                        i18n.format(
                            .planUsedFormat,
                            ByteCountDisplayFormatter.formatBytes(pack.usedBytes),
                            ByteCountDisplayFormatter.formatBytes(pack.deltaBytes)
                        )
                    )
                    .monospacedDigit()
                    Spacer()
                    Text(i18n.format(.planRemainingFormat, ByteCountDisplayFormatter.formatBytes(pack.remainingBytes)))
                        .monospacedDigit()
                        .foregroundStyle(isAvailable ? AurelixTheme.inkMuted : AurelixTheme.danger)
                }
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(AurelixTheme.inkMuted)
            }
        }
        .padding(14)
        .background(AurelixTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous)
                .strokeBorder(AurelixTheme.rule, lineWidth: 1)
        )
    }

    private func planRowView(_ plan: SubscriptionPlan) -> some View {
        let isSyncedActive: Bool = {
            if case .membership(let id) = accountStore.activeProfile?.source {
                return id == plan.membershipId
            }
            return false
        }()

        let trafficAccount = accountStore.trafficAccount
        let quota = plan.quotaBreakdown(
            trafficPackDebitedBytes: accountStore.currentMonthTrafficPackDebitedBytes(for: plan.membershipId),
            trafficAccount: trafficAccount,
            fallbackUserInfo: isSyncedActive ? accountStore.activeProfile?.userInfo : nil
        )
        let displayPlanName = (!i18n.isChinese && !(plan.planNameEn?.isEmpty ?? true))
            ? (plan.planNameEn ?? plan.planName)
            : plan.planName

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(displayPlanName)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AurelixTheme.ink)

                        let statePill = localizedPlanState(plan)
                        VantageStatusPill(
                            text: statePill.label,
                            foreground: statePill.fg,
                            background: statePill.bg
                        )

                        if isSyncedActive {
                            VantageStatusPill(
                                text: i18n.text(.planSyncedBadge),
                                foreground: AurelixTheme.accentText,
                                background: AurelixTheme.accent.opacity(0.18)
                            )
                        }
                    }

                    HStack(spacing: 8) {
                        if let planType = plan.planType {
                            Text(localizedPlanType(planType))
                        }
                        if let subType = plan.subscriptionType {
                            Text("•")
                                .foregroundStyle(AurelixTheme.ruleStrong)
                            Text(localizedSubscriptionType(subType))
                        }
                        Text("•")
                            .foregroundStyle(AurelixTheme.ruleStrong)
                        Text("\(i18n.text(.planStartPrefix)): \(i18n.formatDate(plan.startsAt))")
                        Text("•")
                            .foregroundStyle(AurelixTheme.ruleStrong)
                        Text("\(i18n.text(.planExpiresPrefix)): \(i18n.formatDate(plan.expiresAt))")
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(AurelixTheme.inkSecondary)
                }

                Spacer()

                if !plan.isActive && plan.isQuotaExhausted {
                    Button {
                        openPricingPage()
                    } label: {
                        Label(i18n.text(.trafficPackBuyAction), systemImage: "arrow.up.right")
                    }
                    .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                } else {
                    let isSyncingThisPlan = syncingPlanId == plan.membershipId
                    let didJustSyncThisPlan = syncedPlanFeedbackId == plan.membershipId
                    Button {
                        Task {
                            syncingPlanId = plan.membershipId
                            syncedPlanFeedbackId = nil
                            await accountStore.syncMembershipSubscription(plan)
                            let succeeded = accountStore.lastErrorNotice == nil
                            syncingPlanId = nil
                            if succeeded {
                                syncedPlanFeedbackId = plan.membershipId
                                try? await Task.sleep(for: .seconds(1.8))
                                if syncedPlanFeedbackId == plan.membershipId {
                                    syncedPlanFeedbackId = nil
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isSyncingThisPlan {
                                ProgressView()
                                    .controlSize(.small)
                                Text(i18n.text(.planSyncing))
                            } else if didJustSyncThisPlan {
                                Image(systemName: "checkmark")
                                Text(i18n.text(.planSyncDone))
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                Text(isSyncedActive ? i18n.text(.planResyncConfig) : i18n.text(.planSyncAndApply))
                            }
                        }
                    }
                    .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                    .disabled(accountStore.isBusy || syncingPlanId != nil)
                }
            }

            if let quota {
                let hasTrafficPackReserve = (trafficAccount?.balanceBytes ?? 0) > 0
                let baseFillColor: Color = {
                    if plan.isQuotaExhausted || (quota.isBaseExhausted && !hasTrafficPackReserve) {
                        return AurelixTheme.danger
                    }
                    if quota.isBaseExhausted || quota.baseUsageFraction > 0.85 {
                        return AurelixTheme.warning
                    }
                    return AurelixTheme.accent
                }()
                let baseExhaustedTextColor: Color = (plan.isQuotaExhausted || !hasTrafficPackReserve)
                    ? AurelixTheme.danger
                    : AurelixTheme.warning

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(i18n.text(.planBaseTrafficLabel))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(AurelixTheme.inkSecondary)

                        Spacer()

                        HStack(spacing: 6) {
                            Text(
                                i18n.format(
                                    .planUsedFormat,
                                    ByteCountDisplayFormatter.formatBytes(quota.baseUsedBytes),
                                    ByteCountDisplayFormatter.formatBytes(quota.baseTotalBytes)
                                )
                            )
                            .foregroundStyle(quota.isBaseExhausted ? baseExhaustedTextColor : AurelixTheme.ink)

                            Text("·")
                                .foregroundStyle(AurelixTheme.ruleStrong)

                            Text(
                                quota.isBaseExhausted
                                    ? i18n.text(.planQuotaDepletedLabel)
                                    : i18n.format(.planRemainingFormat, ByteCountDisplayFormatter.formatBytes(quota.baseRemainingBytes))
                            )
                            .foregroundStyle(quota.isBaseExhausted ? baseExhaustedTextColor : AurelixTheme.inkMuted)
                        }
                        .font(.system(size: 11.5, design: .monospaced))
                        .monospacedDigit()
                    }

                    quotaProgressBar(
                        fraction: quota.baseUsageFraction,
                        hasUsage: quota.baseUsedBytes > 0,
                        fillColor: baseFillColor
                    )

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        HStack(spacing: i18n.isChinese ? 0 : 4) {
                            Text(
                                i18n.format(
                                    .planTotalUsedFormat,
                                    ByteCountDisplayFormatter.formatBytes(quota.displayTotalUsedBytes)
                                )
                            )
                            .foregroundStyle(AurelixTheme.inkMuted)

                            if quota.trafficPackUsedBytes > 0 {
                                Button {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        selectedPlanTab = .trafficPacks
                                    }
                                } label: {
                                    Text(
                                        i18n.format(
                                            .planTotalBreakdownFormat,
                                            ByteCountDisplayFormatter.formatBytes(quota.baseUsedBytes),
                                            ByteCountDisplayFormatter.formatBytes(quota.trafficPackUsedBytes)
                                        )
                                    )
                                    .foregroundStyle(AurelixTheme.inkSecondary)
                                }
                                .buttonStyle(.plain)
                                .help(i18n.text(.planTabTrafficPacks))
                            }
                        }

                        Spacer()

                        if let usage = plan.usage {
                            let directions = quota.displayDirections(
                                rawUplink: usage.billedUplinkBytes,
                                rawDownlink: usage.billedDownlinkBytes
                            )
                            Text("↑ \(ByteCountDisplayFormatter.formatBytes(directions.uplink))  ↓ \(ByteCountDisplayFormatter.formatBytes(directions.downlink))")
                                .foregroundStyle(AurelixTheme.inkMuted)
                        }
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .monospacedDigit()
                }
            }

            // Per-plan bound devices toggle & inline management panel
            planDevicesSection(for: plan)
        }
        .padding(14)
        .background(AurelixTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous)
                .strokeBorder(isSyncedActive ? AurelixTheme.accent.opacity(0.45) : AurelixTheme.rule, lineWidth: 1)
        )
    }

    // MARK: - Per-Plan Device Management

    @ViewBuilder
    private func planDevicesSection(for plan: SubscriptionPlan) -> some View {
        let planDevices = accountStore.devices(for: plan.membershipId)
        let boundCount = plan.boundDeviceCount ?? planDevices.count
        let effectiveLimit: Int? = {
            if let planLimit = plan.effectiveDeviceLimit { return planLimit }
            if let acctLimit = accountStore.accountSummary?.deviceLimit, acctLimit > 0 { return acctLimit }
            return nil
        }()
        let isExpanded = expandedDevicePlanIDs.contains(plan.membershipId)
        let isAtLimit = effectiveLimit.map { boundCount >= $0 } ?? false

        VStack(alignment: .leading, spacing: 8) {
            Rectangle()
                .fill(AurelixTheme.rule)
                .frame(height: 1)

            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        if isExpanded {
                            expandedDevicePlanIDs.remove(plan.membershipId)
                        } else {
                            expandedDevicePlanIDs.insert(plan.membershipId)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "laptopcomputer.and.iphone")
                            .font(.system(size: 11))
                        Text(
                            effectiveLimit.map { i18n.format(.planDevicesLimitFormat, boundCount, $0) }
                                ?? i18n.format(.planDevicesUnlimitedFormat, boundCount)
                        )
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(isAtLimit ? AurelixTheme.warning : AurelixTheme.inkSecondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()
            }

            if isExpanded {
                if planDevices.isEmpty {
                    Text(i18n.text(.planDevicesEmpty))
                        .font(.system(size: 11.5))
                        .foregroundStyle(AurelixTheme.inkMuted)
                        .padding(.top, 2)
                } else {
                    VStack(spacing: 6) {
                        ForEach(planDevices) { device in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(device.deviceName)
                                            .font(.system(size: 12, weight: device.isCurrent ? .medium : .regular))
                                            .foregroundStyle(AurelixTheme.ink)
                                        if device.isCurrent {
                                            VantageStatusPill(
                                                text: i18n.isChinese ? "本机" : "This Mac",
                                                foreground: AurelixTheme.accentText,
                                                background: AurelixTheme.accent.opacity(0.16)
                                            )
                                        }
                                    }
                                    Text(i18n.format(.settingsLastSeenFormat, i18n.formatDateTime(device.lastSeenAt)))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(AurelixTheme.inkMuted)
                                }

                                Spacer()

                                if device.isCurrent {
                                    Button(i18n.text(.unbindDevice)) {
                                        pendingUnbindDevice = device
                                    }
                                    .buttonStyle(VantageDangerButtonStyle(compact: true))
                                    .disabled(accountStore.isBusy)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(AurelixTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(AurelixTheme.rule, lineWidth: 1)
                            )
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    // MARK: - Helpers

    private func heroToggleChip(
        title: String,
        isOn: Binding<Bool>,
        isLoading: Bool = false,
        disabled: Bool
    ) -> some View {
        let highlighted = isOn.wrappedValue || isLoading
        return HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(highlighted ? AurelixTheme.ink : AurelixTheme.inkSecondary)

            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(disabled)
                .opacity(isLoading ? 0 : 1)
                .allowsHitTesting(!isLoading)
                .overlay {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.75)
                    }
                }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(
            highlighted ? AurelixTheme.accent.opacity(0.12) : AurelixTheme.surfaceControl,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    highlighted ? AurelixTheme.accentText.opacity(0.35) : AurelixTheme.rule,
                    lineWidth: 1
                )
        )
    }

    private var pricingURL: URL {
        AppEndpoints.pricingURL()
    }

    private func openPricingPage() {
        NSWorkspace.shared.open(pricingURL)
    }

    private func copyTerminalProxyCommand() {
        let host = AppDefaults.Network.loopbackHost
        let port = appStore.mixedPort
        let cmd = "export https_proxy=http://\(host):\(port) http_proxy=http://\(host):\(port) all_proxy=socks5://\(host):\(port)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
        copiedTerminalProxy = true
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            copiedTerminalProxy = false
        }
    }

    private func accountMetricItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(AurelixTheme.inkMuted)
            Text(value)
                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                .foregroundStyle(AurelixTheme.ink)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func deviceQuotaText(summary: AccountSummary) -> String {
        let visibleMembershipIDs = Set(summary.memberships.filter(\.isVisibleInPlanList).map(\.membershipId))
        let uniqueBoundHWIDs = Set(
            accountStore.devices
                .filter { device in
                    guard let membershipId = device.membershipId else { return false }
                    return visibleMembershipIDs.contains(membershipId)
                }
                .map(\.hwid)
        )
        let count = uniqueBoundHWIDs.count
        if let limit = summary.deviceLimit {
            return "\(count) / \(limit)"
        }
        return "\(count)"
    }

    private func quotaProgressBar(fraction: Double, hasUsage: Bool, fillColor: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AurelixTheme.surfaceControl)
                Capsule()
                    .fill(fillColor)
                    .frame(width: hasUsage ? max(6, geo.size.width * fraction) : 0)
            }
        }
        .frame(height: 6)
    }

    private var isProtected: Bool {
        appStore.systemProxyEnabled || appStore.tunModeEnabled
    }

    private var connectionHeadline: String {
        if appStore.tunModeEnabled {
            return i18n.text(.statusTunProtected)
        }
        if appStore.systemProxyEnabled {
            return i18n.text(.statusProxyActive)
        }
        return i18n.text(.overviewNotConnected)
    }

    private var localizedLifecycleStatus: String {
        switch appStore.lifecycleState {
        case .stopped:
            return i18n.text(.lifecycleStopped)
        case .starting:
            return i18n.text(.lifecycleStarting)
        case .running:
            return i18n.text(.lifecycleRunningFormat)
        case .reloading:
            return i18n.text(.lifecycleReloading)
        case .stopping:
            return i18n.text(.lifecycleStopping)
        case .failed(let msg):
            return "\(i18n.text(.lifecycleFailedPrefix)): \(msg)"
        }
    }

    private func localizedProxyMode(_ mode: ProxyMode) -> String {
        switch mode {
        case .rule: return i18n.text(.proxyModeRule)
        case .global: return i18n.text(.proxyModeGlobal)
        case .direct: return i18n.text(.proxyModeDirect)
        }
    }

    private func localizedPlanType(_ type: PlanType) -> String {
        switch type {
        case .shared: return i18n.text(.planTypeShared)
        case .dedicated: return i18n.text(.planTypeDedicated)
        case .unknown(let raw): return raw
        }
    }

    private func localizedSubscriptionType(_ type: SubscriptionType) -> String {
        switch type {
        case .subscription: return i18n.text(.planSubTypeSubscription)
        case .oneTime: return i18n.text(.planSubTypeOneTime)
        case .unknown(let raw): return raw
        }
    }

    private func localizedPlanState(_ plan: SubscriptionPlan) -> (label: String, fg: Color, bg: Color) {
        if plan.isQuotaExhausted {
            return (i18n.text(.planStateQuotaExhausted), AurelixTheme.danger, AurelixTheme.dangerBg)
        }
        if let state = plan.serviceState {
            switch state {
            case .active:
                return (i18n.text(.planStateActive), AurelixTheme.success, AurelixTheme.successBg)
            case .preparing:
                return (i18n.text(.planStatePreparing), AurelixTheme.info, AurelixTheme.infoBg)
            case .limited:
                return (i18n.text(.planStateLimited), AurelixTheme.warning, AurelixTheme.warningBg)
            case .pausing, .paused:
                return (i18n.text(.planStatePaused), AurelixTheme.warning, AurelixTheme.warningBg)
            case .expired:
                return (i18n.text(.planStateExpired), AurelixTheme.danger, AurelixTheme.dangerBg)
            case .cancelled:
                return (i18n.text(.planStateCancelled), AurelixTheme.danger, AurelixTheme.dangerBg)
            case .unknown(let raw):
                return (raw.uppercased(), AurelixTheme.inkSecondary, AurelixTheme.surfaceControl)
            }
        }
        return (
            plan.isActive ? i18n.text(.planStateActive) : plan.status.rawValue.uppercased(),
            plan.isActive ? AurelixTheme.success : AurelixTheme.warning,
            plan.isActive ? AurelixTheme.successBg : AurelixTheme.warningBg
        )
    }
}

/// Isolated 1Hz traffic reader so OverviewView itself doesn't re-render every second.
private struct OverviewActiveNodeSubtitle: View {
    @ObservedObject var proxyStore: ProxyStore
    let proxyMode: ProxyMode
    @EnvironmentObject private var i18n: I18nStore

    var body: some View {
        Text(displayText)
            .font(.system(size: 12.5))
            .foregroundStyle(AurelixTheme.inkSecondary)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private var displayText: String {
        if proxyMode == .direct {
            return i18n.text(.overviewDirectModeSubtitle)
        }
        guard let primaryGroup = proxyStore.groups.first,
              let selected = primaryGroup.now,
              !selected.isEmpty else {
            return i18n.text(.overviewNoNodeSelected)
        }
        if let selectedNode = proxyStore.nodesByName[selected],
           selectedNode.isGroup,
           let leaf = selectedNode.now,
           !leaf.isEmpty {
            return "\(selected) · \(ProxyRegionFlag.displayName(for: leaf))"
        }
        return ProxyRegionFlag.displayName(for: selected)
    }
}

private struct OverviewTrafficBadge: View {
    @ObservedObject var trafficStore: TrafficStore

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AurelixTheme.info)
                Text(trafficStore.formattedDownload)
                    .foregroundStyle(AurelixTheme.ink)
            }
            HStack(spacing: 5) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AurelixTheme.accentText)
                Text(trafficStore.formattedUpload)
                    .foregroundStyle(AurelixTheme.ink)
            }
        }
        .font(.system(size: 12, weight: .medium, design: .monospaced))
        .monospacedDigit()
    }
}
