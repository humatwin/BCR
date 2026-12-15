# Étape 3/20 • Stockage privé des photos

## Périmètre

Projet Supabase de staging `tfhofsevbgrdeypryuqk`. Les deux conteneurs privés et la migration 08 sont installés. Le service Node est fourni et testé localement. Il reste à l'héberger et à effectuer un transfert avec une vraie session autorisée. Aucun déploiement HTTP, compte réel, contrat publié ou coût supplémentaire.

| Usage | Autorisation de dépôt | Destination | Version accessible |
| --- | --- | --- | --- |
| `avatar` | Compte athlète connecté | Sa propre photo de profil, jamais un autre joueur | Avatar optimisé pour affichage |
| `cover` | Compte athlète connecté | Sa propre couverture | Couverture optimisée pour affichage |
| `portfolio` | Photographe avec contrat courant accepté | Sa propre galerie | Photo avec filigrane |
| `player` | Photographe avec contrat courant accepté | Proposition sur un profil joueur public existant | Photo avec filigrane |
| Vidéo | Aucun dépôt utilisateur | Flux d'analyse interne des lives | Aucune vidéo source conservée dans BCR |

Le rôle parent, entraîneur ou administrateur seul ne donne aucun droit de dépôt. Un compte multirôle peut utiliser ses propres rôles admissibles. Le changement de mode ne permet pas de contourner les permissions. Le contrat en vigueur est contrôlé à la réservation, au transfert et à la confirmation. La personne qui a déposé une photo peut encore la retirer après un changement de contrat.

Un dépôt ne publie rien. Avant publication, l'auteur seul peut demander la version prête. La future publication devra vérifier toutes les autorisations, notamment pour les mineurs. Le retrait de visibilité de la fiche bloque les nouvelles lectures par les autres comptes. Une fois publiée, une version filigranée est téléchargeable gratuitement par les comptes connectés autorisés. Aucune URL d'original n'est délivrée, même à l'auteur. L'avatar et la couverture sont destinés à l'affichage, sans bouton ni lien de téléchargement dédié. Une image affichée peut toujours être copiée.

## Infrastructure et plafonds de test

| Conteneur privé | Types MIME | Maximum par fichier | Chemin généré |
| --- | --- | --- | --- |
| `bcr-originals` | image/jpeg, image/png, image/webp | 20 Mio | `<media_id>/source` |
| `bcr-previews` | image/webp, image/jpeg | 5 Mio | `<media_id>/avatar`, `<media_id>/cover` ou `<media_id>/watermarked` |

L'accès public et le versionnement sont désactivés sur les deux conteneurs. Une seule politique autorise l'insertion d'un original par la session qui l'a réservé. Aucune lecture directe, écriture des variantes, substitution de fichier ou suppression directe par un client. Une clé opaque ne vaut jamais permission. L'application utilise les [liens signés de Supabase Storage](https://supabase.com/docs/reference/javascript/storage-from-createsignedurl) avec son [CDN standard](https://supabase.com/docs/guides/storage/cdn/fundamentals).

Les limites de départ sont ajustables dans `bcr_app.storage_limits`. Un avatar et une couverture par athlète, dix photos de galerie par photographe toutes cibles confondues, 32 réservations ou photos au total. À pleine capacité cela représente au maximum 800 Mio pour les paires original et dérivé, sans compter des transferts temporaires ou d'autres usages de l'organisation. Ces seuils de staging ne constituent pas des forfaits commerciaux. Pas de quota vidéo utilisateur. La réservation expire au bout d'une heure. Les appels applicatifs SQL sont limités à 120 par compte et par minute. L'hôte devra limiter aussi les requêtes par IP et surveiller les transferts et le stockage avant ouverture. Les liens expirent après 60 secondes par défaut.

L'analyse d'un live utilise `consumeLiveForAnalysis(source, analyzer, signal)`. Le flux et le consommateur sont fermés après succès, interruption ou erreur. Aucun fichier local, objet vidéo ou route d'import vidéo dans ce module. La source et le consommateur internes devront eux aussi respecter l'absence d'archivage. Les futures tâches d'analyse et la création des moments forts sont distinctes et restent aux étapes 12 et 13.

## Service de confiance

Node 22 ou plus récent. Depuis `backend/media`, installer avec `npm ci --ignore-scripts --no-audit --no-fund` puis exécuter `npm test`. Pour une instance réelle, injecter depuis le gestionnaire de secrets du serveur les valeurs suivantes, sans les placer dans le dépôt.

