import AppKit
import AppState
import AurelixShared
import MihomoCore
import SwiftUI

private enum LogLevelFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case error = "Error"
    case warning = "Warning"
    case info = "Info"
    case debug = "Debug"
    case kernel = "Kernel"

    var id: String { rawValue }

    var titleKey: I18nKey {
        switch self {
        case .all: return .logsFilterAll
        case .error: return .logsFilterError
        case .warning: return .logsFilterWarning
        case .info: return .logsFilterInfo
        case .debug: return .logsFilterDebug
        case .kernel: return .logsFilterKernel
        }
    }

    func matches(_ entryType: String) -> Bool {
        switch self {
        case .all:
            return true
        case .error:
            return entryType.lowercased() == "error"
        case .warning:
            let lower = entryType.lowercased()
            return lower == "warning" || lower == "warn"
        case .info:
            return entryType.lowercased() == "info"
        case .debug:
            return entryType.lowercased() == "debug"
        case .kernel:
            return entryType.lowercased() == "kernel"
        }
    }
}

struct LogsView: View {
    @ObservedObject var logStore: LogStore
    @EnvironmentObject private var i18n: I18nStore

    @State private var selectedLevel: LogLevelFilter = .all
    @State private var searchText = ""
    @State private var copiedFeedback = false

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Rectangle().fill(AurelixTheme.rule).frame(height: 1)

            if filteredEntries.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "doc.plaintext")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(AurelixTheme.inkMuted)
                    Text(logStore.entries.isEmpty ? i18n.text(.logsEmptyTitle) : i18n.text(.logsEmptySearchTitle))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(AurelixTheme.ink)
                    Text(logStore.entries.isEmpty ? i18n.text(.logsEmptySubtitle) : i18n.text(.logsEmptySearchSubtitle))
                        .font(.system(size: 12.5))
                        .foregroundStyle(AurelixTheme.inkMuted)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredEntries) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(Self.timestampFormatter.string(from: entry.timestamp))
                                    .font(.system(size: 11, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(AurelixTheme.inkMuted)
                                    .lineLimit(1)
                                    .frame(width: 58, alignment: .leading)

                                Text(entry.type.uppercased())
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .lineLimit(1)
                                    .frame(width: 54, alignment: .leading)
                                    .foregroundStyle(color(for: entry.type))

                                Text(entry.payload)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(AurelixTheme.inkSecondary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            VantageSegmentedControl(
                options: LogLevelFilter.allCases,
                selection: $selectedLevel,
                style: .neutral
            ) { level in
                i18n.text(level.titleKey)
            }
            .fixedSize()

            VantageSearchField(placeholder: i18n.text(.logsSearchPlaceholder), text: $searchText)
                .frame(minWidth: 110, maxWidth: .infinity)

            HStack(spacing: 6) {
                logToolbarIconButton(
                    systemImage: logStore.isPaused ? "play.fill" : "pause.fill",
                    help: logStore.isPaused ? i18n.text(.resume) : i18n.text(.pause),
                    isActive: logStore.isPaused
                ) {
                    logStore.isPaused.toggle()
                }

                logToolbarIconButton(
                    systemImage: copiedFeedback ? "checkmark" : "doc.on.doc",
                    help: copiedFeedback ? i18n.text(.copied) : i18n.text(.copy),
                    isActive: copiedFeedback,
                    disabled: filteredEntries.isEmpty
                ) {
                    copyVisibleLogs()
                }

                logToolbarIconButton(
                    systemImage: "trash",
                    help: i18n.text(.clear),
                    disabled: logStore.entries.isEmpty
                ) {
                    logStore.clear()
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .frame(height: AurelixTheme.topBarHeight)
        .background(AurelixTheme.canvas.ignoresSafeArea(edges: .top))
    }

    private func logToolbarIconButton(
        systemImage: String,
        help: String,
        isActive: Bool = false,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isActive ? AurelixTheme.accentText : AurelixTheme.ink)
                .frame(width: 28, height: 28)
                .background(
                    isActive ? AurelixTheme.accent.opacity(0.16) : AurelixTheme.surfaceControl,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isActive ? AurelixTheme.accentText.opacity(0.35) : AurelixTheme.rule, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.42 : 1.0)
        .help(help)
    }

    private var filteredEntries: [MihomoLogEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return logStore.entries.reversed().filter { entry in
            guard selectedLevel.matches(entry.type) else { return false }
            guard !query.isEmpty else { return true }
            return entry.payload.localizedCaseInsensitiveContains(query)
                || entry.type.localizedCaseInsensitiveContains(query)
        }
    }

    private func copyVisibleLogs() {
        let text = filteredEntries.reversed().map { entry in
            "[\(Self.timestampFormatter.string(from: entry.timestamp))] [\(entry.type.uppercased())] \(entry.payload)"
        }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)

        copiedFeedback = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copiedFeedback = false
        }
    }

    private func color(for level: String) -> Color {
        switch level.lowercased() {
        case "error": return AurelixTheme.danger
        case "warning", "warn": return AurelixTheme.warning
        case "kernel": return AurelixTheme.accentText
        case "debug": return AurelixTheme.info
        default: return AurelixTheme.inkMuted
        }
    }
}
