import AppKit
import SwiftUI

/// Centralized Vantage design system tokens & reusable SwiftUI primitives
/// aligned with Aurelix Web (`apps/web/src/styles/portal/tokens.css`).
enum AurelixTheme {
    // MARK: - Adaptive Palette (Dark-first Vantage + legible Light Mode)

    static let canvas = Color.adaptive(darkHex: 0x050506, lightHex: 0xF5F6F8)
    static let paper = Color.adaptive(darkHex: 0x000000, lightHex: 0xFFFFFF)
    static let surface = Color.adaptive(darkHex: 0x0A0A0A, lightHex: 0xFFFFFF)
    static let surfaceElevated = Color.adaptive(darkHex: 0x141518, lightHex: 0xF0F2F5)
    static let surfaceControl = Color.adaptive(darkHex: 0x161616, lightHex: 0xEAECEF)

    static let rule = Color.adaptive(darkHex: 0x262626, lightHex: 0xE2E4E9)
    static let ruleStrong = Color.adaptive(darkHex: 0x32353E, lightHex: 0xCBD0DA)
    static let buttonBorder = Color.adaptive(darkHex: 0x3A3A3A, lightHex: 0xC6CBD4)

    static let ink = Color.adaptive(darkHex: 0xEDEDED, lightHex: 0x111318)
    static let inkSecondary = Color.adaptive(darkHex: 0xBDBDBD, lightHex: 0x4B5260)
    static let inkMuted = Color.adaptive(darkHex: 0x9B9B9B, lightHex: 0x6E7686)

    // Chromatic Lime Brand Accent
    static let accent = Color(hex: 0xC2EF74)
    static let accentHover = Color(hex: 0xD1F59A)
    static let accentGlow = Color(hex: 0xD0F39B)
    static let accentInk = Color(hex: 0x1C3012)

    // Semantic Status Colors
    static let success = Color.adaptive(darkHex: 0x2BD99C, lightHex: 0x0F9D6E)
    static let successBg = Color.adaptive(darkHex: 0x001C12, lightHex: 0xE6F7F1)

    static let warning = Color.adaptive(darkHex: 0xEFC35B, lightHex: 0xB87D0B)
    static let warningBg = Color.adaptive(darkHex: 0x2B2005, lightHex: 0xFDF4E1)

    static let danger = Color.adaptive(darkHex: 0xFF858D, lightHex: 0xD63646)
    static let dangerBg = Color.adaptive(darkHex: 0x2D0C10, lightHex: 0xFDECEF)

    static let info = Color.adaptive(darkHex: 0x64B5FF, lightHex: 0x1A73E8)
    static let infoBg = Color.adaptive(darkHex: 0x001B33, lightHex: 0xE8F2FE)

    // Radii
    static let panelRadius: CGFloat = 12
    static let cardRadius: CGFloat = 10
    static let inputRadius: CGFloat = 8
}

// MARK: - Color Hex Helpers

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    static func adaptive(darkHex: UInt32, lightHex: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? darkHex : lightHex
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        })
    }
}

// MARK: - Vantage Panel & Input Modifiers

struct VantagePanelModifier: ViewModifier {
    var cornerRadius: CGFloat = AurelixTheme.panelRadius
    var padding: CGFloat = 18
    var background: Color = AurelixTheme.surface
    var borderColor: Color = AurelixTheme.rule

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(background, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 1)
            )
    }
}

extension View {
    func vantagePanel(
        cornerRadius: CGFloat = AurelixTheme.panelRadius,
        padding: CGFloat = 18,
        background: Color = AurelixTheme.surface,
        borderColor: Color = AurelixTheme.rule
    ) -> some View {
        modifier(
            VantagePanelModifier(
                cornerRadius: cornerRadius,
                padding: padding,
                background: background,
                borderColor: borderColor
            )
        )
    }
}

// MARK: - Vantage Button Styles (Pill Primary, Hairline Secondary, Semantic Danger)

struct VantagePrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(AurelixTheme.accentInk)
            .padding(.horizontal, compact ? 12 : 16)
            .frame(height: compact ? 28 : 35)
            .background(
                configuration.isPressed ? AurelixTheme.accentHover : AurelixTheme.accent,
                in: Capsule()
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.92 : 1.0) : 0.42)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct VantageSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .medium))
            .foregroundStyle(AurelixTheme.ink)
            .padding(.horizontal, compact ? 11 : 14)
            .frame(height: compact ? 28 : 34)
            .background(
                configuration.isPressed ? AurelixTheme.surfaceElevated : AurelixTheme.surfaceControl,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(AurelixTheme.buttonBorder, lineWidth: 1)
            )
            .opacity(isEnabled ? 1.0 : 0.42)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct VantageDangerButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(AurelixTheme.danger)
            .padding(.horizontal, compact ? 11 : 16)
            .frame(height: compact ? 28 : 35)
            .background(AurelixTheme.dangerBg, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(AurelixTheme.danger.opacity(0.45), lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1.0) : 0.42)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

// MARK: - Reusable Vantage Components

struct VantageStatusPill: View {
    let text: String
    let foreground: Color
    let background: Color
    var dotColor: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(foreground)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(background, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(foreground.opacity(0.22), lineWidth: 1)
        )
    }
}

struct VantageSearchField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(AurelixTheme.inkMuted)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(AurelixTheme.ink)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(AurelixTheme.inkMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(AurelixTheme.surfaceControl, in: RoundedRectangle(cornerRadius: AurelixTheme.inputRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.inputRadius, style: .continuous)
                .strokeBorder(AurelixTheme.ruleStrong, lineWidth: 1)
        )
    }
}

struct VantageTextField: View {
    let placeholder: String
    @Binding var text: String
    var isSecure: Bool = false

    var body: some View {
        Group {
            if isSecure {
                SecureField(placeholder, text: $text)
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .textFieldStyle(.plain)
        .font(.system(size: 13))
        .foregroundStyle(AurelixTheme.ink)
        .padding(.horizontal, 11)
        .frame(height: 34)
        .background(AurelixTheme.surfaceControl, in: RoundedRectangle(cornerRadius: AurelixTheme.inputRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.inputRadius, style: .continuous)
                .strokeBorder(AurelixTheme.ruleStrong, lineWidth: 1)
        )
    }
}

struct VantageBannerNotice: View {
    let icon: String
    let foreground: Color
    let background: Color
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(foreground)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(AurelixTheme.ink)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(background, in: RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AurelixTheme.cardRadius, style: .continuous)
                .strokeBorder(foreground.opacity(0.28), lineWidth: 1)
        )
    }
}

enum VantageAppearancePreference: String, CaseIterable, Identifiable {
    case dark = "dark"
    case system = "system"
    case light = "light"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dark: return "Vantage Dark"
        case .system: return "System"
        case .light: return "Light"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .system: return nil
        case .light: return .light
        }
    }
}
