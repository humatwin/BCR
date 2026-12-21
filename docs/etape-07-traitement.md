# Étape 7/20 • Traitement et filigrane des photos

La migration [12](../db/backend/12_media_processing.sql) et le module [processing.mjs](../backend/media/processing.mjs) du service média transforment chaque original confirmé en versions diffusables. Installée sur le staging `tfhofsevbgrdeypryuqk` le 2026-12-15 (`bcr_media_processing_v1`), complétée le même jour par [13](../db/backend/13_media_public.sql) (`bcr_media_public_v1` : vue invité, nom de crédit facultatif). Aucun changement en production, aucun cron, webhook ni Edge Function. Le service média n'est toujours pas déployé.

## Décisions du propriétaire • 2026-12-15

- **Logo BCR seul** (révision du 2026-12-15, remplace le badge « © Nom · BCR ») : la feuille d'érable et le volant de l'icône officielle, en blanc sans couleur, transparent à 45 %, avec une ombre grise diffuse à 25 % pour rester lisible sur fond clair. En bas à droite, marge de 2,5 % du petit côté, largeur d'environ 14 % de l'image. Fichier : [assets/bcr-watermark.png](../backend/media/assets/bcr-watermark.png).
- **Invités** : un visiteur sans compte voit les photos publiées (vignette et grande version), sans pouvoir les télécharger.
- **Pas de galerie publique par photographe** pour l'instant (lecture de la réponse « 2. non »).
- **Nom de crédit** : plus exigé au dépôt depuis 13. La table et `bcr_photographer_credit_v1` restent en place pour un affichage éventuel ; rien n'est supprimé.
- **Deux tailles**, toutes deux filigranées : vignette de 480 px pour les galeries, grande version de 2048 px pour l'affichage et le téléchargement gratuit. Jamais d'agrandissement.
- **Déclaration du photographe** : elle fait partie du texte du contrat accepté par la case existante, avant le premier dépôt. Voir le [contrat](contrat-photographe-draft.md).

## Ce que fait le traitement

| Contrôle ou action | Détail |
| --- | --- |
| Empreinte | SHA-256 des octets reçus comparée à `p_sha256` annoncé au dépôt. Sinon refus `hash_mismatch`. |
| Format réel | Les pixels sont décodés par sharp (libvips). JPEG, PNG ou WebP seulement, identique au type annoncé. GIF, SVG, TIFF, HEIC refusés (`format_mismatch`). |
| Taille | Côté minimal 100 px (`too_small`). Au plus 50 mégapixels, vérifié dans l'en-tête avant de décoder (`too_large`, protection contre les bombes de décompression). |
| Intégrité | Décodage complet. Un fichier tronqué ou corrompu est refusé (`not_an_image`). Images animées refusées (`animated`). |
| Métadonnées | Aucune n'est recopiée : EXIF (GPS, appareil, numéro de série, date), XMP, IPTC, profil ICC. L'image est redressée selon l'orientation EXIF puis convertie en sRGB. |
| Sorties | WebP sous 5 Mio, qualité 82 (75 pour la vignette), réduite au besoin. Avatar 512×512 recadré, couverture 1600 px au plus, tous deux sans logo. |
| Logo | Photos : logo **rouge** (225, 20, 30) à 80 %, 18 % de la largeur, ombre noire diffuse (choix du propriétaire, 2026-12-21 ; avant : blanc à 45 %, 14 %). Les photos déjà traitées gardent l'ancien logo tant qu'elles ne sont pas retraitées. Vidéos : blanc à 45 %, inchangé. Image fournie avec le service, aucune police requise. Si le logo est absent ou illisible, la photo n'est **jamais** diffusée sans logo (échec `watermark_unavailable`). |

L'original reste privé dans `bcr-originals`. Il n'est ni réécrit, ni copié, ni servi. Un fichier refusé est retiré de Storage avant que la base enregistre le refus.

## File de traitement

La file est portée par `bcr_app.media_files` (état `uploaded`). Aucun planificateur n'est activé.

