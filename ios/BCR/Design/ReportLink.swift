import SwiftUI

/// Signalement par courriel d'une fiche ou d'une photo. Apple l'exige pour une app qui affiche du
/// contenu fourni par ses utilisateurs (règle 1.2). La référence suffit pour retrouver l'élément.
enum BCRReport {
    static let email = "bcrinfos@gmail.com"
    /// Page d'assistance, ouverte si l'iPhone n'a aucune app de courriel.
    static let support = URL(string: "https://bcrapp.ca/support")!

    static func mail(subject: String, reference: String? = nil) -> URL? {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = email
        parts.queryItems = [URLQueryItem(name: "subject", value: subject)]
        if let reference {
            parts.queryItems?.append(URLQueryItem(name: "body", value: "\n\n\(reference)"))
        }
        return parts.url
    }
}

/// Bouton discret « Signaler » : prépare un courriel, que la personne relit et envoie elle-même.
struct BCRReportButton: View {
    enum Subject {
        case player(String)
        case photo(UUID)
        case contact
    }

    let subject: Subject
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button(action: report) { Label(title, systemImage: icon) }
    }

    private var title: LocalizedStringKey {
        switch subject {
        case .player: "report.player"
        case .photo: "report.photo"
        case .contact: "report.contact"
        }
    }

    private var icon: String {
        if case .contact = subject { "envelope" } else { "flag" }
    }

    private func report() {
        let url: URL? = switch subject {
        case .player(let id):
            BCRReport.mail(subject: AppLanguage.string("report.player.subject"), reference: "BCR: \(id)")
        case .photo(let id):
            BCRReport.mail(subject: AppLanguage.string("report.photo.subject"),
                           reference: "BCR photo: \(id.uuidString.lowercased())")
        case .contact:
            BCRReport.mail(subject: "BCR")
        }
        guard let url else { return openURL(BCRReport.support) }
        openURL(url) { accepted in
            if !accepted { openURL(BCRReport.support) }
        }
    }
}