| Variable | Utilisation |
| --- | --- |
| `BCR_SUPABASE_URL` | Origine HTTPS du projet de staging, sans barre finale |
| `BCR_PUBLISHABLE_KEY` | Clé publiable du même projet pour les RPC de l'utilisateur |
| `BCR_STORAGE_SECRET` | Clé secrète Supabase du même projet, exclusivement côté serveur. Elle dispose de droits étendus. Ne jamais la transmettre au frontend. |
| `BCR_MEDIA_PORT` | Port local disponible pour le serveur de test |

Lancer `node server.mjs` sur la boucle locale ou utiliser `createMediaService().handle(request)` depuis l'hôte backend. Pour un déploiement, protéger par HTTPS et limiter les origines au niveau de la passerelle. Ne jamais journaliser d'en-tête d'autorisation, de lien signé ou de fichier. Le service journalise uniquement l'opération, le succès et le code d'erreur. Les clients transmettent un JWT Supabase avec `Authorization: Bearer <JWT>` et `Content-Type: application/json`. Tous les chemins ci-dessous sont des requêtes POST du service Node. Les données binaires vont directement à Storage.

### 1. Réserver un emplacement

`POST /bcr_media_upload_v1` avec l'un des corps suivants, illustrés séparément.

```json
{"p_use":"avatar","p_mime":"image/png","p_bytes":123456}
```

```json
{"p_use":"portfolio","p_mime":"image/jpeg","p_bytes":123456,"p_sha256":"<empreinte SHA-256 hexadécimale minuscule>"}
```

```json
{"p_use":"player","p_player":"BCR-00000000-0000-4000-a000-000000000001","p_mime":"image/jpeg","p_bytes":123456,"p_sha256":"<empreinte SHA-256 hexadécimale minuscule>"}
```

Depuis l'[étape 6](etape-06-photos.md), `p_sha256` est obligatoire pour `portfolio` et `player`. Un doublon répond HTTP 409 `duplicate_photo`.

Exemple de réponse pour le premier cas, identifiants fictifs

```json
{
  "ok":true,
  "media_id":"00000000-0000-4000-a000-000000000008",
  "bucket":"bcr-originals",
  "path":"00000000-0000-4000-a000-000000000008/source",
  "expires_at":"2026-12-14T21:00:00Z",
  "tus":{
    "endpoint":"https://tfhofsevbgrdeypryuqk.storage.supabase.co/storage/v1/upload/resumable",
    "chunkSize":6291456,
    "removeFingerprintOnSuccess":true,
    "metadata":{"bucketName":"bcr-originals","objectName":"00000000-0000-4000-a000-000000000008/source","contentType":"image/png"}
  }
}
```

