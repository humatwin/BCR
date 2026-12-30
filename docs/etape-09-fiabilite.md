# Étape 9/20 • Fiabilité des résultats officiels et protection contre les abus

La migration 15 est installée sur le projet de staging `tfhofsevbgrdeypryuqk` depuis le 2026-12-15. Production inchangée.

## Décisions du propriétaire (2026-12-15)

- L'ancienne étape 9 (niveaux de vérification des matchs de club et auto-déclarés) est abandonnée : les matchs viennent uniquement de tournamentsoftware.
- Nouvelle étape 9 : fiabilité des matchs officiels et protection contre les abus, avant l'adaptation des cotes (étape 10).
- Seuils d'association retenus : 5 échecs par heure glissante et 20 par 24 heures, avec blocage temporaire.
- La limite de lecture par adresse IP pour les invités ira dans la passerelle lors de l'hébergement (Cloudflare plus tard), pas en base.
- Le droit d'exécution de `public.rls_auto_enable()` est retiré aux rôles clients.

## Ce que fait la migration 15

| Objet | Rôle |
| --- | --- |
| `bcr_app.source_status` / `match_source` / `day_items` | État d'un match déduit de la dernière version observée (`bcr_actif.observations`) et de l'instantané publié (`bcr_stats.seats_v1`). Lecture seule. |
| `bcr_app.day_collection` | État de collecte d'une journée (`bcr_actif.journees`), sans le message d'erreur interne. |
| `bcr_app.claim_failures` | Échecs d'association par compte : fiche visée (si elle existe), cause, heure. Purge par compte au-delà de 30 jours. Jamais le numéro saisi. |
| `bcr_app.account_suspensions` | Historique des suspensions et rétablissements, avec motif et administrateur. |

Aucune ligne de `bcr_actif` ou `bcr_stats` n'est modifiée. Deux tables privées sous RLS, 34 tables `bcr_app` sous RLS au total.

### États d'un match

| `status` | Sens | Affichage conseillé |
| --- | --- | --- |
| `validated` | Publié, la source concorde. | Résultat normal. |
| `correction_pending` | La source a changé après la validation. Tant que les statistiques ne sont pas actualisées, l'ancien résultat reste affiché ; à l'actualisation suivante, `bcr_stats.eligible_v1` retire le match des statistiques et des cotes jusqu'à ce que la collecte l'intègre de nouveau. | « Résultat en cours de correction à la source. » |
| `pending` | Reçu, en attente de validation, d'une identité ou de la prochaine actualisation. | « Résultat reçu, en vérification. » Sans joueurs. |
| `no_result` | Aucun gagnant à la source pour l'instant. Peut être un match à venir ou en cours : **ne jamais afficher « en direct »**. | « Pas encore de résultat. » |
| `special` | Forfait, abandon, annulation ou exempt. | « Statut particulier. » |

Depuis la migration 66, une journée passée ne liste plus les cases d'horaire jamais jouées sous cette forme (« à déterminer », horaire modifié, équipe incomplète). `no_result` ne concerne donc que la journée en cours et les suivantes.

Seuls les matchs `validated` ou `correction_pending` encore publiés ont une fiche (`bcr_match_v1`) avec des joueurs. Les autres n'exposent ni nom ni numéro de la source.

## Lectures publiques (anon et authenticated)

### `bcr_event_status_v1` — vue d'ensemble d'un tournoi

Demande `{"p_event":"<uuid>"}`.

```json
{
  "ok": true, "snapshot": "2026-12-15T18:40:00Z",
  "event": {"id": "…", "title": "ABC 1 - Sherbrooke 2026 - Yonex"},
  "days": [
    {"day": "2025-01-02", "collection": {"state": "ok", "checked_at": "2026-12-15T18:35:00Z"},
     "counts": {"validated": 1, "correction_pending": 1, "pending": 1, "no_result": 1, "special": 1}},
    {"day": "2025-01-05", "collection": {"state": "not_read", "checked_at": null},
     "counts": {"validated": 0, "correction_pending": 0, "pending": 0, "no_result": 0, "special": 0}}
  ]
}
```