1. Après une confirmation réussie (`bcr_media_confirm_v1` → `uploaded`), le service média lance le traitement en arrière-plan, après avoir répondu.
2. `node server.mjs process` traite un lot à la demande (reprises, redémarrage du service). À planifier hors staging avant l'ouverture.
3. `bcr_media_claim_v1` prend au plus 20 photos avec `FOR UPDATE SKIP LOCKED` et un bail de 10 minutes. Deux instances ne traitent jamais la même photo en même temps. Un bail expiré rend la photo de nouveau disponible.
4. Échec passager (`storage_unavailable`, `watermark_unavailable`, `processing_error` ; `credit_missing` reste admis par la base mais n'est plus émis) : `bcr_media_fail_v1`, nouvel essai après 2, 4, 8 puis 16 minutes. Après 5 tentatives la photo reste `uploaded` avec `processing_failed: true` dans `bcr_my_media_v1`.
5. Succès : les deux versions sont déposées dans `bcr-previews` (`<id>/watermarked` et `<id>/thumb`, ou `<id>/avatar`, `<id>/cover`), puis `bcr_media_ready_v1` vérifie leur présence, leur type et leur poids. Une photo dont la publication était demandée devient visible à cet instant.
Une reprise réécrit les versions aux mêmes chemins. Si l'attestation échoue, par exemple parce que l'auteur a supprimé la photo pendant le traitement, les versions déposées sont retirées aussitôt.

6. Refus définitif : `bcr_media_reject_v1` passe la photo à l'état `rejected` après avoir vérifié que les fichiers ont disparu. Le photographe voit la raison et peut supprimer la photo pour libérer sa place.

Les trois RPC de la file sont réservées au rôle serveur.

## Nouvelles routes et changements

Appels PostgREST (`POST /rest/v1/rpc/<nom>`) avec la clé publiable et `Authorization: Bearer <JWT>`, sauf mention du service média. Identifiants fictifs.

### Nom de crédit — `bcr_photographer_credit_v1`

Facultatif depuis 13 : n'est plus affiché sur les photos. Photographe connecté avec le contrat courant. Sans `p_name`, lit la valeur courante.

```json
{"p_name":"  Studio   Lumière & Fils "}
```

```json
{"ok":true,"credit_name":"Studio Lumière & Fils"}
```

Espaces normalisés. De 2 à 40 caractères. Lettres accentuées, chiffres, espaces, apostrophe, trait d'union, point, virgule et `&` acceptés. Refusés : les caractères de contrôle et les symboles `< > { } [ ] \ / @ # $ % ^ * = + | ~ " _ ; : ! ?` ainsi que l'accent grave (pas d'adresse courriel, de lien ni de balise). Erreurs `invalid_input`, `role_denied`, `session_required`, `rate_limited`.

### Dépôt — `bcr_media_upload_v1` (inchangé en signature)

Avec 12 seule, un photographe sans nom de crédit recevait `credit_required`. Depuis 13 ce code n'est plus renvoyé ; le frontend peut le garder dans sa table de messages :

```json
{"ok":false,"code":"credit_required","message":{"fr":"Choisis ton nom de crédit avant de déposer une photo.","en":"Choose your credit name before uploading a photo."}}
```

### Lien d'image — service média `POST /bcr_media_url_v1`

Nouveau champ facultatif `p_size` : `large` (défaut) ou `thumb`.

```json
{"p_media":"00000000-0000-4000-a000-000000000008","p_size":"thumb"}
```

```json
{"ok":true,"url":"https://<projet>.supabase.co/storage/v1/object/sign/bcr-previews/00000000-0000-4000-a000-000000000008/thumb?token=…","expires_in":60}
```

`p_download:true` n'est accepté qu'avec la grande version (HTTP 400 sinon). L'avatar et la couverture n'ont pas de vignette (`role_denied`, HTTP 403). La RPC sous-jacente `bcr_media_access_v1(p_media,p_download,p_size)` remplace l'ancienne signature à deux paramètres. Les appels à deux paramètres restent valides.

### Lien d'image pour un invité — service média `POST /bcr_media_url_v1` sans session

Sans en-tête `Authorization`, le service média accepte uniquement cette route. Il appelle `bcr_media_public_v1(p_media,p_size)` avec la clé publiable et signe le chemin renvoyé.

```json
{"p_media":"00000000-0000-4000-a000-000000000008","p_size":"thumb"}
```

Même réponse qu'un membre. Seules les photos prêtes et publiées sont servies (pour une photo de joueur, le joueur identifié doit figurer dans l'annuaire), exactement ce que voit un membre qui n'en est pas l'auteur. `p_download:true` → HTTP 401 (`session_required`). Toute autre route sans session → HTTP 401. Un en-tête `Authorization` invalide → HTTP 401, jamais de repli invité. Plafond global `BCR_GUEST_URLS_PER_MINUTE` (600 par défaut) → HTTP 429 `rate_limited`.

RPC directe (PostgREST, rôle `anon` ou `authenticated`) : `{"ok":true,"path":"<id>/thumb","ttl":60,"download":false}`, ou `invalid_input` (taille autre que `thumb`/`large`, identifiant manquant), `role_denied` (inconnue, non publiée, pas prête, vignette d'avatar ou de couverture). Jamais l'original.

### Mes photos — `bcr_my_media_v1`

Deux champs ajoutés à chaque élément :

```json
{"media_id":"…","state":"rejected","processing_failed":false,
 "rejected":{"code":"format_mismatch","message":{"fr":"Le format du fichier ne correspond pas au type annoncé.","en":"The file format does not match the declared type."}}, "…":"…"}
```

`state` peut maintenant valoir `rejected`. `rejected` vaut `null` sinon.

### Codes de refus

| Code | Français |
| --- | --- |
| `not_an_image` | Ce fichier n'est pas une image lisible. |
| `format_mismatch` | Le format du fichier ne correspond pas au type annoncé. |
| `too_small` | Image trop petite (100 px minimum de côté). |
| `too_large` | Image trop grande (50 mégapixels maximum). |
| `animated` | Les images animées ne sont pas acceptées. |
| `hash_mismatch` | Le fichier reçu ne correspond pas à l'empreinte annoncée. |
| `upload_missing` | Fichier introuvable après le transfert. |

Messages anglais dans `message.en`.

## Configuration du service média

Dépendance ajoutée : [sharp](https://sharp.pixelplumbing.com/) 0.35.6 (Apache-2.0, binaires précompilés, gratuit). Installer avec `npm ci --ignore-scripts --no-audit --no-fund` dans `backend/media` : le binaire libvips arrive par les paquets `@img/sharp-*` de npm, sans script d'installation. Le logo est livré dans `backend/media/assets/` ; aucune police n'est nécessaire. Variable facultative `BCR_GUEST_URLS_PER_MINUTE` (défaut 600) : plafond global des liens invités par minute et par processus. Mémoire bornée : cache libvips désactivé, un fil de calcul par image, une passe à la fois par processus.

## Vérification

1. Après 11, appliquer [12](../db/backend/12_media_processing.sql) en une transaction. Elle refuse une seconde installation. Le [retrait](../db/rollback/12_media_processing.down.sql) refuse tout nom de crédit, refus ou trace de traitement, puis restaure les fonctions de 11.
2. Exécuter [les essais 12](../db/tests/12_media_processing.sql) sur base vide, attendre `bcr_media_12 = OK`. Rejouer 11, 10 et 08 : 08 et 11 choisissent un nom de crédit et déclarent une vignette quand 12 est installée.
3. Appliquer [13](../db/backend/13_media_public.sql) après 12 ; elle refuse une seconde installation. Son [retrait](../db/rollback/13_media_public.down.sql) supprime la vue invité et rétablit l'obligation du nom de crédit, sans condition de données. Exécuter [les essais 13](../db/tests/13_media_public.sql) (`bcr_media_13 = OK`) ; les essais 12 sautent la vérification `credit_required` quand 13 est installée.
4. `node --test backend/media/media.test.mjs backend/media/processing.test.mjs backend/analytics/performance.test.mjs` depuis la racine.

## Limites

- Le service média n'est pas hébergé. Aucun traitement réel n'a eu lieu sur Storage : les essais Node utilisent de vraies images générées en mémoire et des réponses Supabase simulées.
- Le lancement en arrière-plan suppose un processus qui reste actif après la réponse. Sur un hébergement sans état, planifier `node server.mjs process`.
- Exemples de rendu du logo vérifiés sur fond clair et sombre avec des images de synthèse. Contrôler une vraie photo lors du premier déploiement.
- Le plafond invité est global et par processus : la passerelle ou l'hébergeur doit aussi limiter par adresse IP avant l'ouverture.
- Un lien invité reste valable 60 secondes et peut être partagé pendant ce délai, comme pour un membre.
- Pas de cas « photo de joueur » dans les essais 13 : l'annuaire du staging est vide. La règle est la même que celle de `bcr_media_access_v1`, déjà testée.
- Une photo refusée occupe sa place de quota jusqu'à sa suppression par l'auteur.
- Il n'existe pas de galerie publique par photographe (décision du 2026-12-15, à revoir si besoin).
