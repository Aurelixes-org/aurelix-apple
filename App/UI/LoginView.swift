import AppState
import AurelixService
import SwiftUI

/// Standalone authentication gate shown before any proxy or account features are accessible.
struct LoginView: View {
    @ObservedObject var accountStore: AccountStore
    @EnvironmentObject private var i18n: I18nStore

    @State private var emailInput = ""
    @State private var passwordInput = ""

    var body: some View {
        ZStack {
            AurelixTheme.canvas.ignoresSafeArea()

            RadialGradient(
                colors: [
                    AurelixTheme.accent.opacity(0.08),
                    Color.clear,
                ],
                center: .top,
                startRadius: 20,
                endRadius: 460
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top bar: quick language switch
                HStack {
                    Spacer()
                    Button {
                        i18n.toggleQuickLanguage()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                                .font(.system(size: 11))
                            Text(i18n.text(.languageToggleShort))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(AurelixTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background(AurelixTheme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(AurelixTheme.rule, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.top, 18)

                Spacer()

                // Centered Vantage Auth Card
                VStack(alignment: .leading, spacing: 20) {
                    brandHeader

                    if let upgrade = accountStore.upgradeRequiredMessage {
                        VantageBannerNotice(
                            icon: "arrow.up.circle.fill",
                            foreground: AurelixTheme.warning,
                            background: AurelixTheme.warningBg,
                            message: "\(i18n.text(.updateRequiredPrefix)): \(upgrade)"
                        )
                    }

                    if let error = accountStore.lastErrorMessage {
                        VantageBannerNotice(
                            icon: "exclamationmark.triangle.fill",
                            foreground: AurelixTheme.danger,
                            background: AurelixTheme.dangerBg,
                            message: error
                        )
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(i18n.text(.loginEmailLabel))
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.7)
                                .foregroundStyle(AurelixTheme.inkMuted)
                            VantageTextField(placeholder: i18n.text(.loginEmailPlaceholder), text: $emailInput)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(i18n.text(.loginPasswordLabel))
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.7)
                                .foregroundStyle(AurelixTheme.inkMuted)
                            VantageTextField(placeholder: "••••••••", text: $passwordInput, isSecure: true)
                                .onSubmit {
                                    submitPasswordLogin()
                                }
                        }
                    }

                    Button {
                        submitPasswordLogin()
                    } label: {
                        HStack(spacing: 8) {
                            if accountStore.isBusy {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(AurelixTheme.accentInk)
                            }
                            Text(accountStore.isBusy ? i18n.text(.loginSigningIn) : i18n.text(.loginSignIn))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(VantagePrimaryButtonStyle())
                    .disabled(accountStore.isBusy || !canSubmitPassword)

                    HStack(spacing: 10) {
                        Rectangle().fill(AurelixTheme.rule).frame(height: 1)
                        Text(i18n.text(.loginOrDivider))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(AurelixTheme.inkMuted)
                        Rectangle().fill(AurelixTheme.rule).frame(height: 1)
                    }

                    HStack(spacing: 8) {
                        Button {
                            Task { await accountStore.signInWithOAuth(provider: .google) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "g.circle.fill")
                                    .font(.system(size: 13))
                                Text("Google")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                        .disabled(accountStore.isBusy)

                        Button {
                            Task { await accountStore.signInWithOAuth(provider: .github) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.left.forwardslash.chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("GitHub")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VantageSecondaryButtonStyle(compact: true))
                        .disabled(accountStore.isBusy)
                    }
                }
                .vantagePanel(cornerRadius: 14, padding: 26, background: AurelixTheme.surface, borderColor: AurelixTheme.rule)
                .frame(maxWidth: 400)

                Spacer()

                HStack(spacing: 12) {
                    Text("Aurelix for macOS \(HWIDProvider.defaultAppVersion())")
                    if let hwid = accountStore.deviceMetadata?.hwid {
                        Text("•")
                            .foregroundStyle(AurelixTheme.ruleStrong)
                        Text("\(i18n.text(.loginFooterDevicePrefix)) \(hwid.prefix(12))")
                    }
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(AurelixTheme.inkMuted)
                .padding(.bottom, 18)
            }
        }
    }

    private var brandHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AurelixTheme.accent)
                        .frame(width: 28, height: 28)
                    Image(systemName: "sparkle")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AurelixTheme.accentInk)
                }

                Text("Aurelix")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(AurelixTheme.ink)

                Spacer()
            }

            Text(i18n.text(.loginSubtitle))
                .font(.system(size: 12.5))
                .foregroundStyle(AurelixTheme.inkSecondary)
        }
    }

    private var canSubmitPassword: Bool {
        !emailInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !passwordInput.isEmpty
    }

    private func submitPasswordLogin() {
        guard canSubmitPassword, !accountStore.isBusy else { return }
        Task {
            await accountStore.signInWithPassword(email: emailInput, password: passwordInput)
        }
    }
}
