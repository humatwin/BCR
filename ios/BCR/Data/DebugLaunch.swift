import Foundation

/// Réglages de capture du développement (`-BCRPlayer <id>`, `-BCRTab rankings`…).
///
/// Ils sont lus uniquement dans les arguments du lancement en cours, jamais dans les préférences
/// enregistrées de l'app : un `defaults write` oublié dans le simulateur, ou une valeur restée
/// d'une séance de captures, ne peut donc pas détourner un lancement normal. En Release, rien n'est lu.
/// (Bug du 2026-12-16 : lancée avec `-BCRPlayer`, l'app remplaçait l'accueil par un écran « BCR ».)
enum DebugLaunch {
    /// Valeur de `-<key> <valeur>` dans les arguments de ce lancement, nil si absente ou vide.
    static func value(_ key: String) -> String? {
        #if DEBUG
        return value(key, in: ProcessInfo.processInfo.arguments)
        #else
        return nil
        #endif
    }

    /// Entier de `-<key> <n>`, 0 si absent ou illisible.
    static func integer(_ key: String) -> Int {
        value(key).flatMap { Int($0) } ?? 0
    }

    /// Lecture pure des arguments, testée à part. Seule la première occurrence compte ; une clé
    /// suivie d'un autre drapeau (`-BCRPlayer -BCRTab me`) n'a pas de valeur.
    static func value(_ key: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "-" + key), index + 1 < arguments.count else { return nil }
        let raw = arguments[index + 1].trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty, !raw.hasPrefix("-") else { return nil }
        return raw
    }
}
