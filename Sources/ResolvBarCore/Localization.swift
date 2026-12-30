import Foundation

/// Lightweight zero-dependency localization helper: defaults to English and switches
/// automatically to French when macOS's preferred language is French.
public enum L10n {
    public static var isFrench: Bool {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("fr") == true
    }

    public static func tr(_ en: String, fr: String) -> String {
        isFrench ? fr : en
    }
}
