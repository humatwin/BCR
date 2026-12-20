import SwiftUI

// « J'y participe » sur la fiche du tournoi et rangée « Mes tournois » en haut de l'accueil
// (migration 46). Comptes connectés seulement.

/// Bouton de la fiche d'un tournoi à venir ou en cours. Lit d'abord l'état (`bcr_event_plan_v1`),
/// puis bascule avec `bcr_event_plan_set_v1`. Caché pour un invité, un tournoi terminé, un compte
/// sans parcours terminé ou sans réponse.
struct EventPlanButton: View {
    let event: EventSummary
    @ObservedObject private var account = AccountStore.shared
    @State private var going: Bool?
    @State private var busy = false
    @State private var error: String?

    private var eventID: String? { EventPlanRules.eventParam(event.id) }

    var body: some View {
        Group {
            if account.signedIn, eventID != nil, EventPlanRules.canPlan(event) {
                VStack(alignment: .leading, spacing: Brand.Space.xs) {
                    if let going {
                        Button { Task { await toggle(to: !going) } } label: {
                            HStack(spacing: Brand.Space.sm) {
                                if busy {
                                    ProgressView().tint(Brand.white)
                                } else {
                                    Image(systemName: going ? "checkmark.circle.fill" : "plus.circle")
                                        .accessibilityHidden(true)
                                }
                                Text(going ? "plan.going" : "plan.join")
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(BCRButtonStyle(going ? .secondary : .important))
                        .disabled(busy)
                        .accessibilityAddTraits(going ? .isSelected : [])
                        .accessibilityHint(Text(going ? "plan.going.hint" : "plan.join.hint"))
                        if going {
                            Text("plan.going.note")
                                .font(Brand.TypeStyle.caption)
                                .foregroundStyle(Brand.soft)
                        }
                    }
                    if let error {
                        Text(verbatim: error)
                            .font(Brand.TypeStyle.caption)
                            .foregroundStyle(Brand.action)
                    }
                }
                .task(id: eventID) { await load() }
            }
        }
    }

    private func load() async {
        guard let eventID else { return }
        do {
            going = try await EventPlanAPI.state(eventID).going
        } catch {
            // Bouton caché : invité, parcours non terminé, tournoi inconnu ou sans réseau.
            going = nil
        }
    }

    private func toggle(to value: Bool) async {
        guard let eventID, !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            going = try await EventPlanAPI.set(eventID, going: value).going
            BCRHaptics.selection()
            await HomeEventsStore.shared.refresh()
        } catch is CancellationError {
            return
        } catch {
            self.error = BCRError.from(error).text
        }
    }
}

/// Rangée « Mes tournois » : un rappel par tournoi jusqu'à sa fin, dans l'ordre des dates. Rien sans
/// tournoi enregistré.
struct MyEventsRow: View {
    let items: [HomeEvent]

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Brand.Space.md) {
                BCRSectionHeader(title: "home.myevents")
                ScrollView(.horizontal) {
                    HStack(spacing: Brand.Space.md) {
                        ForEach(items) { item in
                            NavigationLink(value: Route.event(item.summary)) {
                                MyEventCard(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Brand.Space.lg)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -Brand.Space.lg)
            }
        }
    }
}

private struct MyEventCard: View {
    let item: HomeEvent

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            HStack(spacing: Brand.Space.xs) {
                Image(systemName: item.isPlaying ? "figure.badminton" : "calendar.badge.checkmark")
                    .accessibilityHidden(true)
                if let label = item.label?.text(), !label.isEmpty {
                    Text(verbatim: label)
                }
            }
            .font(Brand.TypeStyle.eyebrow)
            .textCase(.uppercase)
            .foregroundStyle(item.isPlaying || item.daysUntil == 0 ? Brand.white : Brand.soft)
            Text(verbatim: item.title)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Text(verbatim: [BCRFormat.range(item.startsOn, item.endsOn), item.city]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Brand.TypeStyle.caption)
                .foregroundStyle(Brand.soft)
                .lineLimit(1)
        }
        .foregroundStyle(Brand.white)
        .padding(Brand.Space.lg)
        .frame(width: 230, height: 128, alignment: .leading)
        .background(item.isPlaying || item.daysUntil == 0 ? AnyShapeStyle(Brand.heroGradient) : AnyShapeStyle(Brand.raised),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Brand.hairline))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isLink)
    }
}
