# Étape 16/20 • Outils des photographes

La migration [28](../db/backend/28_photo_tools.sql) ajoute aux photographes des séances de dépôt par tournoi, la réservation de plusieurs photos d'un seul appel, l'attribution et la publication en lot et la recherche d'une rencontre par le nom d'un joueur. Elle ajoute aussi la demande de retrait d'une photo entière par le titulaire d'une fiche, examinée par l'administrateur. Aucun cron, fournisseur ni coût. Installée sur staging le 2026-12-17 (`bcr_photo_tools_v1`, puis deux correctifs de `bcr_event_matches_v2` : `bcr_photo_tools_v1_matches_fast` et `bcr_photo_tools_v1_matches_discipline`). Le fichier de migration contient l'état final.

## Décisions du propriétaire • 2026-12-17

1. **Séances** : le photographe ouvre une séance liée à un tournoi, avec un jour facultatif, puis réserve jusqu'à 20 photos d'un appel. Le tournoi de la séance est inscrit sur chaque photo réservée.
2. **Lot** : attribution et publication de 50 photos au plus d'un appel. Les règles de l'étape 6 ne changent pas : quatre joueurs au plus, aucune attribution automatique, chaque changement tracé.
3. **Recherche** : les rencontres validées d'un tournoi se filtrent par le nom d'un joueur, mots dans n'importe quel ordre, accents ignorés.
4. **Retrait** : le titulaire d'une fiche identifiée sur la photo (ou qui en a déjà retiré son nom) demande le retrait de la photo entière. L'administrateur décide. Si le demandeur est un compte mineur, ou d'âge inconnu, la photo est masquée dès la demande ; sinon elle reste visible jusqu'à la décision.
5. **Parents** : aucun droit propre à cette étape. Il viendra avec les autorisations parentales de l'étape 17.

## Transport

Les fonctions de séance, de lot et de retrait passent par PostgREST : `POST /rest/v1/rpc/<nom>` avec la clé publiable et `Authorization: Bearer <JWT>`. La réservation d'un lot passe par le **service média** (`POST /bcr_photo_session_reserve_v1`, comme `bcr_media_upload_v1`), qui ajoute à chaque photo réservée les paramètres TUS du dépôt direct vers Storage. Vérifier le statut HTTP et le champ `ok`. Les refus sont des réponses `{"ok":false,"code":…,"message":{"fr":…,"en":…}}`. Les identifiants ci-dessous sont fictifs.

## Fonctions

| RPC | Accès | Usage dans l'app |
| --- | --- | --- |
| `bcr_photo_session_open_v1` | photographe | « Nouvelle séance » : choisir le tournoi et le jour |
| `bcr_photo_sessions_v1` | session | Liste de mes séances avec leurs compteurs |
| `bcr_photo_session_reserve_v1` | photographe, via le service média | Réserver un lot de photos |
| `bcr_photo_session_v1` | auteur de la séance | Photos d'une séance, pour reprendre un lot interrompu |
| `bcr_event_matches_v2` | session | Choisir une rencontre, filtrée par nom de joueur |
| `bcr_media_attribute_many_v1` | photographe | Attribuer une sélection de photos |
| `bcr_media_attribute_each_v1` | photographe | Attribuer chaque photo d'un lot à ses propres joueurs (migration 51) |
| `bcr_media_publish_many_v1` | auteur | Publier ou retirer une sélection |
| `bcr_media_takedown_v1` | titulaire d'une fiche | « Demander le retrait de cette photo » |
| `bcr_media_takedown_withdraw_v1` | demandeur | Annuler sa demande |
| `bcr_my_takedowns_v1` | session | Suivi de mes demandes |
| `bcr_admin_takedowns_v1` | administrateur | File des demandes |
| `bcr_admin_takedown_decide_v1` | administrateur | Accepter ou refuser |

### Ouvrir une séance

