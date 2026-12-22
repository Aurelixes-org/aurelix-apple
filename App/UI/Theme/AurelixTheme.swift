import AppKit
import SwiftUI

/// Centralized Vantage design system tokens & reusable SwiftUI primitives
/// aligned with Aurelix Web (`apps/web/src/styles/portal/tokens.css`).
enum AurelixTheme {
    // MARK: - Adaptive Palette (Dark-first Vantage + legible Light Mode)

    static let canvasNSColor = NSColor.adaptive(darkHex: 0x050506, lightHex: 0xF5F6F8)
    static let canvas = Color(nsColor: canvasNSColor)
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
    /// High-contrast accent text/icon color that stays crisp on both dark obsidian and light white surfaces.
    static let accentText = Color.adaptive(darkHex: 0xC2EF74, lightHex: 0x2F590A)

    // Semantic Status Colors
    static let success = Color.adaptive(darkHex: 0x2BD99C, lightHex: 0x0F9D6E)
    static let successBg = Color.adaptive(darkHex: 0x001C12, lightHex: 0xE6F7F1)

    static let warning = Color.adaptive(darkHex: 0xEFC35B, lightHex: 0xB87D0B)
    static let warningBg = Color.adaptive(darkHex: 0x2B2005, lightHex: 0xFDF4E1)

    static let danger = Color.adaptive(darkHex: 0xFF858D, lightHex: 0xD63646)
    static let dangerBg = Color.adaptive(darkHex: 0x2D0C10, lightHex: 0xFDECEF)

    static let info = Color.adaptive(darkHex: 0x64B5FF, lightHex: 0x1A73E8)
    static let infoBg = Color.adaptive(darkHex: 0x001B33, lightHex: 0xE8F2FE)

    // Chart Colors (Adaptive for Dark & Light Modes)
    static let chartDownload = info
    static let chartUpload = accentText
    static let chartGrid = Color.adaptive(darkHex: 0x26282E, lightHex: 0xD8DDE6)
    static let chartCrosshair = Color.adaptive(darkHex: 0x6E7380, lightHex: 0x8A93A2)

    // Radii & Shared Metrics
    static let panelRadius: CGFloat = 12
    static let cardRadius: CGFloat = 10
    static let inputRadius: CGFloat = 8
    static let topBarHeight: CGFloat = 54
}

// MARK: - Color Hex Helpers

extension NSColor {
    static func adaptive(darkHex: UInt32, lightHex: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? darkHex : lightHex
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    static func adaptive(darkHex: UInt32, lightHex: UInt32) -> Color {
        Color(nsColor: NSColor.adaptive(darkHex: darkHex, lightHex: lightHex))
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
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(foreground)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(AurelixTheme.ink)
            Spacer()
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AurelixTheme.inkMuted)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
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

enum VantageSegmentedStyle {
    case accent
    case neutral
}

/// Custom segmented control with crisp fit, optional equal-width segments, and zero clipping in Dark/Light modes.
struct VantageSegmentedControl<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    var style: VantageSegmentedStyle = .accent
    var segmentWidth: CGFloat? = nil
    let label: (Option) -> String

    var body: some View {
        let isNeutral = style == .neutral
        let outerRadius: CGFloat = isNeutral ? 8 : 999
        let innerRadius: CGFloat = isNeutral ? 6 : 999

        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option
                Button {
                    selection = option
                } label: {
                    Text(label(option))
                        .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(selectedForeground(isSelected: isSelected))
                        .lineLimit(1)
                        .fixedSize(horizontal: segmentWidth == nil, vertical: false)
                        .padding(.horizontal, segmentWidth == nil ? 11 : 6)
                        .frame(width: segmentWidth, height: 26)
                        .background(
                            selectedBackground(isSelected: isSelected),
                            in: RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
                                .strokeBorder(
                                    (isNeutral && isSelected) ? AurelixTheme.ruleStrong : Color.clear,
                                    lineWidth: 0.75
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: innerRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            AurelixTheme.surfaceControl,
            in: RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                .strokeBorder(AurelixTheme.rule, lineWidth: 1)
        )
    }

    private func selectedForeground(isSelected: Bool) -> Color {
        guard isSelected else { return AurelixTheme.inkSecondary }
        return style == .accent ? AurelixTheme.accentInk : AurelixTheme.ink
    }

    private func selectedBackground(isSelected: Bool) -> Color {
        guard isSelected else { return Color.clear }
        return style == .accent ? AurelixTheme.accent : AurelixTheme.surface
    }
}

enum VantageAppearancePreference: String, CaseIterable, Identifiable {
    case system = "system"
    case dark = "dark"
    case light = "light"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dark: return "Vantage Dark"
        case .system: return "System"
        case .light: return "Light"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .dark: return NSAppearance(named: .darkAqua)
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        }
    }
}

/// Synchronizes NSApp + NSWindow appearance and configures a seamless transparent titlebar
/// whose background always matches `AurelixTheme.canvas` in Dark, Light, and Follow System modes.
struct WindowAppearanceBridge: NSViewRepresentable {
    let preference: VantageAppearancePreference

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            apply(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            apply(to: nsView.window)
        }
    }

    private func apply(to window: NSWindow?) {
        let targetAppearance = preference.nsAppearance
        NSApp.appearance = targetAppearance
        for win in NSApp.windows {
            win.appearance = targetAppearance
        }
        guard let window else { return }
        window.appearance = targetAppearance
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = AurelixTheme.canvasNSColor
    }
}
