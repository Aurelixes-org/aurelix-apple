import AppKit
import AppState
import AurelixService
import SwiftUI

/// Standalone authentication gate aligned with Aurelix Web (`UserAuthenticationPage.vue` + `AuthHorizonBackground.vue`).
struct LoginView: View {
    @ObservedObject var accountStore: AccountStore
    @EnvironmentObject private var i18n: I18nStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var emailInput = ""
    @State private var passwordInput = ""

    var body: some View {
        ZStack {
            AuthHorizonBackgroundView()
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
                        .background(AurelixTheme.surface.opacity(0.76), in: Capsule())
                        .overlay(Capsule().strokeBorder(AurelixTheme.rule, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)

                Spacer()

                // Centered Frosted Vantage Auth Panel (matches Web UserAuthenticationPage)
                VStack(alignment: .leading, spacing: 18) {
                    brandHeader

                    if let upgrade = accountStore.upgradeRequiredMessage {
                        VantageBannerNotice(
                            icon: "arrow.up.circle.fill",
                            foreground: AurelixTheme.warning,
                            background: AurelixTheme.warningBg,
                            message: "\(i18n.text(.updateRequiredPrefix)): \(upgrade)"
                        )
                    }

                    if let notice = accountStore.lastErrorNotice {
                        VantageBannerNotice(
                            icon: "exclamationmark.triangle.fill",
                            foreground: AurelixTheme.danger,
                            background: AurelixTheme.dangerBg,
                            message: i18n.notice(notice),
                            onDismiss: {
                                accountStore.dismissError()
                            }
                        )
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(i18n.text(.loginEmailLabel))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AurelixTheme.inkSecondary)

                            VantageTextField(placeholder: i18n.text(.loginEmailPlaceholder), text: $emailInput)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(i18n.text(.loginPasswordLabel))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AurelixTheme.inkSecondary)

                            SecureField("••••••••", text: $passwordInput)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13))
                                .foregroundStyle(AurelixTheme.ink)
                                .padding(.horizontal, 11)
                                .frame(height: 36)
                                .background(
                                    AurelixTheme.surfaceControl,
                                    in: RoundedRectangle(cornerRadius: AurelixTheme.inputRadius, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: AurelixTheme.inputRadius, style: .continuous)
                                        .strokeBorder(AurelixTheme.ruleStrong, lineWidth: 1)
                                )
                                .onSubmit {
                                    signInWithPassword()
                                }
                        }
                    }

                    Button {
                        signInWithPassword()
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
                    .disabled(!canSubmitPassword || accountStore.isBusy)

                    HStack(spacing: 12) {
                        Rectangle().fill(AurelixTheme.rule).frame(height: 1)
                        Text(i18n.text(.loginOrDivider))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AurelixTheme.inkMuted)
                        Rectangle().fill(AurelixTheme.rule).frame(height: 1)
                    }
                    .padding(.vertical, 2)

                    // Stacked full-width OAuth pill buttons (matching Web layout)
                    VStack(spacing: 10) {
                        Button {
                            Task { await accountStore.signInWithOAuth(provider: .google) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "g.circle.fill")
                                    .font(.system(size: 14))
                                Text(i18n.text(.loginContinueGoogle))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VantageSecondaryButtonStyle())
                        .disabled(accountStore.isBusy)

                        Button {
                            Task { await accountStore.signInWithOAuth(provider: .github) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "chevron.left.forwardslash.chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(i18n.text(.loginContinueGitHub))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(VantageSecondaryButtonStyle())
                        .disabled(accountStore.isBusy)
                    }

                    // Registration link -> opens official portal register page
                    HStack(spacing: 5) {
                        Spacer()
                        Text(i18n.text(.loginNoAccountPrompt))
                            .font(.system(size: 12.5))
                            .foregroundStyle(AurelixTheme.inkMuted)

                        Button {
                            openRegistrationPage()
                        } label: {
                            Text(i18n.text(.loginRegisterAction))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(AurelixTheme.ink)
                                .underline()
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering {
                                NSCursor.pointingHand.push()
                            } else {
                                NSCursor.pop()
                            }
                        }
                        Spacer()
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 28)
                .frame(width: 400)
                .background(
                    AurelixTheme.surface.opacity(colorScheme == .dark ? 0.78 : 0.88),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .background(
                    .ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(AurelixTheme.ruleStrong.opacity(0.85), lineWidth: 1)
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.55 : 0.08),
                    radius: 36,
                    x: 0,
                    y: 18
                )

                Spacer()

                footerBar
                    .padding(.bottom, 16)
            }
        }
    }

    // MARK: - Subviews

    private var brandHeader: some View {
        HStack(spacing: 14) {
            AurelixMarkShape()
                .fill(AurelixTheme.accent)
                .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 3) {
                Text(i18n.text(.loginWelcomeTitle))
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(AurelixTheme.ink)

                Text(i18n.text(.loginSubtitle))
                    .font(.system(size: 13))
                    .foregroundStyle(AurelixTheme.inkSecondary)
                    .lineLimit(2)
            }
        }
        .padding(.bottom, 4)
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Text("Aurelix for macOS \(appVersionString)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(AurelixTheme.inkMuted)

            if let device = accountStore.deviceMetadata {
                Text("•")
                    .foregroundStyle(AurelixTheme.ruleStrong)
                Text("\(i18n.text(.loginFooterDevicePrefix)) \(String(device.hwid.prefix(12)))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AurelixTheme.inkMuted)
            }
        }
    }

    // MARK: - Actions & Registration URL

    private var canSubmitPassword: Bool {
        !emailInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !passwordInput.isEmpty
    }

    private var appVersionString: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    /// Resolves the official registration URL from `AURELIX_REGISTER_URL` (env / Info.plist),
    /// defaulting to the Aurelix portal registration page.
    private var registrationURL: URL {
        if let env = ProcessInfo.processInfo.environment["AURELIX_REGISTER_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty,
           let url = URL(string: env) {
            return url
        }
        if let plist = Bundle.main.object(forInfoDictionaryKey: "AURELIX_REGISTER_URL") as? String {
            let trimmed = plist.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, let url = URL(string: trimmed) {
                return url
            }
        }
        return URL(string: "https://portal.aurelixes.com/register")!
    }

    private func openRegistrationPage() {
        NSWorkspace.shared.open(registrationURL)
    }

    private func signInWithPassword() {
        guard canSubmitPassword else { return }
        let email = emailInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = passwordInput
        Task {
            await accountStore.signInWithPassword(email: email, password: password)
            if accountStore.isAuthenticated {
                passwordInput = ""
            }
        }
    }
}