`bcr_photo_session_open_v1` avec `{"p_event":"00000000-0000-4000-8000-0000000000e1","p_day":"2025-01-03"}`. `p_day` est facultatif et doit tomber dans les dates du tournoi. Répéter la même demande renvoie la même séance avec `created:false` : une seule séance par photographe, tournoi et jour.

```json
{"ok":true,"created":true,"session_id":"00000000-0000-4000-a000-0000000000s1","day":"2025-01-03",
 "created_at":"2026-12-17T14:00:00Z",
 "event":{"id":"00000000-0000-4000-8000-0000000000e1","title":"Tournoi Essai","starts_on":"2025-01-01","ends_on":"2025-01-05"},
 "counts":{"total":0,"pending":0,"processing":0,"ready":0,"rejected":0,"visible":0,"held":0,"suspended":0,"unattributed":0}}
```

`bcr_photo_sessions_v1` (`p_limit` 1 à 50, `p_offset`) renvoie `{"ok":true,"items":[…]}` avec la même forme, les plus récentes d'abord.

### Réserver un lot

Service média `POST /bcr_photo_session_reserve_v1`, corps de 8 Kio au plus :

```json
{"p_session":"00000000-0000-4000-a000-0000000000s1",
 "p_items":[{"mime":"image/jpeg","bytes":4200000,"sha256":"<64 caractères hexadécimaux minuscules>"},
            {"mime":"image/heic","bytes":3100000,"sha256":"…"}]}
```

De 1 à 20 éléments, chacun avec exactement `mime`, `bytes` et `sha256`, aux mêmes règles que `bcr_media_upload_v1` (galerie). Le lot ne consomme qu'un appel du quota par minute. Chaque élément réussit ou échoue seul, dans l'ordre de la demande :

```json
{"ok":true,"session_id":"00000000-0000-4000-a000-0000000000s1","items":[
  {"index":0,"ok":true,"media_id":"…","bucket":"bcr-originals","path":"…/source","tus":{"endpoint":"https://<projet>.storage.supabase.co/storage/v1/upload/resumable","chunkSize":6291456,"removeFingerprintOnSuccess":true,"metadata":{"bucketName":"bcr-originals","objectName":"…/source","contentType":"image/jpeg"}}},
  {"index":1,"ok":false,"code":"duplicate_media","message":{"fr":"…","en":"…"}}]}
```

Les codes d'un élément sont ceux de l'étape 6 (doublon, plafond de stockage, type refusé…). Un élément refusé ne réserve rien. Après le transfert TUS de chaque photo, confirmer comme d'habitude avec `bcr_media_confirm_v1`. Le service refuse sans appel réseau un lot mal formé (400) et répond 503 si la base renvoie une réponse incohérente. Une séance introuvable ou d'un autre auteur donne `session_unavailable` (404).

### Reprendre une séance

`bcr_photo_session_v1` avec `{"p_session":"…","p_limit":50,"p_offset":0}` (limite 1 à 100) renvoie les compteurs de la séance et ses photos dans l'ordre de dépôt : `media_id`, `state`, `requested`, `visible`, `held`, `suspended`, `processing_failed`, `rejected` (motif), `removed_players` et l'attribution (tournoi, jour, rencontre, joueurs) au format de l'étape 6.

### Trouver une rencontre

`bcr_event_matches_v2` avec `{"p_event":"…","p_day":"2025-01-03","p_query":"tremblay ma","p_limit":20,"p_offset":0}`. `p_query` est facultatif, de 2 à 100 caractères, six mots au plus, recherchés comme débuts de mots dans le nom des joueurs du tournoi, sans accents ni casse. Sans `p_query`, la réponse est identique à `bcr_event_matches_v1`, qui reste disponible. Seules les rencontres validées d'au moins un joueur du répertoire public sont renvoyées.

### Attribuer et publier en lot

`bcr_media_attribute_many_v1` prend les mêmes champs que `bcr_media_attribute_v1`, avec `p_media` remplacé par une liste de 1 à 50 identifiants distincts. Chaque photo reçoit la même attribution complète :

