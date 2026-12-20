# Étape 6/20 • Dépôt et attribution des photos

La migration [11](../db/backend/11_media_attribution.sql) relie les photos de photographe aux fiches et aux rencontres validées. Installée sur le staging `tfhofsevbgrdeypryuqk` le 2026-12-15 (`bcr_media_attribution_v1`), suite 11 réussie. Premiers essais sur une base PostgreSQL locale jetable qui rejoue le socle et les migrations 01 à 10 (voir Vérification). Aucun changement en production.

## Décisions du propriétaire • 2026-12-15

- **Publication sans autorisation préalable.** Le photographe publie directement dans sa galerie et sur les fiches des joueurs. Il en porte la responsabilité en vertu du contrat accepté avant son premier dépôt. Cette règle s'applique aussi aux fiches des comptes déclarés mineurs. Elle remplace le principe de l'étape 2 selon lequel le contrat ne valait pas consentement de la personne photographiée. La déclaration de responsabilité fournie par le propriétaire est intégrée au [contrat](contrat-photographe-draft.md). **L'ensemble doit être validé juridiquement avant toute inscription réelle de photographe.**
- Au plus quatre joueurs par photo. Si une rencontre est indiquée, chaque joueur doit occuper une place validée de cette rencontre. Sans rencontre, on peut indiquer un tournoi et des joueurs, des joueurs seuls ou aucun joueur. Aucune attribution automatique.
- Doublons : une même empreinte SHA-256 est refusée pour un même photographe. L'empreinte est déclarée par le client et sera contrôlée sur les octets à l'étape 7. Les quasi-doublons sont hors périmètre.
- Corrections : le photographe corrige librement ses attributions, chaque changement est tracé. Le titulaire de la fiche (`linked` ou `approved`, ou l'amateur propriétaire) peut retirer son nom d'une photo. Le photographe ne peut plus l'y remettre. L'administrateur peut retirer un nom et suspendre une photo.
- Déposer et publier restent deux actes. La publication enregistre l'intention. La photo devient visible lorsque le traitement de l'étape 7 atteste la version filigranée. Aucun original n'est jamais servi.

## Parcours du photographe

1. Réserver le dépôt par le [service média](etape-03-stockage.md) en ajoutant `p_sha256`, l'empreinte SHA-256 du fichier en hexadécimal minuscule. Elle est **obligatoire** pour `portfolio` et `player` au niveau du service, facultative pour l'avatar et la couverture. Un doublon répond HTTP 409 `duplicate_photo` avec le `media_id` existant. Une réservation expirée jamais confirmée libère l'empreinte.
2. Transférer puis confirmer comme à l'étape 3.
3. Trouver le tournoi avec `bcr_find_events_v1`, puis la rencontre avec `bcr_event_matches_v1`.
4. Attribuer avec `bcr_media_attribute_v1`. Corriger avec le même appel.
5. Publier avec `bcr_media_publish_v1`. Suivre l'état avec `bcr_my_media_v1`.

Les RPC ci-dessous passent directement par PostgREST : `POST /rest/v1/rpc/<nom>` avec `apikey` publiable et `Authorization: Bearer <JWT>`. Seule `bcr_player_media_v1` est ouverte aux invités. Vérifier le statut HTTP et le champ `ok`. Identifiants fictifs dans les exemples.

### Tournois et rencontres

| RPC | Demande | Extrait de réponse |
| --- | --- | --- |
| `bcr_find_events_v1` | `{"p_query":"essai","p_limit":20,"p_offset":0}` | `{"ok":true,"items":[{"id":"00000000-0000-4000-8000-0000000000e1","title":"Tournoi Essai","starts_on":"2025-01-01","ends_on":"2025-01-05"}]}` |
| `bcr_event_matches_v1` | `{"p_event":"00000000-0000-4000-8000-0000000000e1","p_day":"2025-01-03"}` | `{"ok":true,"items":[{"day":"2025-01-03","match":"ts-2","discipline":"MD","players":[{"id_bcr":"BCR-…","name":"Joueur 3","side":"A","won":false}, …]}]}` |

`p_query` est facultatif, de 2 à 100 caractères, recherché dans le titre sans distinction de casse. Tournois du calendrier collecté, les plus récents d'abord. Les rencontres proviennent uniquement des résultats validés (`bcr_stats.seats_v1`), dans l'ordre de la source, côté puis place. `p_day` est facultatif. Pagination de 1 à 50.

### Attribuer ou corriger

```json
{
  "p_media": "00000000-0000-4000-a000-000000000008",
  "p_players": ["BCR-00000000-0000-4000-8000-000000000001","BCR-00000000-0000-4000-8000-000000000002"],
  "p_event": "00000000-0000-4000-8000-0000000000e1",
  "p_day": "2025-01-02",
  "p_match": "ts-1"
}
```

Réponse

```json
{"ok":true,"media_id":"00000000-0000-4000-a000-000000000008",
 "event":{"id":"00000000-0000-4000-8000-0000000000e1","title":"Tournoi Essai","starts_on":"2025-01-01","ends_on":"2025-01-05"},
 "day":"2025-01-02","match":"ts-1",
 "players":[{"id_bcr":"BCR-00000000-0000-4000-8000-000000000001","name":"Same Name"},{"id_bcr":"BCR-00000000-0000-4000-8000-000000000002","name":"Same Name"}]}
```

L'appel remplace l'attribution complète. Un rejeu identique ne crée pas de nouvelle trace. `p_day` et `p_match` vont ensemble et exigent `p_event` et au moins un joueur. Omettre les trois pour une photo sans tournoi. Une photo `player` (proposée sur une fiche) garde au moins un joueur. Seul l'auteur photographe, avec le contrat courant, peut attribuer. Une photo suspendue ou en suppression est refusée.

### Publier

`bcr_media_publish_v1` avec `{"p_media":"…","p_publish":true}` renvoie `{"ok":true,"media_id":"…","requested":true,"visible":false}`. `visible` devient vrai quand la version filigranée est prête. `p_publish:false` retire immédiatement la publication. L'auteur d'un avatar ou d'une couverture utilise le même appel pour l'afficher aux autres. Un lien signé déjà émis reste valable jusqu'à son expiration (60 secondes).

### Mes photos

`bcr_my_media_v1` avec `{"p_limit":20,"p_offset":0}` renvoie pour chaque photo `media_id`, `use`, `state`, `requested`, `visible`, `suspended`, `created_at`, `removed_players` (noms retirés par les joueurs ou l'administrateur) et l'attribution courante. Les photos en cours de suppression sont omises.

## Galerie d'une fiche

`bcr_player_media_v1` avec `{"p_player":"BCR-…","p_limit":20,"p_offset":0}` est accessible sans compte. Réponse `{"ok":true,"id_bcr":"BCR-…","items":[{"media_id":"…","published_at":"…","event":{…},"day":"…","match":"…","players":[…]}]}`. Seules les photos de photographe prêtes et publiées y figurent, les plus récemment attribuées d'abord. Aucun auteur, empreinte ni chemin. L'image se demande ensuite au service média (`bcr_media_url_v1`), qui exige toujours une session. Fiche suspendue ou inconnue : `unavailable`.

## Retraits

| RPC | Qui | Demande | Réponse |
| --- | --- | --- | --- |
| `bcr_media_untag_v1` | Titulaire de la fiche ou administrateur | `{"p_media":"…","p_player":"BCR-…"}` | `{"ok":true,"media_id":"…","removed":true}` |
| `bcr_admin_media_v1` | Administrateur | `{"p_media":"…","p_action":"suspend"}` | `{"ok":true,"media_id":"…","suspended":true}` |

Le retrait d'un nom est immédiat, rejouable et définitif pour cette photo. La suspension retire la publication et empêche l'auteur de republier ou de modifier l'attribution. `restore` lève la suspension, l'auteur doit republier. Chaque décision est tracée dans `media_attribution_log`, supprimée avec la photo. Les parents et entraîneurs n'ont pas de droit de retrait propre avant l'étape 17. Le titulaire peut aussi demander le retrait de la photo entière ([étape 16](etape-16-photographes.md)).

## Refus

`invalid_input` (données ou pagination), `session_required`, `role_denied` (non-auteur, contrat périmé, suspension, aucun droit de retrait), `rate_limited` (120 appels média par minute et par compte), `duplicate_photo`, `player_unavailable` (fiche inconnue ou nom retiré de cette photo), `event_unavailable` (tournoi absent du calendrier collecté), `match_mismatch` (un joueur n'a pas disputé la rencontre). Messages français et anglais dans `message`.

## Vérification

1. Sur environnement isolé après 10, appliquer [11](../db/backend/11_media_attribution.sql) en une transaction. Elle refuse une seconde installation. Le [retrait](../db/rollback/11_media_attribution.down.sql) refuse toute empreinte, trace, retrait, intention de publication ou suspension présente et restaure les fonctions de 10.
2. Exécuter [les essais 11](../db/tests/11_media_attribution.sql) en entier sur base vide. Attendre `bcr_media_11 = OK` puis l'annulation. Rejouer les suites 10, 09, 08, 07, 06, 05, 04, 03 et 02.
3. `node --test backend/media/media.test.mjs backend/analytics/performance.test.mjs` depuis la racine.
4. Lors d'un essai HTTP autorisé : dépôt avec empreinte, doublon, attribution d'un double, publication, variante prête, galerie en invité, retrait par le titulaire, suspension.

## Limites

- Premiers essais sur PostgreSQL 16 local avec un simulacre minimal de Supabase. Suite 11 rejouée sur le staging PostgreSQL 17 par le connecteur, qui envoie tout le script en un seul message : la suite tient compte de `statement_timestamp()` figé.
- Un tournoi absent du calendrier collecté (`bcr_sync.tournaments`) ne peut pas être indiqué. Aucun titre inventé.
- L'empreinte déclarée n'est pas encore comparée aux octets. Pas de détection des quasi-doublons.
- Aucun test de volume des galeries. Les index `media_by_player`, `media_by_author` et `seats_match` sont en place.
