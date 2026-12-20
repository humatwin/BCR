# Mes tournois : rappel sur l'accueil (groupe B)

Migration [46](../db/backend/46_event_plans.sql), [retrait](../db/rollback/46_event_plans.down.sql),
[tests](../db/tests/46_event_plans.sql). Installée sur staging le 2026-12-20 (`bcr_event_plans_v1`).

Choix du propriétaire (2026-12-20) : le joueur appuie « J'y participe » sur la fiche du tournoi. Les inscriptions ne sont
pas collectées. Aucun cron, fournisseur ni coût.

## Comportement

- « J'y participe » sur un tournoi à venir ou en cours. Refusé pour un tournoi terminé ou inconnu. 50 tournois à venir au
  plus par compte ; même débit que les favoris (60 écritures par minute).
- À chaque ouverture de l'app, l'accueil appelle `bcr_home_events_v1` et affiche un rappel par tournoi jusqu'à sa fin
  (dates de Montréal) : « Dans 5 jours », « Demain », « Aujourd'hui », « En cours, jour 2 ».
- Un tournoi en cours où une fiche du compte a un match publié dans les 7 derniers jours s'affiche aussi
  (`source: "playing"`), sans action du joueur.
- Un tournoi terminé disparaît seul de l'accueil.

## Fonctions (sessions seulement)

| Fonction | Rôle |
| --- | --- |
| `bcr_event_plan_set_v1(p_event uuid, p_going boolean default true)` | Ajouter ou retirer ; `{ok, event, going}` |
| `bcr_event_plan_v1(p_event uuid)` | État du bouton : `{ok, event, going}` |
| `bcr_home_events_v1()` | `{ok, today, items:[…fiche de bcr_event_v1 (id, title, starts_on, ends_on, organizer, city, state, links), source: plan/playing, label:{fr,en}, days_until]}`, triés par date |

Erreurs : `event_unavailable`, `event_finished`, `plans_full`, plus `session_required`, `onboarding_required`,
`invalid_input`, `rate_limited`.

## Pour l'app iPhone

Bouton « J'y participe » sur la fiche du tournoi (`bcr_event_plan_v1` puis `bcr_event_plan_set_v1`), et une rangée
« Mes tournois » en haut de l'accueil (`bcr_home_events_v1`), qui ouvre la fiche du tournoi.

## Non vérifié

Plafond de 50 (staging n'a que 4 tournois à venir), retrait sur staging (vérifié sur un PostgreSQL 16 local), écrans de
l'app. Pas de notification la veille du tournoi (à décider).