```json
{"ok":true,"attributed":2,"items":[{"media_id":"…","ok":true},{"media_id":"…","ok":true},
  {"media_id":"…","ok":false,"code":"media_unavailable","message":{"fr":"…","en":"…"}}]}
```

### Attribuer chaque photo à ses joueurs (migration 51, 2026-12-21)

Demande du propriétaire : dans un lot, le photographe choisit quelle photo appartient à quel joueur ; chaque photo n'apparaît que sur le profil de ses joueurs. `bcr_media_attribute_many_v1` donne la même liste de joueurs à toutes les photos ; `bcr_media_attribute_each_v1` donne à chaque photo la sienne, en un seul appel :

```json
{"p_event":"…","p_items":[
  {"media":"…","players":["BCR-…"],"day":"2025-01-03","match":"R16-3"},
  {"media":"…","players":["BCR-…","BCR-…"]},
  {"media":"…","players":[]}]}
```

`p_items` : 1 à 50 éléments (`bulk_size`), photos distinctes, clés `media` et `players` obligatoires, `day` et `match` facultatifs mais ensemble (avec `p_event`). `players` : 0 à 4 fiches ; une liste vide retire tous les joueurs de la photo. Les règles sont celles de `bcr_media_attribute_v1` (auteur photographe, fiches publiques, blocages, journal). Une erreur sur une photo n'empêche pas les autres :

```json
{"ok":true,"attributed":2,"items":[{"media_id":"…","ok":true,"players":["BCR-…"]},
  {"media_id":"…","ok":true,"players":[]},{"media_id":"…","ok":false,"code":"role_denied","message":{"fr":"…","en":"…"}}]}
```

Parcours conseillé côté site ou app : grille du lot, sélection de plusieurs vignettes, « Attribuer à… » (recherche par `bcr_event_matches_v2` ou le répertoire), puis un seul appel `bcr_media_attribute_each_v1` pour tout le lot, puis `bcr_media_publish_many_v1`. Une photo publiée sans joueur reste dans la galerie du photographe et n'apparaît sur aucun profil.

