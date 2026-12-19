import AppState
import AurelixService
import AurelixShared
import SwiftUI

struct OverviewView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var accountStore: AccountStore
    @EnvironmentObject private var i18n: I18nStore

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

                if let error = appStore.lastErrorMessage ?? accountStore.lastErrorMessage {
                    VantageBannerNotice(
                        icon: "exclamationmark.triangle.fill",
                        foreground: AurelixTheme.danger,
                        background: AurelixTheme.dangerBg,
                        message: error
                    )
                }

                if appStore.recoveredStaleProxyOnLaunch {
                    VantageBannerNotice(
                        icon: "checkmark.shield.fill",
                        foreground: AurelixTheme.info,
                        background: AurelixTheme.infoBg,
                        message: i18n.text(.recoveredProxyNotice)
                    )
                }

                connectionHeroCard
                accountCard
                planCard
            }
            .padding(22)
        }
    }

    // MARK: - Hero Connection Card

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

                        VantageStatusPill(
                            text: appStore.lifecycleState.isRunning
                                ? i18n.text(.overviewOnlineBadge)
                                : i18n.text(.overviewIdleBadge),
                            foreground: appStore.lifecycleState.isRunning ? AurelixTheme.success : AurelixTheme.inkMuted,
                            background: appStore.lifecycleState.isRunning ? AurelixTheme.successBg : AurelixTheme.surfaceElevated,
                            dotColor: appStore.lifecycleState.isRunning ? AurelixTheme.success : AurelixTheme.inkMuted
                        )
                    }

                    Text("\(localizedLifecycleStatus)  •  127.0.0.1:\(String(appStore.mixedPort))")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(AurelixTheme.inkMuted)
                }

                Spacer()

                if appStore.systemProxyEnabled {
                    Button {
                        Task { await appStore.toggleQuickConnect() }
                    } label: {
                        Label(i18n.text(.overviewDisconnect), systemImage: "stop.fill")
                    }
                    .buttonStyle(VantageDangerButtonStyle())
                } else {
                    Button {
                        Task { await appStore.toggleQuickConnect() }
                    } label: {
                        Label(i18n.text(.overviewConnect), systemImage: "play.fill")
                    }
                    .buttonStyle(VantagePrimaryButtonStyle())
                }
            }

            Rectangle()
                .fill(AurelixTheme.rule)
                .frame(height: 1)

            HStack(spacing: 16) {
                HStack(spacing: 3) {
                    ForEach(ProxyMode.allCases) { mode in
                        let selected = appStore.proxyMode == mode
                        Button {
                            Task { await appStore.setProxyMode(mode) }
                        } label: {
                            Text(localizedProxyMode(mode))
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? AurelixTheme.accentInk : AurelixTheme.inkSecondary)
                                .padding(.horizontal, 13)
                                .frame(height: 26)
                                .background(
                                    selected ? AurelixTheme.accent : Color.clear,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(AurelixTheme.surfaceControl, in: Capsule())
                .overlay(Capsule().strokeBorder(AurelixTheme.rule, lineWidth: 1))

                Spacer()

                OverviewTrafficBadge(trafficStore: appStore.trafficStore)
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
                    Task { await accountStore.refreshAccountAndDevices() }
                } label: {
                    Label(i18n.text(.refresh), systemImage: "arrow.clockwise")
                }
                .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                .disabled(accountStore.isBusy)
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
                            value: nextRotation.formatted(date: .abbreviated, time: .omitted)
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
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(i18n.text(.planSectionTitle))
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(AurelixTheme.inkMuted)

                Spacer()

                if let count = accountStore.accountSummary?.memberships.count, count > 0 {
                    Text(i18n.format(.planCountFormat, count))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(AurelixTheme.inkMuted)
                }
            }

            let memberships = accountStore.accountSummary?.memberships ?? []
            if memberships.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(i18n.text(.planEmptyTitle))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(AurelixTheme.ink)
                    Text(i18n.text(.planEmptySubtitle))
                        .font(.system(size: 12))
                        .foregroundStyle(AurelixTheme.inkMuted)
                }
                .padding(.vertical, 4)
            } else {
                VStack(spacing: 12) {
                    ForEach(memberships) { plan in
                        planRowView(plan)
                    }
                }
            }
        }
        .vantagePanel()
    }

    private func planRowView(_ plan: SubscriptionPlan) -> some View {
        let isSyncedActive: Bool = {
            if case .membership(let id) = accountStore.activeProfile?.source {
                return id == plan.membershipId
            }
            return false
        }()

        let quota = quotaMetrics(for: plan, isSyncedActive: isSyncedActive)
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
                                foreground: AurelixTheme.accent,
                                background: AurelixTheme.accent.opacity(0.10)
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
                        Text("\(i18n.text(.planStartPrefix)): \(plan.startsAt.formatted(date: .abbreviated, time: .omitted))")
                        Text("•")
                            .foregroundStyle(AurelixTheme.ruleStrong)
                        Text("\(i18n.text(.planExpiresPrefix)): \(plan.expiresAt.formatted(date: .abbreviated, time: .omitted))")
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(AurelixTheme.inkSecondary)
                }

                Spacer()

                Button {
                    Task { await accountStore.syncMembershipSubscription(plan) }
                } label: {
                    Label(
                        isSyncedActive
                            ? i18n.text(.planResyncConfig)
                            : i18n.text(.planSyncAndApply),
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                }
                .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                .disabled(accountStore.isBusy)
            }

            if let quota {
                VStack(alignment: .leading, spacing: 7) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(AurelixTheme.surfaceControl)
                            Capsule()
                                .fill(quota.fraction > 0.85 ? AurelixTheme.warning : AurelixTheme.accent)
                                .frame(width: max(6, geo.size.width * quota.fraction))
                        }
                    }
                    .frame(height: 6)

                    HStack {
                        Text(
                            i18n.format(
                                .planUsedFormat,
                                ByteCountDisplayFormatter.formatBytes(quota.used),
                                ByteCountDisplayFormatter.formatBytes(quota.total)
                            )
                        )
                        .monospacedDigit()

                        Spacer()

                        if let usage = plan.usage {
                            Text("↑ \(ByteCountDisplayFormatter.formatBytes(usage.billedUplinkBytes))  ↓ \(ByteCountDisplayFormatter.formatBytes(usage.billedDownlinkBytes))")
                                .monospacedDigit()
                        } else {
                            let remaining = max(0, quota.total - quota.used)
                            Text(i18n.format(.planRemainingFormat, ByteCountDisplayFormatter.formatBytes(remaining)))
                                .monospacedDigit()
                        }
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(AurelixTheme.inkMuted)
                }
            }
        }
        .padding(14)
        .background(AurelixTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous)
                .strokeBorder(isSyncedActive ? AurelixTheme.accent.opacity(0.45) : AurelixTheme.rule, lineWidth: 1)
        )
    }

    // MARK: - Helpers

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
        let count = accountStore.devices.count
        if let limit = summary.deviceLimit {
            return "\(count) / \(limit)"
        }
        return "\(count)"
    }

    private func quotaMetrics(for plan: SubscriptionPlan, isSyncedActive: Bool) -> (used: Int64, total: Int64, fraction: Double)? {
        if let total = plan.monthlyTrafficBytes, total > 0 {
            let used = plan.usedTrafficBytes ?? plan.usage?.billedTotalBytes ?? 0
            let fraction = min(1.0, max(0.0, Double(used) / Double(total)))
            return (used, total, fraction)
        }
        if isSyncedActive, let userInfo = accountStore.activeProfile?.userInfo, userInfo.total > 0 {
            return (userInfo.usedBytes, userInfo.total, userInfo.usageFraction)
        }
        return nil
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
        case .running(let mode, let version):
            let modeLabel = mode == .privileged ? i18n.text(.execModePrivileged) : i18n.text(.execModeUser)
            return i18n.format(.lifecycleRunningFormat, modeLabel, version)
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
                    .foregroundStyle(AurelixTheme.accent)
                Text(trafficStore.formattedUpload)
                    .foregroundStyle(AurelixTheme.ink)
            }
        }
        .font(.system(size: 12, weight: .medium, design: .monospaced))
        .monospacedDigit()
    }
}
