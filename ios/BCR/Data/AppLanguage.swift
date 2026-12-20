import Foundation

/// La langue de l’interface se conserve sur l’appareil, même après une déconnexion.
enum AppLanguage: String, CaseIterable, Sendable {
    case french = "fr"
    case english = "en"
    case mandarin = "zh-Hans"

    static let key = "bcr.language"

    static var current: Self {
        if let value = UserDefaults.standard.string(forKey: key), let saved = Self(rawValue: value) {
            return saved
        }
        return Self(rawValue: Bundle.main.preferredLocalizations.first ?? "") ?? .french
    }

    var name: String {
        switch self {
        case .french: "Français"
        case .english: "English"
        case .mandarin: "普通话（简体中文）"
        }
    }

    var locale: Locale { Locale(identifier: rawValue) }

    /// Le contrat d’inscription et les annonces acceptent uniquement fr et en.
    var serverCode: String { self == .french ? "fr" : "en" }

    var bundle: Bundle {
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "lproj"),
              let bundle = Bundle(url: url) else { return .main }
        return bundle
    }

    /// Les chaînes construites en dehors de SwiftUI ne lisent pas son environnement.
    static func string(_ key: String.LocalizationValue) -> String {
        let language = current
        return String(localized: key, bundle: language.bundle, locale: language.locale)
    }
}