Seul un photographe adulte dont le contrat signé est le dernier en vigueur peut déposer, attribuer ou publier une photo de galerie ou de fiche : vérifié par la suite [publication_photographes](../db/tests/publication_photographes.sql) (joueur et photographe au contrat dépassé refusés au dépôt, à l'attribution, à la publication, à l'écriture directe en base et au dépôt direct d'un fichier original).

`bcr_media_publish_many_v1` avec `{"p_media":["…","…"],"p_publish":true}` renvoie un élément par photo, au format de `bcr_media_publish_v1`. Une photo masquée par une demande de retrait répond `"held":true` et n'est pas publiée tant que la demande est ouverte.

### Demander le retrait d'une photo

`bcr_media_takedown_v1` avec `{"p_media":"…","p_player":"BCR-…","p_reason":"privacy","p_note":"…"}`. Motifs : `not_me`, `privacy`, `minor`, `inappropriate`, `other`. Note facultative, 500 caractères au plus. Seul le titulaire de la fiche `p_player` peut demander, et seulement pour une photo de galerie ou de fiche où cette fiche est identifiée ou d'où il a déjà retiré son nom.

```json
{"ok":true,"request_id":"…","status":"pending","held":true,"created":true}
```

Une seconde demande sur la même photo renvoie la demande ouverte avec `created:false`. `held:true` signale que la photo est masquée en attendant la décision (compte mineur ou d'âge inconnu) ; l'auteur est alors prévenu. Vingt demandes par jour au plus (`takedown_limit`). `bcr_media_takedown_withdraw_v1` avec `{"p_request":"…"}` annule une demande ouverte ; la photo reprend sa publication si rien d'autre ne la masque. `bcr_my_takedowns_v1` liste les demandes du compte, les plus récentes d'abord.

Retirer son nom d'une photo reste immédiat avec `bcr_media_untag_v1` (étape 6) ; la demande de retrait vise la photo entière.

### File de l'administrateur

`bcr_admin_takedowns_v1` avec `{"p_status":"pending"}` (ou `accepted`, `rejected`, `withdrawn`) : les demandes ouvertes, les plus anciennes d'abord, avec le nom de la fiche, `requester_minor`, le motif, la note, l'état de la photo, l'auteur, le nombre d'autres demandes ouvertes sur la même photo et l'attribution.

`bcr_admin_takedown_decide_v1` avec `{"p_request":"…","p_decision":"accept"}` ou `"reject"` :

- **accept** : la photo est suspendue comme avec `bcr_admin_media_v1` (l'auteur ne peut plus la republier), toutes les demandes ouvertes sur elle sont acceptées, chaque demandeur et l'auteur sont prévenus ;
- **reject** : la demande est refusée et le demandeur prévenu ; la photo reprend sa publication si aucune autre demande ne la masque, et l'auteur en est alors prévenu.

Rejouer la même décision renvoie le même résultat ; une décision contraire sur une demande déjà traitée donne `request_unavailable`. La suppression ou la purge de la photo efface ses demandes.

## Notifications

Catégorie « Mon compte et ma fiche » (étape 14), titre « Demande de retrait ». Les textes ne nomment ni le joueur ni le demandeur : photo masquée pendant l'examen, retirée ou maintenue pour l'auteur ; retirée ou maintenue pour le demandeur. Un échec de notification est journalisé et ne bloque jamais la décision.

## Codes ajoutés

| Code | Cas |
| --- | --- |
| `session_unavailable` | Séance inconnue ou d'un autre photographe (404 par le service média) |
| `day_outside_event` | Jour hors des dates du tournoi |
| `photo_unavailable` | Photo absente, en suppression ou sans lien avec la fiche |
| `request_unavailable` | Demande inconnue, d'un autre compte ou déjà traitée |
| `takedown_limit` | Vingt demandes de retrait dans les dernières 24 h |

Les autres refus (`session_required`, `rate_limited`, `role_denied`, `invalid_input`, `event_unavailable`…) gardent leur sens des étapes 2 et 6.

## Ce qui change dans les fonctions existantes

`bcr_media_upload_v1`, `bcr_media_attribute_v1` et `bcr_media_publish_v1` sont découpées en fonctions internes (`bcr_app.media_reserve`, `media_attribute`, `media_publish`) partagées avec les lots ; signatures et réponses inchangées. `bcr_media_publish_v1` et `bcr_media_ready_v1` n'affichent pas une photo masquée (`held_at`). `bcr_app.notification_text` (étape 14) est redéfinie avec le cas `media_takedown` ; la migration refuse de s'installer si cette fonction a changé depuis 21.

## Vérification

1. Sur un environnement où 13, 14, 21 et 23 sont installées, appliquer [28](../db/backend/28_photo_tools.sql) en une transaction. Elle refuse une seconde installation.
2. Jouer [la suite 28](../db/tests/28_photo_tools.sql) : elle s'exécute dans une transaction annulée, met de côté l'administrateur du staging le temps de la transaction et se termine par « Suite 28 réussie ».
3. `node --test backend/media/media.test.mjs`, puis `npm test` dans `backend/media/`.
4. Le [retrait](../db/rollback/28_photo_tools.down.sql) refuse toute séance, demande, photo masquée ou trace `hold`/`release`, puis restaure les fonctions de 11, 12, 13 et 21 à l'identique.

## Limites

- Pas de droit propre aux parents avant l'étape 17 : un parent ne peut ni retirer un nom ni demander le retrait d'une photo pour la fiche dont il a la tutelle.
- L'âge vient de la tranche déclarée du compte demandeur ; sans tranche, le compte est traité comme mineur.
- Non vérifié : appel HTTP avec un vrai JWT, transfert réel d'un lot vers Storage.
