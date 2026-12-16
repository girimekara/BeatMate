import Foundation

/// In-app display language. The original app is English-only even
/// though it has 500 Japanese ratings; BeatMate ships English and
/// Japanese in one app and lets the user switch notation in-app.
/// (Same pattern as AnatomyMate.)
enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case japanese = "ja"

    var id: String { rawValue }

    var locale: Locale { Locale(identifier: rawValue) }

    /// Name shown in the picker, always in its own language so it is
    /// findable whichever language is currently active.
    var displayName: String {
        self == .japanese ? "日本語" : "English"
    }

    /// First-launch default: Japanese devices start in Japanese,
    /// everything else in English.
    static var deviceDefault: AppLanguage {
        Locale.current.language.languageCode?.identifier == "ja"
            ? .japanese : .english
    }

    static let defaultsKey = "beatmate.language"

    /// Persisted selection, for code that runs outside the view tree
    /// (e.g. StoreManager messages).
    static var stored: AppLanguage {
        if let raw = UserDefaults.standard.string(forKey: defaultsKey),
           let language = AppLanguage(rawValue: raw) {
            return language
        }
        return deviceDefault
    }

    /// Localize a code-side string in this language. View literals
    /// (Text/Label/Section) follow the environment locale instead;
    /// String(localized:) does not, so it needs the locale passed.
    func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, locale: locale)
    }
}

/// Observable holder for the selected language. Changing it re-renders
/// the whole interface live (ContentView applies the locale and a new
/// view identity) and persists across launches.
@MainActor
final class LanguageSettings: ObservableObject {
    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue,
                                      forKey: AppLanguage.defaultsKey)
        }
    }

    init() {
        language = AppLanguage.stored
    }
}