- `collection.state` : `ok`, `error` (nouvel essai prévu), `stopped` (cinq échecs, intervention requise), `not_read`. `collection` vaut `null` pour une journée historique sans suivi.
- `checked_at` est la dernière tentative de lecture, réussie si `state` vaut `ok`.
- Refus : `event_unavailable`, `invalid_input`.

### `bcr_event_day_v1` — rencontres d'une journée avec leur état

Demande `{"p_event":"<uuid>","p_day":"2025-01-02","p_status":null,"p_limit":50,"p_offset":0}`. `p_status` filtre sur un des cinq états. Tri par clé de rencontre.

```json
{
  "ok": true, "snapshot": "…", "event": {"id": "…", "title": "…"}, "day": "2025-01-02",
  "collection": {"state": "ok", "checked_at": "…"},
  "items": [
    {"match": "off-ts-…", "status": "validated", "discipline": "DMA", "round": "R16", "slot": "9:00",
     "observed_at": "…", "kind": "doubles", "gender": "men", "age": null},
    {"match": "off-ts-…", "status": "no_result", "discipline": "SDA", "round": "QF", "slot": "10:00",
     "observed_at": "…", "kind": "singles", "gender": "women", "age": null}
  ],
  "next_offset": null
}
```

- `slot` est l'en-tête horaire brut de la source (100 caractères au plus), sans conversion.
- `match` sert de clé à `bcr_match_v1` quand le statut est `validated` ou `correction_pending`.
- Limite 100 par page. Refus : `event_unavailable`, `invalid_input`.

### `bcr_match_v1` — champ ajouté

`source_status` : `validated` ou `correction_pending`. Signature et autres champs inchangés.

## Suivi des corrections (signalements de l'étape 8)

`bcr_my_match_reports_v1` et `bcr_admin_match_reports_v1` ajoutent à chaque dossier :

```json
"source": {"status": "correction_pending", "observed_at": "…", "changed_since_report": true}
```

`changed_since_report` indique qu'une nouvelle version du match a été observée à la source après le signalement. Le signalement ne modifie toujours rien : la correction passe par la collecte.

## Association des fiches : échecs et blocage

`bcr_claim_profile_v1` garde sa signature et ses réponses. Changements :

- Chaque échec après validation du format est tracé : `no_match` (numéro inconnu ou nom différent), `held` (fiche détenue par un autre compte, avec nom et numéro exacts), `closed` (fiche dissociée), `name_conflict` (nom contredit par le classement ABC ou la collecte), `own_limit` (le compte ou son courriel détient déjà une fiche). L'utilisateur reçoit toujours `unavailable`, sans la cause.
- Au 5e échec dans l'heure ou au 20e en 24 heures, le compte est bloqué, **même avec les bons renseignements** :

```json
{"ok": false, "code": "claim_locked", "retry_after": "2026-12-15T19:42:10Z",
 "message": {"fr": "Trop de tentatives d'association. Réessaie plus tard ou demande un examen de ta fiche.", "en": "…"}}
```

- La demande d'examen manuel (`bcr_request_profile_v1`) reste disponible pendant le blocage.
- La limite existante de 20 appels par minute s'applique toujours.

### `bcr_admin_claim_alerts_v1` (administrateur)

Demande `{"p_days":7,"p_limit":25,"p_offset":0}` (1 à 30 jours).

```json
{
  "ok": true, "since": "…",
  "profiles": [{"id_bcr": "BCR-…", "name": "Same Name", "accounts": 2, "failures": 3, "held_attempts": true,
    "last_attempt": "…", "reasons": ["held", "no_match"], "holder": "<uuid du titulaire>"}],
  "locked_accounts": [{"user_id": "…", "locked_until": "…", "failures_24h": 20}]
}
```

