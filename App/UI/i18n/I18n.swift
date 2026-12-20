import AurelixShared
import Foundation
import SwiftUI

enum AppLanguagePreference: String, CaseIterable, Identifiable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    var id: String { rawValue }
}

@MainActor
final class I18nStore: ObservableObject {
    @Published var preference: AppLanguagePreference {
        didSet {
            UserDefaults.standard.set(preference.rawValue, forKey: Self.defaultsKey)
        }
    }

    private static let defaultsKey = "aurelix.ui.language"

    init() {
        let raw = UserDefaults.standard.string(forKey: Self.defaultsKey) ?? AppLanguagePreference.system.rawValue
        self.preference = AppLanguagePreference(rawValue: raw) ?? .system
    }

    var isChinese: Bool {
        switch preference {
        case .zhHans:
            return true
        case .en:
            return false
        case .system:
            return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") ?? false
        }
    }

    func text(_ key: I18nKey) -> String {
        isChinese ? I18nCatalog.zhHans(key) : I18nCatalog.en(key)
    }

    func format(_ key: I18nKey, _ args: CVarArg...) -> String {
        String(format: text(key), arguments: args)
    }

    func notice(_ notice: AppNotice) -> String {
        I18nCatalog.notice(notice, isChinese: isChinese)
    }

    var locale: Locale {
        Locale(identifier: isChinese ? "zh_Hans_CN" : "en_US")
    }

    func formatDate(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)
        )
    }

    func formatDateTime(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
        )
    }

    func languageName(_ pref: AppLanguagePreference) -> String {
        switch pref {
        case .system: return text(.languageSystem)
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    func toggleQuickLanguage() {
        preference = isChinese ? .en : .zhHans
    }
}