Envoyer le fichier avec le client Supabase de la même session, le type réservé et `upsert:false`. Pour le [transfert reprenable TUS](https://supabase.com/docs/guides/storage/uploads/resumable-uploads), utiliser les options `tus` de la réponse avec l'en-tête d'autorisation de l'utilisateur, sans remplacement. En cas d'interruption, reprendre le transfert de la même réservation et de ce même fichier avant expiration. Ne pas créer une deuxième réservation. Le client assure la persistance du suivi TUS par compte et fichier. Ne jamais transmettre la clé secrète.

### 2. Confirmer la réception

`POST /bcr_media_confirm_v1`

```json
{"p_media":"00000000-0000-4000-a000-000000000008"}
```

Réponse après vérification du propriétaire Storage, de la taille et du type déclaré

```json
{"ok":true,"state":"uploaded"}
```

La confirmation est rejouable. L'original reste isolé. À l'étape 7, le traitement de confiance devra décoder et valider l'image avec des limites de résolution, retirer les métadonnées sensibles, produire une version optimisée et vérifier le filigrane pour les galeries. Les métadonnées MIME seules ne prouvent pas la validité du contenu. Le traitement écrira la variante sans écrasement puis appellera la RPC réservée au serveur `bcr_media_ready_v1(p_media,p_variant)` avec `avatar`, `cover` ou `watermarked`. Il devra nettoyer sa sortie si une suppression simultanée invalide la photo. Ce jalon n'implémente ni le rendu ni la publication. Réalisé à l'[étape 7](etape-07-traitement.md) : les versions sont réécrites aux mêmes chemins lors d'une reprise et retirées si la photo a disparu entre-temps. En leur absence, aucun aperçu artificiel, lien de secours ou original ne sera servi.

### 3. Demander une version autorisée

`POST /bcr_media_url_v1` avec `p_download:false` pour afficher ou `true` pour télécharger une photo filigranée.

```json
{"p_media":"00000000-0000-4000-a000-000000000008","p_download":true}
```

Exemple après traitement et contrôle d'accès

```json
{"ok":true,"url":"https://…/bcr-previews/…/watermarked?token=…","expires_in":60}
```

Le service demande d'abord le chemin à la RPC `bcr_media_access_v1` avec le JWT utilisateur. Seul le chemin validé est signé. Ne pas mettre en cache la réponse JSON. Un lien déjà émis peut rester utilisable jusqu'à expiration. Un fichier déjà téléchargé ne peut pas être rappelé.

### 4. Supprimer définitivement

`POST /bcr_media_delete_v1`

```json
{"p_media":"00000000-0000-4000-a000-000000000008","p_confirm":false}
```

Réponse HTTP 409 sans changement

```json
{"ok":false,"code":"confirm_deletion","message":{"fr":"Supprimer définitivement cette photo et toutes ses versions ? Cette action est irréversible.","en":"Permanently delete this photo and all its versions? This cannot be undone."}}
```

Afficher l'avertissement. Sur confirmation explicite uniquement, renvoyer le même corps avec `p_confirm:true`. Réponse après retrait des deux fichiers et des références associées

```json
{"ok":true,"state":"deleted"}
```

Aucune corbeille. Pour changer d'avatar ou de couverture, retirer explicitement le média précédent avant le nouveau dépôt. En cas d'échec partiel, HTTP 202 `cleanup_pending` signifie que le média est masqué et que la suppression physique reste à terminer. Réessayer avec le même identifiant ou exécuter en interne `node server.mjs cleanup`. Cette commande traite au plus vingt suppressions et réservations expirées par appel. Examiner les échecs et répéter jusqu'à épuisement. Aucun cron activé en staging. Les places restent comptées jusqu'à la purge. Seul le serveur peut appeler `bcr_media_cleanup_v1` et `bcr_media_purge_v1`. Ne pas appeler la RPC SQL de suppression seule depuis le frontend.

### Refus et tests manuels

Vérifier le statut HTTP et `ok`. Les refus comportent un code et un message français et anglais. `invalid_input` ou `upload_mismatch` renvoient 400, `session_required` 401, `role_denied` 403, `storage_quota` 409, `rate_limited` 429 et `media_unavailable` 503.

1. Dans le tableau de bord staging, vérifier les deux conteneurs privés, les formats, les plafonds et l'unique politique INSERT. La suite [08_storage.sql](../db/tests/08_storage.sql) doit retourner `bcr_storage_08 = OK` puis annuler ses données. Uniquement sur staging vide et isolé.
2. Lancer les dix tests Node. Le test HTTP écoute sur un port local temporaire. Les requêtes sortantes du SDK sont simulées. Les tests SQL utilisent la vraie politique sur une table de test transactionnelle. Les métadonnées de fichiers présents sont simulées et restaurées par rollback.
3. Pour les essais réels ultérieurs, utiliser un compte de test autorisé, un fichier neutre et la configuration de staging. Réserver un avatar, interrompre et reprendre son transfert, confirmer deux fois. Vérifier que la consultation de l'original, l'écriture d'un aperçu, une autre session sans droit et une vidéo sont refusées. Le parcours photographe exige un contrat de test dans un environnement dédié.
4. Après intégration du traitement d'image, contrôler le rendu, le filigrane, l'expiration et le refus d'une photo privée depuis un autre compte. Vérifier que l'original ne figure dans aucune réponse de téléchargement.
5. Annuler une suppression, vérifier la présence du fichier, puis confirmer et vérifier l'absence des deux objets et des métadonnées. Tester la reprise après erreur partielle.

## Installation et retrait

Sur un environnement isolé à 07, créer les deux conteneurs ci-dessus via Storage. Contrôler que les tables du fournisseur sont protégées et qu'aucune politique antérieure n'existe. Installer [08](../db/backend/08_storage.sql) une fois dans une transaction. Ne pas rejouer en staging. Le [retrait](../db/rollback/08_storage.down.sql) exige l'arrêt des transferts et refuse toute photo ou tout objet restant. Il laisse les conteneurs vides et privés. Ne [jamais effacer directement les objets par SQL](https://supabase.com/docs/guides/storage/schema/design).
