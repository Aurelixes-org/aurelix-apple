import AppKit
import AppState
import AurelixShared
import SwiftUI

enum LogLevelFilter: String, CaseIterable, Identifiable {
    case all
    case error
    case warning
    case info
    case debug
    case kernel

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
                                Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                    .font(.system(size: 11, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(AurelixTheme.inkMuted)
                                    .frame(width: 64, alignment: .leading)

                                Text(entry.type.uppercased())
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .frame(width: 58, alignment: .leading)
                                    .foregroundStyle(color(for: entry.type))

                                Text(entry.payload)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(AurelixTheme.inkSecondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ForEach(LogLevelFilter.allCases) { level in
                    let selected = selectedLevel == level
                    Button {
                        selectedLevel = level
                    } label: {
                        Text(i18n.text(level.titleKey))
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? AurelixTheme.accentInk : AurelixTheme.inkSecondary)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(selected ? AurelixTheme.accent : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(AurelixTheme.surfaceControl, in: Capsule())
            .overlay(Capsule().strokeBorder(AurelixTheme.rule, lineWidth: 1))

            VantageSearchField(placeholder: i18n.text(.logsSearchPlaceholder), text: $searchText)
                .frame(maxWidth: 210)

            Spacer()

            Button {
                logStore.isPaused.toggle()
            } label: {
                Label(
                    logStore.isPaused ? i18n.text(.resume) : i18n.text(.pause),
                    systemImage: logStore.isPaused ? "play.fill" : "pause.fill"
                )
            }
            .buttonStyle(VantageSecondaryButtonStyle(compact: true))

            Button {
                copyVisibleLogs()
            } label: {
                Label(i18n.text(.copy), systemImage: "doc.on.doc")
            }
            .buttonStyle(VantageSecondaryButtonStyle(compact: true))
            .disabled(filteredEntries.isEmpty)

            Button {
                logStore.clear()
            } label: {
                Label(i18n.text(.clear), systemImage: "trash")
            }
            .buttonStyle(VantageSecondaryButtonStyle(compact: true))
            .disabled(logStore.entries.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AurelixTheme.surface)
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
            "[\(entry.timestamp.formatted(date: .omitted, time: .standard))] [\(entry.type.uppercased())] \(entry.payload)"
        }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func color(for level: String) -> Color {
        switch level.lowercased() {
        case "error": return AurelixTheme.danger
        case "warning", "warn": return AurelixTheme.warning
        case "kernel": return AurelixTheme.accent
        case "debug": return AurelixTheme.info
        default: return AurelixTheme.inkMuted
        }
    }
}
