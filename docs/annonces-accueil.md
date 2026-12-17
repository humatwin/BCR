# Annonces « à la une » de l'accueil

La migration [27](../db/backend/27_announcements.sql) alimente le carrousel « à la une » de l'accueil avec des annonces BCR rédigées par l'administrateur. Hors numérotation des 20 étapes, demandée par le propriétaire le 2026-12-17. Installée sur staging le 2026-12-17 (`bcr_announcements_v1`, puis `bcr_announcements_v1_now`). Aucun cron, fournisseur ni coût.

## Décisions du propriétaire • 2026-12-17

- Les annonces sont gérées **dans BCR**, par l'administrateur seulement. Aucun utilisateur ne publie (fil d'actualité écarté à l'étape 15).
- Pas de notification push à la publication pour l'instant. Elle pourra s'ajouter plus tard en réutilisant l'étape 14, sans rien refaire.
- L'ancienne route `/news` (Google Sheet ou badminton.ca) de `api/main.py` n'est pas reprise.

## Ce qu'est une annonce

| Champ | Règle |
| --- | --- |
| `title_fr` | Obligatoire, 80 caractères au plus |
| `body_fr` | Facultatif, 280 caractères au plus, sauts de ligne permis |
| `label_fr` | Facultatif, 20 caractères au plus (l'étiquette rouge, par exemple « NOUVEAU ») |
| `title_en`, `body_en`, `label_en` | Facultatifs. Sans `title_en`, l'annonce s'affiche en français pour tout le monde |
| `link_kind`, `link_target` | Facultatifs, ensemble : `url` (adresse `https://` seulement), `player` (identifiant `BCR-…` d'une fiche publique) ou `event` (identifiant d'un tournoi collecté) |
| `pin` | Facultatif, 1 à 99 : épingle l'annonce en tête, rang croissant |
| `starts_at`, `ends_at` | Début (par défaut : maintenant) et fin facultative, exclue. Permet de programmer une annonce et de la laisser expirer seule |

États : `draft` (brouillon), `published` (publiée), `archived` (archivée). Une annonce est **en ligne** quand elle est publiée et que l'heure est entre `starts_at` et `ends_at`. L'accueil en montre 10 au plus : épinglées d'abord, puis les plus récentes.

Chaque annonce a une `revision`. Pour la modifier ou changer son état, il faut renvoyer la révision lue : si quelqu'un l'a changée entre-temps, la demande est refusée (`conflict`) au lieu d'écraser. Chaque action est inscrite dans un historique avec son auteur.

## Transport

Comme les étapes précédentes : `POST /rest/v1/rpc/<nom>` avec la clé publiable et, pour l'administration, `Authorization: Bearer <JWT>` d'un compte administrateur. Les refus sont des réponses `{"ok":false,"code":…,"message":{"fr":…,"en":…}}`, avec `field` quand un champ précis est en cause.

## Fonctions

| RPC | Accès | Usage |
| --- | --- | --- |
| `bcr_home_announcements_v1` | invités et sessions | Accueil : carrousel « à la une » |
| `bcr_admin_announcements_v1` | administrateur | Liste des annonces, filtre facultatif |
| `bcr_admin_announcement_save_v1` | administrateur | Créer ou modifier |
| `bcr_admin_announcement_state_v1` | administrateur | Publier, dépublier, archiver, supprimer un brouillon |
| `bcr_admin_announcement_log_v1` | administrateur | Historique d'une annonce |

### `bcr_home_announcements_v1`

Demande `{"p_locale":"fr"}` ou `"en"`. Sans langue : celle du compte connecté, sinon le français.

```json
{"ok":true,"locale":"fr","as_of":"2026-12-17T03:00:00Z","items":[
  {"id":"00000000-0000-4000-8000-000000000001","title":"Inscriptions ouvertes","body":"Le circuit d'hiver commence le 10 janvier.",
   "label":"NOUVEAU","locale":"fr","link":{"kind":"event","target":"00000000-0000-4000-8000-0000000000aa"},
   "pinned":true,"starts_at":"2026-12-17T03:00:00Z","ends_at":null}]}
```

`locale` dit la langue réellement servie pour chaque annonce (repli sur le français). Un lien vers une fiche devenue privée ou un tournoi disparu est remplacé par `null` à la lecture ; l'annonce reste. Liste vide : l'app affiche son visuel BCR par défaut. Rien n'indique de nombre de vues.

L'app ouvre `url` dans le navigateur intégré, `player` sur la fiche joueur et `event` sur la fiche du tournoi.

### `bcr_admin_announcement_save_v1`

Créer : `{"p_fields":{"title_fr":"Inscriptions ouvertes","label_fr":"NOUVEAU","pin":1}}`. Le résultat est un brouillon.

Modifier : `{"p_id":"…","p_revision":3,"p_fields":{"body_fr":"Nouveau texte","ends_at":null}}`. Seules les clés envoyées changent ; une clé à `null` efface la valeur facultative.

```json
{"ok":true,"announcement":{"id":"…","state":"draft","title_fr":"Inscriptions ouvertes","revision":1,"live":false,"…":"…"}}
```

| Code | Cas |
| --- | --- |
| `role_denied` | Pas une session administrateur |
| `invalid_input` | `p_fields` absent ou pas un objet |
| `invalid_field` | Champ inconnu, vide, trop long, mal formé ou fin avant début ; `field` le nomme |
| `link_unavailable` | Fiche ou tournoi introuvable |
| `not_found` | Annonce inconnue |
| `conflict` | Révision périmée : recharger l'annonce |

### `bcr_admin_announcement_state_v1`

`{"p_id":"…","p_revision":1,"p_action":"publish"}`. Actions : `publish`, `unpublish` (retour en brouillon), `archive`, `delete`. Seul un brouillon jamais publié peut être supprimé (`delete_denied` sinon : archiver). Publier une annonce déjà expirée est refusé (`invalid_field`, `ends_at`). Une annonce programmée peut être publiée d'avance : elle s'affichera à `starts_at`.

### `bcr_admin_announcements_v1`

`{"p_state":"live","p_limit":50,"p_offset":0}`. `p_state` : `draft`, `published`, `archived`, `live` (en ligne maintenant) ou absent. Tri par dernière modification. Réponse : `total`, `items` (mêmes champs que ci-dessus, avec `live`) et `home_limit` (10).

### `bcr_admin_announcement_log_v1`

`{"p_id":"…"}` : les 50 dernières actions (`create`, `update`, `publish`, `unpublish`, `archive`, `delete`), avec révision, auteur, date et copie de l'annonce.

## Publier sans l'app (éditeur SQL de Supabase)

Tant que l'écran d'administration n'existe pas dans l'app, le propriétaire peut publier depuis l'éditeur SQL du projet Supabase (rôle `postgres`). Les fonctions internes ne sont ouvertes à aucun client ; l'auteur est alors noté vide dans l'historique.

```sql
-- 1. Créer (brouillon). Garder l'id et la révision du résultat.
select bcr_app.announcement_save(null, null, null,
  '{"title_fr":"Inscriptions ouvertes","body_fr":"Le circuit d''hiver commence le 10 janvier.","label_fr":"NOUVEAU",
    "title_en":"Registration open","body_en":"The winter circuit starts January 10.","label_en":"NEW",
    "link_kind":"url","link_target":"https://example.org/inscription","ends_at":"2027-01-10T05:00:00Z"}');
-- 2. Publier.
select bcr_app.announcement_state(null, '<id>', 1, 'publish');
-- Retirer : 'unpublish' ou 'archive', avec la révision courante.
select bcr_app.announcement_state(null, '<id>', 2, 'archive');
-- Voir ce qui est en ligne, comme l'app.
select public.bcr_home_announcements_v1('fr');
```

## Sécurité et performance

- Deux tables privées sous RLS sans droit client (`announcements`, `announcement_log`) ; tout passe par les fonctions. 56 tables bcr_app sur staging, toutes sous RLS.
- Les droits d'administration viennent de `bcr_app.usage_admin()` (rôle en base), jamais du JWT ni du mode actif.
- Liens web : `https://` seulement (pas de `javascript:` ni `http:`). Caractères de contrôle refusés.
- Lecture de l'accueil par l'index partiel `announcements_live` : 4,9 ms avec 2 000 annonces sur staging.

## Retrait

[Retrait protégé](../db/rollback/27_announcements.down.sql) : refusé dès qu'une annonce ou une ligne d'historique existe, sans CASCADE.

## Reste à faire

- Côté app (fil frontend) : brancher le carrousel de l'accueil sur `bcr_home_announcements_v1`, et un écran d'administration (liste, formulaire, publier, archiver) visible seulement en mode administrateur.
- Nommer un administrateur sur staging (aucun n'existe ; un seul permis par l'étape 2) pour essayer l'écran de bout en bout.
- Plus tard, sur accord : notification push facultative à la publication (étape 14).