Une fiche apparaît si au moins deux comptes l'ont visée, ou si quelqu'un a donné le bon nom et le bon numéro d'une fiche déjà détenue (`held_attempts`) : soit une usurpation en cours, soit le vrai titulaire qui conteste. Traiter avec `bcr_admin_profile_cases_v1` et, au besoin, une suspension.

## Suspension d'un compte (administrateur)

| RPC | Demande | Effet |
| --- | --- | --- |
| `bcr_admin_account_suspend_v1` | `{"p_user":"<uuid>","p_action":"suspend","p_note":"Usurpation signalée"}` | Pose `account_settings.blocked_at`. Motif obligatoire pour suspendre. Répéter ne crée pas de doublon. `restore` rétablit. |
| `bcr_admin_account_suspensions_v1` | `{"p_user":null,"p_limit":25,"p_offset":0}` | Historique, avec `currently_suspended`. |

- Refus `account_unavailable` : compte inconnu, soi-même ou un administrateur.
- Effet immédiat : toutes les fonctions à session (`session_user_id`) répondent `session_required` ou `role_denied`. Le compte ne peut plus signaler, déposer, associer ni modifier.
- Le contenu public déjà publié reste en place : utiliser la suspension de photo (`bcr_admin_media_v1`) ou de fiche si nécessaire.

### `bcr_account_suspension_v1` (compte connecté, même suspendu)

Réponse `{"ok":true,"suspended":true,"since":"…"}`. La note interne n'est jamais renvoyée. À appeler quand une autre fonction répond `session_required` alors que la session Auth est valide, pour afficher « Ton compte est suspendu. »

## `public.rls_auto_enable()`

Déclencheur d'événement Supabase (`ensure_rls`) hors dépôt, qui active la RLS sur les nouvelles tables de `public`. Il était exécutable par `anon`, mais un appel direct échoue toujours (fonction de déclencheur). Le droit d'exécution est retiré à `public`, `anon` et `authenticated`. Vérifié : le déclencheur fonctionne encore et active la RLS sur une table créée par le propriétaire. Il n'est plus signalé par l'outil de sécurité Supabase. Le retrait de 15 ne rend pas ce droit.

## Tests

- Suite `db/tests/15_reliability.sql` (63 contrôles) réussie sur staging puis annulée : états, fraîcheur, masquage des noms et numéros, pagination, correction avant et après actualisation des statistiques, suivi des signalements, blocages horaire et quotidien, purge, alertes, suspension et rétablissement, droits, RLS, déclencheur.
- Régressions sur l'état installé, annulées : suite 10 complète (avec un contrôle des causes d'échec en plus) et parcours principal de la suite 14 (règle, fiche de match, signalements, décisions, classement manuel).
- Seconde installation refusée, retrait refusé avec données, retrait à vide vérifié (34 → 32 tables, contrats de 10 et 14 et droits restaurés) puis annulé.
- Après coup : zéro compte, fiche, observation, échec, suspension ou objet Storage, aucun cron.

## Limites

- Installation sur staging en trois temps : `bcr_reliability_v1`, puis deux correctifs (`bcr_reliability_v1_alerts_fix` pour une variable ambiguë, `bcr_reliability_v1_held_fix` pour distinguer `own_limit` de `held`). Le fichier de migration contient la version finale.
- Pas de suivi des matchs qui disparaissent de la page source : un match retiré à la source reste validé.
- Un changement de joueurs à la source crée une nouvelle clé de match ; l'ancien résultat n'est pas retiré automatiquement (signalement `wrong_players` puis traitement manuel).
- Les échecs sont comptés par compte. Un attaquant avec beaucoup de comptes confirmés reste visible dans les alertes mais n'est pas bloqué globalement. La limite par adresse IP viendra de la passerelle.
- Aucun test HTTP réel, aucune mesure de volume sur une vraie journée de collecte.
