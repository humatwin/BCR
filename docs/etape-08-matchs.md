# Étape 8/20 • Matchs officiels

La migration 14 est installée sur le projet de staging `tfhofsevbgrdeypryuqk` depuis le 2026-12-15 (`bcr_official_matches_v1`). Production inchangée.

## Décisions du propriétaire (2026-12-15)

- Les matchs proviennent **uniquement de tournamentsoftware**. Aucun joueur ne saisit ni ne déclare de score. Le plan initial « enregistrement puis confirmation par les parties » est abandonné.
- Les matchs amateurs n'existeront que par un **live filmé dans l'app** par un abonné, avec un pointage automatique simple par IA (noms des joueurs, courte description). Ils seront diffusés dans une **section amateur séparée**, dès le lancement, dans une étape ultérieure. Ils ne comptent dans **aucune cote**. L'abonnement est le même que le Premium et que la future analyse des matchs. Le fournisseur vidéo (Cloudflare Stream envisagé) sera choisi plus tard, aucun coût engagé.
- La « confirmation par les parties » devient un **signalement d'erreur** par le titulaire d'une fiche, examiné par l'administrateur.
- Les matchs, les rencontres d'un tournoi et la recherche de tournois sont **ouverts aux invités**, comme les fiches. Les statistiques détaillées et l'historique des cotes restent réservés aux sessions.

## Ce que fait la migration 14

| Objet | Rôle |
| --- | --- |
| `bcr_app.discipline_labels` | Classement manuel d'un libellé source par l'administrateur. Prime sur la règle. |
| `bcr_app.discipline_rule(label)` | Règle prudente : codes québécois (SM/SH, SD, DM/DH = double **messieurs**, DD, MX/DX), anglais (MS/WS/BS/GS, MD/WD/BD/GD, XD) et mots complets (simple, double, mixte, singles…). Extrait aussi le genre et l'âge (U15, O35, « moins de 15 ans »). Inconnu → à classer. |
| `bcr_app.discipline_v1(label, per_side)` | Classement effectif. Si le nombre de joueurs par côté contredit le type (simple à 4 joueurs, double à 2), le match reste **à classer**. Aucune devinette. |
| `bcr_app.match_reports` | Signalements : motif, note facultative, état `open`, `withdrawn`, `confirmed`, `rejected`, décision tracée. Un seul dossier ouvert par match et par fiche. |

Le libellé brut reste toujours renvoyé dans `discipline`. Aucune ligne de `bcr_actif` ou `bcr_stats` n'est modifiée. Les statistiques et le Glicko-2 sont inchangés : la séparation du mixte dans la cote relève de l'étape 10.

## Transport

`POST /rest/v1/rpc/<nom>` avec `apikey` publiable. `Authorization: Bearer <JWT>` pour les signalements et l'administration. Vérifier `ok`. Les erreurs portent `code` et `message.fr` / `message.en`.

## Lectures publiques (anon et authenticated)

### `bcr_match_v1` — fiche d'un match validé

Demande `{"p_event":"<uuid tournoi>","p_day":"2025-01-03","p_match":"off-ts-2"}` (la clé `match` vient de `bcr_event_matches_v1`, `bcr_matches_v1` → `match_key` ou de la chronologie → `match`).

```json
{
  "ok": true, "snapshot": "2026-12-15T18:40:00Z",
  "event": {"id": "…", "title": "ABC 1 - Sherbrooke 2026 - Yonex"},
  "day": "2025-01-03", "match": "off-ts-2",
  "discipline": "DMA", "kind": "doubles", "gender": "men", "age": null, "classified_by": "rule",
  "round": null, "source": "collecte", "winner": "B",
  "games": [[18,21],[21,15],[19,21]],
  "sides": {
    "A": [{"id_bcr":"BCR-…","name":"Joueur 3"},{"id_bcr":"BCR-…","name":"Same Name"}],
    "B": [{"id_bcr":"BCR-…","name":"Same Name"},{"id_bcr":null,"name":null,"hidden":true}]
  }
}
```

- `kind` vaut `singles`, `doubles`, `mixed` ou `null` (à classer). `gender` vaut `men`, `women`, `mixed` ou `null`. `age` vaut par exemple `U17`, `O35` ou `null`.
- Les manches sont dans l'ordre A puis B, comme la source. `round` n'est connu que pour l'historique.
- Une fiche suspendue par l'exploitation apparaît `hidden`, sans nom ni identifiant.
- Refus : `match_unavailable` (absent ou non validé), `invalid_input`.

### Contrats existants enrichis (champs ajoutés, signatures inchangées)

