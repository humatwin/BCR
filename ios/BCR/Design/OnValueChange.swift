import SwiftUI

extension View {
    /// Réagit au changement d'une valeur, sur iOS 16 comme sur iOS 17 et plus.
    ///
    /// L'app vise iOS 16 : la forme `onChange(of:) { ancienne, nouvelle in }` n'existe qu'à partir
    /// d'iOS 17, et l'ancienne forme y est dépréciée (avertissement jaune dans Xcode). Ce relais
    /// choisit la bonne selon le système, et l'action reçoit toujours la nouvelle valeur.
    @ViewBuilder
    func onValueChange<Value: Equatable>(of value: Value, perform action: @escaping (Value) -> Void) -> some View {
        if #available(iOS 17.0, *) {
            onChange(of: value) { _, newValue in action(newValue) }
        } else {
            onChange(of: value, perform: action)
        }
    }
}