// MARK: - Aurelix Geometric "A" Brand Mark (Matches Web SVG `viewBox="0 0 64 64"`)

struct AurelixMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 64.0
        let sy = rect.height / 64.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        var path = Path()
        // Primary left-to-apex blade: M8 54 L27 10 L35 10 L45 32 L34 38 L31 30 L21 54 Z
        path.move(to: pt(8, 54))
        path.addLine(to: pt(27, 10))
        path.addLine(to: pt(35, 10))
        path.addLine(to: pt(45, 32))
        path.addLine(to: pt(34, 38))
        path.addLine(to: pt(31, 30))
        path.addLine(to: pt(21, 54))
        path.closeSubpath()

        // Lower-right accent foot: M36 43 L48 36 L56 54 L43 54 Z
        path.move(to: pt(36, 43))
        path.addLine(to: pt(48, 36))
        path.addLine(to: pt(56, 54))
        path.addLine(to: pt(43, 54))
        path.closeSubpath()

        return path
    }
}

// MARK: - Animated Auth Horizon Background (Matches Web `AuthHorizonBackground.vue`)

private struct AuthHorizonBackgroundView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
            let floatPhase = (sin((t / 14.0) * .pi * 2.0) + 1.0) * 0.5 // 14s gentle float
            let pulsePhase = (sin((t / 7.0) * .pi * 2.0) + 1.0) * 0.5  // 7s breathing pulse

            Canvas { context, size in
                let isDark = colorScheme == .dark
                let backdrop = isDark ? Color(hex: 0x050506) : Color(hex: 0xF5F6F8)
                let lineTint = isDark ? Color.white : Color(hex: 0x111318)
                let accent = AurelixTheme.accent
                let cool = Color(hex: 0x64B5FF)

                // 1. Base backdrop
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(backdrop))

                // 2. Gently floating ambient radial lights (matches .auth-horizon-lights)
                let dx = -12.0 * floatPhase
                let dy = 8.0 * floatPhase
                let glowScale = 1.0 + 0.025 * floatPhase
                let lightIntensity: Double = isDark ? 1.0 : 0.45

                func drawAmbientGlow(
                    centerFrac: CGPoint,
                    radiusFrac: CGFloat,
                    colors: [Color]
                ) {
                    let center = CGPoint(
                        x: size.width * centerFrac.x + dx,
                        y: size.height * centerFrac.y + dy
                    )
                    let radius = max(size.width, size.height) * radiusFrac * glowScale
                    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .radialGradient(
                            Gradient(colors: colors),
                            center: center,
                            startRadius: 0,
                            endRadius: radius
                        )
                    )
                }

                // Top center wash
                drawAmbientGlow(
                    centerFrac: CGPoint(x: 0.5, y: 0.10),
                    radiusFrac: 0.52,
                    colors: [
                        lineTint.opacity(0.14 * lightIntensity),
                        accent.opacity(0.08 * lightIntensity),
                        .clear,
                    ]
                )
                // Bottom horizon wash
                drawAmbientGlow(
                    centerFrac: CGPoint(x: 0.5, y: 0.96),
                    radiusFrac: 0.48,
                    colors: [
                        accent.opacity(0.16 * lightIntensity),
                        accent.opacity(0.05 * lightIntensity),
                        .clear,
                    ]
                )
                // Left cool wash
                drawAmbientGlow(
                    centerFrac: CGPoint(x: 0.16, y: 0.46),
                    radiusFrac: 0.34,
                    colors: [
                        cool.opacity(0.09 * lightIntensity),
                        .clear,
                    ]
                )
                // Right lime wash
                drawAmbientGlow(
                    centerFrac: CGPoint(x: 0.84, y: 0.46),
                    radiusFrac: 0.34,
                    colors: [
                        accent.opacity(0.11 * lightIntensity),
                        .clear,
                    ]
                )

                // 3. Coordinate transform from Web SVG viewBox (1440 x 900) with aspect-fill ("slice")
                let scale = max(size.width / 1440.0, size.height / 900.0)
                let offsetX = (size.width - 1440.0 * scale) * 0.5
                let offsetY = (size.height - 900.0 * scale) * 0.5
                func mapPt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: offsetX + x * scale, y: offsetY + y * scale)
                }

                let horizonCenter = mapPt(720, 1120)

                // 4. Concentric orbital rings
                let ringSpecs: [(r: CGFloat, opacity: Double)] = [
                    (640, isDark ? 0.10 : 0.08),
                    (760, isDark ? 0.15 : 0.11),
                    (1000, isDark ? 0.12 : 0.09),
                    (1120, isDark ? 0.07 : 0.06),
                ]
                for spec in ringSpecs {
                    let r = spec.r * scale
                    let rect = CGRect(x: horizonCenter.x - r, y: horizonCenter.y - r, width: r * 2, height: r * 2)
                    context.stroke(
                        Path(ellipseIn: rect),
                        with: .color(lineTint.opacity(spec.opacity)),
                        lineWidth: 1.0
                    )
                }

                // 5. Radial spokes from horizon center
                let spokeTargets: [(x: CGFloat, y: CGFloat, opacity: Double)] = [
                    (180, 80, isDark ? 0.09 : 0.07),
                    (460, 20, isDark ? 0.09 : 0.07),
                    (720, 0, isDark ? 0.12 : 0.09),
                    (980, 20, isDark ? 0.09 : 0.07),
                    (1260, 80, isDark ? 0.09 : 0.07),
                ]
                for target in spokeTargets {
                    var spoke = Path()
                    spoke.move(to: horizonCenter)
                    spoke.addLine(to: mapPt(target.x, target.y))
                    context.stroke(
                        spoke,
                        with: .color(lineTint.opacity(target.opacity)),
                        lineWidth: 1.0
                    )
                }

                // 6. Primary glowing lime-white orbital arc (r = 880) with subtle breathing pulse
                let primaryRadius = 880.0 * scale
                let primaryRect = CGRect(
                    x: horizonCenter.x - primaryRadius,
                    y: horizonCenter.y - primaryRadius,
                    width: primaryRadius * 2,
                    height: primaryRadius * 2
                )
                let primaryAlpha = 0.80 + 0.20 * pulsePhase

                // Soft outer halo behind primary arc
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: 7))
                    layer.stroke(
                        Path(ellipseIn: primaryRect),
                        with: .color(accent.opacity((isDark ? 0.20 : 0.26) * primaryAlpha)),
                        lineWidth: 7.0
                    )
                }

                // Crisp gradient primary arc
                let arcGradient = Gradient(stops: [
                    .init(color: lineTint.opacity(0.06 * primaryAlpha), location: 0.0),
                    .init(color: accent.opacity((isDark ? 0.65 : 0.80) * primaryAlpha), location: 0.34),
                    .init(color: (isDark ? Color.white : AurelixTheme.accentText).opacity(0.86 * primaryAlpha), location: 0.50),
                    .init(color: accent.opacity((isDark ? 0.65 : 0.80) * primaryAlpha), location: 0.66),
                    .init(color: lineTint.opacity(0.06 * primaryAlpha), location: 1.0),
                ])
                context.stroke(
                    Path(ellipseIn: primaryRect),
                    with: .linearGradient(
                        arcGradient,
                        startPoint: CGPoint(x: size.width * 0.12, y: 0),
                        endPoint: CGPoint(x: size.width * 0.88, y: 0)
                    ),
                    lineWidth: 1.6
                )

                // 7. Four pulsing orbital nodes (2 lime accent + 2 crisp white)
                let nodeAlpha = 0.78 + 0.22 * pulsePhase
                let accentNodes: [(x: CGFloat, y: CGFloat)] = [(388, 306), (1052, 306)]
                for pt in accentNodes {
                    let center = mapPt(pt.x, pt.y)
                    let haloR: CGFloat = 14 * scale
                    let haloRect = CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2)
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: 6))
                        layer.fill(
                            Path(ellipseIn: haloRect),
                            with: .color(accent.opacity((isDark ? 0.42 : 0.55) * nodeAlpha))
                        )
                    }
                    let coreR: CGFloat = max(2.8, 3.2 * scale)
                    let coreRect = CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2)
                    context.fill(
                        Path(ellipseIn: coreRect),
                        with: .color((isDark ? Color(hex: 0xD0F39B) : AurelixTheme.accentText).opacity(nodeAlpha))
                    )
                }

                let whiteNodes: [(x: CGFloat, y: CGFloat)] = [(240, 530), (1196, 522)]
                for pt in whiteNodes {
                    let center = mapPt(pt.x, pt.y)
                    let haloR: CGFloat = 10 * scale
                    let haloRect = CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2)
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: 5))
                        layer.fill(
                            Path(ellipseIn: haloRect),
                            with: .color(lineTint.opacity((isDark ? 0.30 : 0.20) * nodeAlpha))
                        )
                    }
                    let coreR: CGFloat = max(2.2, 2.5 * scale)
                    let coreRect = CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2)
                    context.fill(
                        Path(ellipseIn: coreRect),
                        with: .color(lineTint.opacity(0.88 * nodeAlpha))
                    )
                }
            }
        }
    }
}
