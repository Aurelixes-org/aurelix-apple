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

    private let logLevels = ["debug", "info", "warning", "error", "silent"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                generalSection
                tunHelperSection
                accountAndDeviceSection
                updatesAndDiagnosticsSection
            }
            .padding(22)
        }
        .onAppear {
            portInput = String(appStore.mixedPort)
            appStore.refreshLaunchAtLoginStatus()
            appStore.refreshHelperStatus()
        }
    }

    // MARK: - General & Kernel

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(i18n.text(.settingsGeneralSection))

            settingsRow(
                title: i18n.text(.settingsLanguageTitle),
                subtitle: i18n.text(.settingsLanguageSubtitle)
            ) {
                Picker("", selection: $i18n.preference) {
                    ForEach(AppLanguagePreference.allCases) { pref in
                        Text(i18n.languageName(pref)).tag(pref)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 240)
            }

            rowDivider

            settingsRow(
                title: i18n.text(.settingsAppearanceTitle),
                subtitle: i18n.text(.settingsAppearanceSubtitle)
            ) {
                Picker("", selection: $appearanceRaw) {
                    ForEach(VantageAppearancePreference.allCases) { pref in
                        Text(localizedAppearance(pref)).tag(pref.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 240)
            }

            rowDivider

            settingsRow(
                title: i18n.text(.settingsLaunchAtLoginTitle),
                subtitle: i18n.text(.settingsLaunchAtLoginSubtitle)
            ) {
                Toggle("", isOn: Binding(
                    get: { appStore.launchAtLoginEnabled },
                    set: { appStore.setLaunchAtLogin($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }

            rowDivider

            settingsRow(
                title: i18n.text(.settingsMixedPortTitle),
                subtitle: i18n.text(.settingsMixedPortSubtitle)
            ) {
                HStack(spacing: 8) {
                    VantageTextField(placeholder: "7890", text: $portInput)
                        .frame(width: 88)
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

            settingsRow(
                title: i18n.text(.settingsAllowLanTitle),
                subtitle: i18n.text(.settingsAllowLanSubtitle)
            ) {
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

            settingsRow(
                title: i18n.text(.settingsLogLevelTitle),
                subtitle: i18n.text(.settingsLogLevelSubtitle)
            ) {
                Picker("", selection: Binding(
                    get: { appStore.logLevel },
                    set: { newLevel in
                        Task { await appStore.setLogLevel(newLevel) }
                    }
                )) {
                    ForEach(logLevels, id: \.self) { level in
                        Text(level.capitalized).tag(level)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
            }
        }
        .vantagePanel()
    }

    // MARK: - TUN Mode (Privileged Helper)

    private var tunHelperSection: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                title: i18n.format(.settingsHelperDaemonFormat, HelperConstants.helperBundleIdentifier),
                subtitle: i18n.text(.settingsHelperDaemonSubtitle)
            ) {
                switch appStore.helperInstallState {
                case .enabled:
                    Button(i18n.text(.settingsHelperUninstall)) {
                        Task { await appStore.uninstallHelper() }
                    }
                    .buttonStyle(VantageDangerButtonStyle(compact: true))
                case .requiresApproval:
                    Button(i18n.text(.settingsHelperOpenSystemSettings)) {
                        appStore.openHelperSystemSettings()
                    }
                    .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                case .notRegistered, .notFound:
                    Button(i18n.text(.settingsHelperInstall)) {
                        appStore.installHelper()
                    }
                    .buttonStyle(VantagePrimaryButtonStyle(compact: true))
                }
            }
        }
        .vantagePanel()
    }

    // MARK: - Account & Device

    private var accountAndDeviceSection: some View {
        VStack(alignment: .leading, spacing: 14) {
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

            if !accountStore.devices.isEmpty {
                rowDivider
                VStack(alignment: .leading, spacing: 8) {
                    Text(i18n.text(.settingsBoundDevicesTitle))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AurelixTheme.inkSecondary)

                    ForEach(accountStore.devices) { device in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.isCurrent ? "\(device.deviceName)\(i18n.text(.settingsThisMacSuffix))" : device.deviceName)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(AurelixTheme.ink)
                                Text(i18n.format(.settingsLastSeenFormat, device.lastSeenAt.formatted(date: .abbreviated, time: .shortened)))
                                    .font(.system(size: 11))
                                    .foregroundStyle(AurelixTheme.inkMuted)
                            }
                            Spacer()
                            if !device.isCurrent {
                                Button(i18n.text(.revoke)) {
                                    Task { await accountStore.revokeDevice(device) }
                                }
                                .buttonStyle(VantageDangerButtonStyle(compact: true))
                            }
                        }
                    }
                }
            }

            if accountStore.isAuthenticated {
                rowDivider
                HStack {
                    Text(i18n.format(.settingsSignedInAsFormat, accountStore.accountSummary?.user.email ?? "Account"))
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

    // MARK: - Updates & Diagnostics

    private var updatesAndDiagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(i18n.text(.settingsUpdatesSection))

            settingsRow(
                title: i18n.text(.settingsAutoUpdatesTitle),
                subtitle: i18n.text(.settingsAutoUpdatesSubtitle)
            ) {
                Toggle("", isOn: $updater.automaticallyChecksForUpdates)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            rowDivider

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(i18n.format(.settingsVersionFormat, HWIDProvider.defaultAppVersion(), AurelixContractConstants.contractVersion))
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(AurelixTheme.ink)
                    Text("UDS: \(appStore.paths.userSocketPath)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(AurelixTheme.inkMuted)
                        .textSelection(.enabled)
                }
                Spacer()
                HStack(spacing: 8) {
                    Button(i18n.text(.settingsCheckUpdates)) {
                        updater.checkForUpdates()
                    }
                    .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                    .disabled(!updater.canCheckForUpdates)

                    Button(i18n.text(.settingsOpenDataFolder)) {
                        NSWorkspace.shared.open(appStore.paths.applicationSupportDirectory)
                    }
                    .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                }
            }

            if let status = updater.statusMessage {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(AurelixTheme.inkMuted)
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
        subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AurelixTheme.ink)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(AurelixTheme.inkMuted)
            }
            Spacer()
            control()
        }
    }
}