- `bcr_matches_v1` : chaque élément reçoit `kind`, `gender`, `age`, `classified_by`. Désormais ouvert aux invités.
- `bcr_event_matches_v1` : chaque rencontre reçoit les mêmes champs. Ouvert aux invités.
- `bcr_find_events_v1` : ouvert aux invités, réponse inchangée.
- `bcr_profile_timeline_v1` : chaque ligne `match` reçoit `match` (la clé de rencontre), `kind`, `gender`, `age`.

Prévoir une limite de lecture par adresse IP à la passerelle avant ouverture publique.

## Signalements (titulaire d'une fiche, rôle athlète)

| RPC | Demande | Réponse |
| --- | --- | --- |
| `bcr_match_report_v1` | `{"p_event":"…","p_day":"2025-01-02","p_match":"off-ts-1","p_player":"BCR-…","p_reason":"wrong_score","p_note":"La 2e manche était 21-19."}` | `{"ok":true,"report_id":"…","status":"open"}` |
| `bcr_match_report_withdraw_v1` | `{"p_report":"…"}` | `{"ok":true,"report_id":"…","status":"withdrawn"}` |
| `bcr_my_match_reports_v1` | `{"p_limit":20,"p_offset":0}` | `{"ok":true,"items":[{"report_id":"…","event":"…","day":"…","match":"…","id_bcr":"…","reason":"wrong_score","note":"…","status":"confirmed","decision_note":"…"}]}` |

- Motifs : `not_me` (ce n'est pas moi), `wrong_score`, `wrong_players` (partenaire ou adversaire erroné), `other` (note obligatoire).
- Seul le titulaire actuel (`linked` ou `approved`) d'une fiche présente dans ce match peut signaler. Un homonyme ou un tiers reçoit `not_in_match`.
- Répéter la demande renvoie le même dossier ouvert. Après un retrait, un nouveau dossier est possible.
- Dix dossiers ouverts au plus par compte (`too_many_reports`), et la limite existante de 20 écritures par minute (`rate_limited`).
- Note : 500 caractères, sans caractère de contrôle, affichée en texte simple. Un mineur titulaire peut signaler une erreur sur son propre match.
- Un signalement **ne modifie jamais** le résultat ni la cote. Afficher « signalement envoyé », jamais « match corrigé ».

## Administration

| RPC | Demande | Effet |
| --- | --- | --- |
| `bcr_admin_match_reports_v1` | `{"p_status":"open","p_limit":25,"p_offset":0}` | File par ancienneté, avec le nom de la fiche, le compte, la note et `still_published`. |
| `bcr_admin_review_match_report_v1` | `{"p_report":"…","p_action":"confirm","p_note":"Score corrigé à la source"}` | `confirmed` ou `rejected`, figé ensuite. L'administrateur ne traite pas son propre dossier. |
| `bcr_admin_disciplines_v1` | `{"p_unclassified":true}` | Libellés présents dans les matchs validés, avec le nombre de joueurs par côté, le nombre de matchs et le classement effectif. |
| `bcr_admin_set_discipline_v1` | `{"p_label":"Tableau principal","p_kind":"singles","p_gender":"women","p_age":"O35"}` | Classement manuel. `p_kind` nul : retour à la règle. |

`confirmed` signifie « erreur reconnue ». La correction elle-même passe par le circuit existant de la collecte (adjudication des observations, puis rafraîchissement de l'instantané `bcr_stats.refresh_v1()`). Aucune RPC ne modifie un score.

## Vérification

1. [Migration](../db/backend/14_official_matches.sql) une seule fois après 13. [Retrait](../db/rollback/14_official_matches.down.sql) à vide uniquement, il restaure les contrats de 04, 10 et 11 et retire l'accès invité.
2. [Suite 14](../db/tests/14_official_matches.sql) sur staging vide : `bcr_matches_14 = OK` puis annulation. Elle couvre la règle sur 17 libellés, les incohérences de nombre de joueurs, simple, double, mixte et libellé inconnu, l'ordre des côtés, la fiche suspendue, les homonymes, le tiers, le mineur, la répétition, le retrait, le plafond, les décisions, le classement manuel et les privilèges.
3. Les suites 04 et 11 tiennent compte de l'ouverture aux invités lorsque 14 est installée.

## Limites

- La règle n'a été essayée que sur des libellés connus des sources et de fixtures. Les libellés réels de production n'ont pas été lus. Après une première collecte, consulter `bcr_admin_disciplines_v1` et classer à la main ce qui reste.
- Aucun test HTTP avec un vrai JWT, aucune mesure de latence de la passerelle.
- Le classement est calculé à la lecture. Sur une page de 50 lignes, c'est une expression régulière par ligne. Le matérialiser si la mesure le justifie.
- Pas de notification de la décision au titulaire : l'étape 14 s'en chargera. Le titulaire relit `bcr_my_match_reports_v1`.
