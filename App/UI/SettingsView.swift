import AppKit
import AppState
import AurelixService
import AurelixShared
import SwiftUI

struct SettingsView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var accountStore: AccountStore
    @EnvironmentObject private var updater: SparkleUpdaterController
    @EnvironmentObject private var i18n: I18nStore

    @AppStorage("aurelix.ui.appearance") private var appearanceRaw = VantageAppearancePreference.dark.rawValue

    @State private var portInput = ""
    @State private var copiedHWID = false
    @State private var isManagingHelper = false

    private let logLevels = ["debug", "info", "warning", "error", "silent"]

    private var appearanceBinding: Binding<VantageAppearancePreference> {
        Binding(
            get: { VantageAppearancePreference(rawValue: appearanceRaw) ?? .dark },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let notice = appStore.lastErrorNotice {
                    VantageBannerNotice(
                        icon: "exclamationmark.triangle.fill",
                        foreground: AurelixTheme.danger,
                        background: AurelixTheme.dangerBg,
                        message: i18n.notice(notice),
                        onDismiss: {
                            appStore.dismissError()
                        }
                    )
                }

                generalSection
                tunHelperSection
                accountAndDeviceSection
                updatesSection
            }
            .padding(22)
        }
        .onAppear {
            portInput = String(appStore.mixedPort)
            appStore.refreshLaunchAtLoginStatus()
            appStore.refreshHelperStatus()
            Task { await appStore.verifyHelperStatus() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appStore.refreshHelperStatus()
            Task { await appStore.verifyHelperStatus() }
        }
    }

    // MARK: - General

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionTitle(i18n.text(.settingsGeneralSection))

            settingsRow(title: i18n.text(.settingsLanguageTitle)) {
                VantageSegmentedControl(
                    options: AppLanguagePreference.allCases,
                    selection: $i18n.preference,
                    style: .neutral,
                    segmentWidth: 74
                ) { pref in
                    i18n.languageName(pref)
                }
            }

            rowDivider

            settingsRow(title: i18n.text(.settingsAppearanceTitle)) {
                VantageSegmentedControl(
                    options: VantageAppearancePreference.allCases,
                    selection: appearanceBinding,
                    style: .neutral,
                    segmentWidth: 74
                ) { pref in
                    localizedAppearance(pref)
                }
            }

            rowDivider

            settingsRow(title: i18n.text(.settingsLaunchAtLoginTitle)) {
                Toggle("", isOn: Binding(
                    get: { appStore.launchAtLoginEnabled },
                    set: { appStore.setLaunchAtLogin($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }

            rowDivider

            settingsRow(title: i18n.text(.settingsMixedPortTitle)) {
                HStack(spacing: 8) {
                    VantageTextField(placeholder: String(AppDefaults.Network.defaultMixedPort), text: $portInput)
                        .frame(width: 84)
                    Button(i18n.text(.apply)) {
                        if let port = Int(portInput.trimmingCharacters(in: .whitespaces)) {
                            Task { await appStore.setMixedPort(port) }
                        }
                    }
                    .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                    .disabled(Int(portInput.trimmingCharacters(in: .whitespaces)) == appStore.mixedPort)
                }
            }

            rowDivider

            settingsRow(title: i18n.text(.settingsAllowLanTitle)) {
                Toggle("", isOn: Binding(
                    get: { appStore.allowLan },
                    set: { newValue in
                        Task { await appStore.setAllowLan(newValue) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }

            rowDivider

            settingsRow(title: i18n.text(.settingsLogLevelTitle)) {
                Menu {
                    ForEach(logLevels, id: \.self) { level in
                        Button {
                            Task { await appStore.setLogLevel(level) }
                        } label: {
                            if appStore.logLevel == level {
                                Label(level.capitalized, systemImage: "checkmark")
                            } else {
                                Text(level.capitalized)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(appStore.logLevel.capitalized)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(AurelixTheme.ink)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10))
                            .foregroundStyle(AurelixTheme.inkMuted)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(
                        AurelixTheme.surfaceControl,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(AurelixTheme.rule, lineWidth: 1)
                    )
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        .vantagePanel()
    }

    // MARK: - Enhanced Mode (TUN)

    private var tunHelperSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                sectionTitle(i18n.text(.settingsTunSection))
                Spacer()
                VantageStatusPill(
                    text: localizedHelperState(appStore.helperInstallState),
                    foreground: appStore.tunHelperInstalled ? AurelixTheme.success : AurelixTheme.warning,
                    background: appStore.tunHelperInstalled ? AurelixTheme.successBg : AurelixTheme.warningBg
                )
            }

            settingsRow(
                title: i18n.text(.settingsTunToggleTitle),
                subtitle: i18n.text(.settingsTunToggleSubtitle)
            ) {
                Toggle("", isOn: Binding(
                    get: { appStore.tunModeEnabled },
                    set: { enabled in
                        Task { await appStore.setTunModeEnabled(enabled) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!appStore.tunHelperInstalled && !appStore.tunModeEnabled)
            }

            rowDivider

            settingsRow(
                title: i18n.text(.settingsHelperDaemonFormat),
                subtitle: i18n.text(.settingsHelperDaemonSubtitle)
            ) {
                switch appStore.helperInstallState {
                case .enabled:
                    Button {
                        Task {
                            isManagingHelper = true
                            defer { isManagingHelper = false }
                            await appStore.uninstallHelper()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isManagingHelper {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(i18n.text(.settingsHelperUninstall))
                        }
                    }
                    .buttonStyle(VantageDangerButtonStyle(compact: true))
                    .disabled(isManagingHelper)
                case .needsUpdate:
                    HStack(spacing: 8) {
                        Button {
                            Task {
                                isManagingHelper = true
                                defer { isManagingHelper = false }
                                await appStore.installHelper()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if isManagingHelper {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(AurelixTheme.accentInk)
                                }
                                Text(i18n.text(.settingsHelperUpdate))
                            }
                        }
                        .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                        .disabled(isManagingHelper)

                        Button {
                            Task {
                                isManagingHelper = true
                                defer { isManagingHelper = false }
                                await appStore.uninstallHelper()
                            }
                        } label: {
                            Text(i18n.text(.settingsHelperUninstall))
                        }
                        .buttonStyle(VantageDangerButtonStyle(compact: true))
                        .disabled(isManagingHelper)
                    }
                case .requiresApproval, .notRegistered, .notFound:
                    Button {
                        Task {
                            isManagingHelper = true
                            defer { isManagingHelper = false }
                            await appStore.installHelper()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isManagingHelper {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(AurelixTheme.accentInk)
                            }
                            Text(i18n.text(.settingsHelperInstall))
                        }
                    }
                    .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                    .disabled(isManagingHelper)
                }
            }
        }
        .vantagePanel()
    }

    // MARK: - Account & Devices

    private var accountAndDeviceSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionTitle(i18n.text(.settingsAccountDeviceSection))

            if let meta = accountStore.deviceMetadata {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(i18n.text(.settingsHWIDTitle))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(AurelixTheme.ink)
                        Text(meta.hwid)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(AurelixTheme.inkMuted)
                            .textSelection(.enabled)
                        Text("\(meta.deviceName) • \(meta.arch.rawValue) • macOS \(meta.osVersion)")
                            .font(.system(size: 11))
                            .foregroundStyle(AurelixTheme.inkSecondary)
                    }
                    Spacer()
                    Button(copiedHWID ? i18n.text(.copied) : i18n.text(.copy)) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(meta.hwid, forType: .string)
                        copiedHWID = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copiedHWID = false
                        }
                    }
                    .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                }
            }

            if accountStore.isAuthenticated {
                rowDivider
                HStack {
                    Text(i18n.format(.settingsSignedInAsFormat, accountStore.accountSummary?.user.email ?? ""))
                        .font(.system(size: 12.5))
                        .foregroundStyle(AurelixTheme.inkSecondary)
                    Spacer()
                    Button(i18n.text(.signOut)) {
                        Task { await appStore.signOutAndDisconnect() }
                    }
                    .buttonStyle(VantageDangerButtonStyle(compact: true))
                }
            }
        }
        .vantagePanel()
    }

    // MARK: - About & Updates

    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionTitle(i18n.text(.settingsUpdatesSection))

            settingsRow(title: i18n.text(.settingsAutoUpdatesTitle)) {
                Toggle("", isOn: $updater.automaticallyChecksForUpdates)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            rowDivider

            HStack {
                Text(i18n.format(.settingsVersionFormat, HWIDProvider.defaultShortAppVersion()))
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(AurelixTheme.inkSecondary)
                Spacer()
                Button(i18n.text(.settingsCheckUpdates)) {
                    updater.checkForUpdates()
                }
                .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                .disabled(!updater.canCheckForUpdates)
            }
        }
        .vantagePanel()
    }

    // MARK: - Helpers

    private func localizedAppearance(_ pref: VantageAppearancePreference) -> String {
        switch pref {
        case .dark: return i18n.text(.appearanceDark)
        case .system: return i18n.text(.appearanceSystem)
        case .light: return i18n.text(.appearanceLight)
        }
    }

    private func localizedHelperState(_ state: HelperDaemonInstallState) -> String {
        switch state {
        case .notRegistered: return i18n.text(.helperStateNotRegistered)
        case .enabled: return i18n.text(.helperStateEnabled)
        case .needsUpdate: return i18n.text(.helperStateNeedsUpdate)
        case .requiresApproval: return i18n.text(.helperStateRequiresApproval)
        case .notFound: return i18n.text(.helperStateNotFound)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(AurelixTheme.inkMuted)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(AurelixTheme.rule)
            .frame(height: 1)
    }

    private func settingsRow<Control: View>(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AurelixTheme.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(AurelixTheme.inkMuted)
                }
            }
            Spacer()
            control()
        }
    }
}
