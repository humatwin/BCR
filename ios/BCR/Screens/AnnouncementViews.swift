import SafariServices
import SwiftUI

// Annonces « à la une » : navigateur intégré et tournoi ouverts depuis une annonce.
// La publication se fait sur le site d'administration, hors de l'app.

// MARK: Liens des annonces

/// Page web à ouvrir dans le navigateur intégré.
struct WebPage: Identifiable, Hashable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Navigateur intégré (Safari dans l'app) : l'utilisateur reste dans BCR et voit l'adresse.
struct BCRWebView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = UIColor(Brand.action)
        controller.dismissButtonStyle = .close
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

/// Fiche d'un tournoi connu par son seul identifiant : son nom et ses journées sont relus
/// (`bcr_event_status_v1`), puis la fiche habituelle s'affiche.
struct EventLinkView: View {
    let eventID: String
    @State private var event: EventSummary?
    @State private var failure: String?

    var body: some View {
        Group {
            if let event {
                TournamentDetailView(event: event)
            } else {
                ScrollView {
                    Group {
                        if let failure {
                            BCRErrorState(message: failure) { Task { await load() } }
                        } else {
                            BCRLoading()
                        }
                    }
                    .padding(Brand.Space.lg)
                }
                .bcrPushedScreen("event.screen")
            }
        }
        .task { if event == nil { await load() } }
    }

    private func load() async {
        failure = nil
        do {
            let status: EventStatus = try await BCRClient.shared.call("bcr_event_status_v1", ["p_event": .string(eventID)])
            event = EventSummary(id: status.event.id, title: status.event.title,
                                 startsOn: status.days.first?.day, endsOn: status.days.last?.day)
        } catch is CancellationError {
            return
        } catch {
            failure = BCRError.from(error).text
        }
    }
}
