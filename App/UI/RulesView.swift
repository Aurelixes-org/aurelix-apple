import AppState
import AurelixShared
import SwiftUI

private enum QuickRuleMatchChoice: String, CaseIterable, Identifiable {
    case auto
    case domainSuffix
    case domain
    case domainKeyword
    case ipCIDR

    var id: String { rawValue }

    var preferredMatchType: CustomRuleMatchType? {
        switch self {
        case .auto: return nil
        case .domainSuffix: return .domainSuffix
        case .domain: return .domain
        case .domainKeyword: return .domainKeyword
        case .ipCIDR: return .ipCIDR
        }
    }
}

struct RulesView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var ruleStore: RuleStore
    @EnvironmentObject private var i18n: I18nStore

    @State private var rawInput = ""
    @State private var matchChoice: QuickRuleMatchChoice = .auto
    @State private var selectedAction: CustomRuleAction = .direct
    @State private var searchText = ""
    @State private var showClearConfirm = false

    private var previewParsed: ParsedCustomRuleInput? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let preferred: CustomRuleMatchType?
        if matchChoice == .ipCIDR && CustomRuleInputParser.isValidIPv6(trimmed.split(separator: "/").first.map(String.init) ?? "") {
            preferred = .ipCIDR6
        } else {
            preferred = matchChoice.preferredMatchType
        }
        if case .success(let parsed) = CustomRuleInputParser.parse(rawInput: trimmed, preferredMatchType: preferred) {
            return parsed
        }
        return nil
    }

    private var filteredRules: [CustomRule] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return ruleStore.rules }
        return ruleStore.rules.filter { rule in
            rule.value.localizedCaseInsensitiveContains(query)
                || rule.matchType.rawValue.localizedCaseInsensitiveContains(query)
                || rule.action.rawValue.localizedCaseInsensitiveContains(query)
                || localizedAction(rule.action).localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            quickAddPanel
                .padding(18)

            Rectangle().fill(AurelixTheme.rule).frame(height: 1)

            toolbar
            Rectangle().fill(AurelixTheme.rule).frame(height: 1)

            if ruleStore.rules.isEmpty {
                emptyState(
                    icon: "arrow.triangle.branch",
                    title: i18n.text(.rulesEmptyTitle),
                    subtitle: i18n.text(.rulesEmptySubtitle)
                )
            } else if filteredRules.isEmpty {
                emptyState(
                    icon: "magnifyingglass",
                    title: i18n.text(.rulesEmptySearchTitle),
                    subtitle: i18n.text(.rulesEmptySearchSubtitle)
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredRules) { rule in
                            RuleRowView(
                                rule: rule,
                                actionLabel: localizedAction(rule.action),
                                directLabel: i18n.text(.rulesActionDirect),
                                proxyLabel: i18n.text(.rulesActionProxy),
                                rejectLabel: i18n.text(.rulesActionReject),
                                deleteHelp: i18n.text(.delete),
                                onToggle: {
                                    Task { await appStore.toggleCustomRule(id: rule.id) }
                                },
                                onChangeAction: { newAction in
                                    Task { await appStore.updateCustomRuleAction(id: rule.id, action: newAction) }
                                },
                                onDelete: {
                                    Task { await appStore.deleteCustomRule(id: rule.id) }
                                }
                            )
                        }
                    }
                    .padding(16)
                }
            }
        }
        .alert(
            i18n.text(.rulesClearAllConfirmTitle),
            isPresented: $showClearConfirm
        ) {
            Button(i18n.text(.cancel), role: .cancel) {}
            Button(i18n.text(.clear), role: .destructive) {
                Task { await appStore.clearCustomRules() }
            }
        } message: {
            Text(i18n.text(.rulesClearAllConfirmMessage))
        }
    }

    // MARK: - Quick Add Panel

    private var quickAddPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let notice = appStore.lastErrorNotice {
                VantageBannerNotice(
                    icon: "exclamationmark.triangle.fill",
                    foreground: AurelixTheme.danger,
                    background: AurelixTheme.dangerBg,
                    message: i18n.notice(notice),
                    onDismiss: { appStore.dismissError() }
                )
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(i18n.text(.rulesQuickAddTitle))
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(AurelixTheme.inkMuted)
                Text(i18n.text(.rulesQuickAddSubtitle))
                    .font(.system(size: 12))
                    .foregroundStyle(AurelixTheme.inkSecondary)
            }

            HStack(spacing: 10) {
                VantageTextField(
                    placeholder: i18n.text(.rulesInputPlaceholder),
                    text: $rawInput
                )
                .onSubmit {
                    submitQuickRule()
                }

                Menu {
                    ForEach(QuickRuleMatchChoice.allCases) { choice in
                        Button {
                            matchChoice = choice
                        } label: {
                            if matchChoice == choice {
                                Label(localizedMatchChoice(choice), systemImage: "checkmark")
                            } else {
                                Text(localizedMatchChoice(choice))
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(localizedMatchChoice(matchChoice))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AurelixTheme.ink)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9.5))
                            .foregroundStyle(AurelixTheme.inkMuted)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(
                        AurelixTheme.surfaceControl,
                        in: RoundedRectangle(cornerRadius: AurelixTheme.inputRadius, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: AurelixTheme.inputRadius, style: .continuous)
                            .strokeBorder(AurelixTheme.ruleStrong, lineWidth: 1)
                    )
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .fixedSize()
            }

            HStack(spacing: 12) {
                VantageSegmentedControl(
                    options: CustomRuleAction.allCases,
                    selection: $selectedAction,
                    style: .neutral,
                    segmentWidth: 66
                ) { action in
                    localizedAction(action)
                }

                if let parsed = previewParsed {
                    Text(i18n.format(
                        .rulesDetectedFormat,
                        "\(parsed.matchType.rawValue),\(parsed.value),\(selectedAction.rawValue)"
                    ))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AurelixTheme.inkMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                }

                Spacer()

                Button {
                    submitQuickRule()
                } label: {
                    Label(i18n.text(.rulesAddAction), systemImage: "plus")
                }
                .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                .disabled(rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .vantagePanel(padding: 16)
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            VantageSearchField(placeholder: i18n.text(.rulesSearchPlaceholder), text: $searchText)
                .frame(maxWidth: 320)

            Spacer()

            Text(i18n.format(.rulesCountFormat, ruleStore.enabledRules.count, ruleStore.rules.count))
                .font(.system(size: 11.5, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(AurelixTheme.inkMuted)

            Button {
                showClearConfirm = true
            } label: {
                Label(i18n.text(.clear), systemImage: "trash")
            }
            .buttonStyle(VantageDangerButtonStyle(compact: true))
            .disabled(ruleStore.rules.isEmpty)
        }
        .padding(.horizontal, 18)
        .frame(height: AurelixTheme.topBarHeight)
        .background(AurelixTheme.canvas.ignoresSafeArea(edges: .top))
    }

    // MARK: - Actions & Helpers

    private func submitQuickRule() {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let preferred: CustomRuleMatchType?
        if matchChoice == .ipCIDR && CustomRuleInputParser.isValidIPv6(trimmed.split(separator: "/").first.map(String.init) ?? "") {
            preferred = .ipCIDR6
        } else {
            preferred = matchChoice.preferredMatchType
        }

        let action = selectedAction
        Task {
            if await appStore.addQuickRule(
                rawInput: trimmed,
                preferredMatchType: preferred,
                action: action
            ) != nil {
                rawInput = ""
            }
        }
    }

    private func localizedMatchChoice(_ choice: QuickRuleMatchChoice) -> String {
        switch choice {
        case .auto: return i18n.text(.rulesMatchAuto)
        case .domainSuffix: return i18n.text(.rulesMatchDomainSuffix)
        case .domain: return i18n.text(.rulesMatchDomain)
        case .domainKeyword: return i18n.text(.rulesMatchKeyword)
        case .ipCIDR: return i18n.text(.rulesMatchIPCIDR)
        }
    }

    private func localizedAction(_ action: CustomRuleAction) -> String {
        switch action {
        case .direct: return i18n.text(.rulesActionDirect)
        case .proxy: return i18n.text(.rulesActionProxy)
        case .reject: return i18n.text(.rulesActionReject)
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
                .frame(maxWidth: 400)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct RuleRowView: View {
    let rule: CustomRule
    let actionLabel: String
    let directLabel: String
    let proxyLabel: String
    let rejectLabel: String
    let deleteHelp: String
    let onToggle: () -> Void
    let onChangeAction: (CustomRuleAction) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { _ in onToggle() }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(rule.value)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(rule.isEnabled ? AurelixTheme.ink : AurelixTheme.inkMuted)
                        .lineLimit(1)
                        .textSelection(.enabled)

                    Text(rule.matchType.rawValue)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(AurelixTheme.inkSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AurelixTheme.surfaceControl, in: Capsule())
                }
            }

            Spacer()

            Menu {
                Button {
                    onChangeAction(.direct)
                } label: {
                    if rule.action == .direct {
                        Label(directLabel, systemImage: "checkmark")
                    } else {
                        Text(directLabel)
                    }
                }
                Button {
                    onChangeAction(.proxy)
                } label: {
                    if rule.action == .proxy {
                        Label(proxyLabel, systemImage: "checkmark")
                    } else {
                        Text(proxyLabel)
                    }
                }
                Button {
                    onChangeAction(.reject)
                } label: {
                    if rule.action == .reject {
                        Label(rejectLabel, systemImage: "checkmark")
                    } else {
                        Text(rejectLabel)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(actionForeground)
                        .frame(width: 6, height: 6)
                    Text(actionLabel)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(actionForeground)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(actionForeground.opacity(0.75))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(actionBackground, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(actionForeground.opacity(0.25), lineWidth: 1)
                )
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 12))
                    .foregroundStyle(AurelixTheme.inkMuted)
            }
            .buttonStyle(.plain)
            .help(deleteHelp)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .opacity(rule.isEnabled ? 1.0 : 0.6)
        .background(AurelixTheme.surface, in: RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous)
                .strokeBorder(AurelixTheme.rule, lineWidth: 1)
        )
    }

    private var actionForeground: Color {
        switch rule.action {
        case .direct: return AurelixTheme.success
        case .proxy: return AurelixTheme.accentText
        case .reject: return AurelixTheme.danger
        }
    }

    private var actionBackground: Color {
        switch rule.action {
        case .direct: return AurelixTheme.successBg
        case .proxy: return AurelixTheme.surfaceElevated
        case .reject: return AurelixTheme.dangerBg
        }
    }
}
