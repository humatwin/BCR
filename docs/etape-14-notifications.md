# Étape 14/20 • Notifications

La migration [21](../db/backend/21_notifications.sql) ajoute une boîte de réception dans l'app, des préférences par catégorie et par canal, l'enregistrement des iPhone et une file d'envoi rejouable. Le module [notify.mjs](../backend/media/notify.mjs) du service média envoie les push directement à Apple (APNs) et prépare les courriels. Aucun cron, webhook, fournisseur ni coût : l'envoi est une commande (`node server.mjs notify`), jamais planifiée dans cette étape.

## Décisions du propriétaire • 2026-12-16

Plan validé avec les cinq recommandations :

1. **Destinataire** : seulement le titulaire de la fiche concernée (lien de compétition courant ou profil amateur). Les favoris et abonnements viendront avec le social (étape 15).
2. **Événements** : photo publiée où il est identifié ; moment fort diffusé (branché mais muet jusqu'au consentement de l'étape 17) ; changement de cote après l'actualisation, une seule notification qui regroupe fiches et disciplines ; décision sur un signalement de match ou sur un dossier d'association (promis à l'étape 8).
3. **Push** : directement par Apple (APNs, HTTP/2, jeton JWT ES256 signé avec la clé .p8), sans Firebase. Un vrai essai exige le compte Apple Developer et la clé, non configurés.
4. **Courriel** : désactivé par défaut, activable par catégorie, lien de désabonnement (loi canadienne anti-pourriel). Pilote « journal seulement » : rien ne part. Le fournisseur (Resend envisagé, gratuit jusqu'à 3 000 par mois) sera choisi avec l'accord du propriétaire.
5. **Confort** : aucun push entre 22 h et 8 h (heure de Montréal), envoi reporté à 8 h ; photos regroupées par fenêtre d'une heure ; textes sans nom d'autrui, de tournoi ni de lieu, ce qui protège aussi les mineurs sur l'écran verrouillé.

## Parcours

```
Fait (déclencheur ou appel)                 bcr_app.notify / notify_photo / notify_highlight
   photo publiée, nom ajouté après coup         ├─ boîte de réception (notifications), visible tout de suite
   moment fort devenu diffusable                ├─ clé de doublon (notification_keys) : un fait = une fois
   bcr_notify_ratings_v1 après l'actualisation  └─ envois (notification_deliveries) selon les préférences
   décision sur signalement ou dossier                push : après la fenêtre et hors silence ; courriel : aussitôt
                                                    ↓
node server.mjs notify      bcr_notify_claim_v1  → clôt ce qui n'a plus d'objet (lu, retiré, préférence, appareil)
                            APNs / courriel      → bcr_notify_result_v1 (sent, retry, failed, skipped)
node server.mjs notify-cleanup                   → bcr_notifications_cleanup_v1 (90 jours)
```

Les fonctions déjà publiées ne sont pas modifiées. Les faits sont captés par des déclencheurs sur `media_files` (publication), `media_players` (nom ajouté), `highlights`, `highlight_players`, `video_clips` (extrait prêt), `match_reports` (décision) et `profile_reviews` (décision). Une erreur de notification est journalisée (`bcr.notify.trigger_failed`) puis ignorée : elle ne bloque jamais l'action d'origine.

## Règles

- **Titulaire** : `bcr_app.notification_owners` lit `current_links` (lien dont le courriel correspond encore) et `amateur_profiles`. Un compte sans inscription BCR ou suspendu ne reçoit rien. Le photographe qui s'identifie lui-même n'est pas notifié.
- **Doublons** : un même fait (photo et fiche, moment et fiche, signalement, décision d'association) ne notifie qu'une fois, même dépublié puis republié. Les clés sont gardées un an.
- **Photos regroupées** : la première photo ouvre une notification avec une fenêtre d'une heure ; les suivantes s'y ajoutent (compte, 20 identifiants au plus). Le push part à la fin de la fenêtre et annonce le nombre de photos **encore visibles** à ce moment (une photo dépubliée ou un nom retiré ne comptent plus ; à zéro, rien ne part).
- **Moments forts** : `bcr_app.notify_highlight` ne fait rien tant que `bcr_app.highlight_visible` est faux, donc jusqu'à l'étape 17. L'étape 17 devra appeler `bcr_app.notify_highlight(clip)` pour chaque moment rendu diffusable par un nouveau consentement (un consentement n'est pas un des déclencheurs ci-dessus). Un moment suspendu avant l'envoi n'est pas poussé.
- **Cote** : `bcr_notify_ratings_v1` (administrateur ou clé de service) compare la cote publiée v2 arrondie à l'entier, par fiche et discipline, avec la dernière valeur notifiée (`notification_rating_marks`). Le **premier appel mémorise sans notifier**, pour ne pas inonder les comptes au lancement. Ensuite, une notification par compte : « Simple 1550 (+18) · Double 1490 (nouvelle) ». Rejouable : un second appel ne trouve rien. Elle ne remplace pas `bcr_stats.refresh_v1` : l'appeler juste après l'actualisation.
- **Silence** : 22 h à 8 h, fuseau `America/Toronto` (Montréal), changements d'heure compris. Le push est reporté, le courriel non.
- **Lu dans l'app** : un push pas encore parti n'est plus envoyé (`already_read`).
- **Préférences** : push actif et courriel inactif par défaut, par catégorie (`photo`, `highlight`, `rating`, `account`). Couper un canal annule ses envois en attente ; le rallumer ne vaut que pour les prochains faits.
- **Appareils** : le jeton APNs (hexadécimal) suit le dernier compte connecté sur l'iPhone. Dix appareils actifs au plus par compte ; au-delà, le moins récemment vu est désactivé. Un jeton refusé définitivement par Apple (410, `BadDeviceToken`, `Unregistered`, `DeviceTokenNotForTopic`) est désactivé.
- **Reprises** : `retry` replanifie à 2, 4, 8, 16 minutes (hors silence pour le push) ; au 5e essai, l'envoi échoue. Un envoi réservé depuis 15 minutes sans résultat (service arrêté) est repris.
- **Conservation** : notifications et envois 90 jours, clés de doublon un an, appareils désactivés 90 jours.
- **Journaux** : catégorie, canal, état et code seulement. Jamais de jeton d'appareil, d'adresse, de nom ni de contenu.

Réglages modifiables sans migration dans `bcr_app.notification_limits` : fenêtre photo, heures de silence, essais, conservation, appareils, appels par minute.

## Contrats

Transport : `POST /rest/v1/rpc/<nom>` avec la clé publiable ; `Authorization: Bearer <JWT>` pour les fonctions du compte. Réponses `{ ok, ... }` ; erreurs `code` et `message.fr` / `message.en` (`session_required`, `onboarding_required`, `invalid_input`, `email_unavailable`, `rate_limited`, `role_denied`). 60 appels par minute et par compte.

### Compte (authenticated)

#### `bcr_notification_device_v1(p_token, p_environment='production', p_enabled=true)`

À appeler au lancement après `registerForRemoteNotifications` (jeton en hexadécimal, `sandbox` pour une version de développement Xcode), et avec `p_enabled=false` avant la déconnexion.

```json
// bcr_notification_device_v1({ "p_token": "a3f1…(64 hex)", "p_environment": "production" })
{ "ok": true, "enabled": true, "devices": 1 }
// jeton mal formé
{ "ok": false, "code": "invalid_input", "message": { "fr": "Vérifie les renseignements fournis.", "en": "Check the information provided." } }
```

#### `bcr_notification_settings_v1()` et `bcr_notification_settings_set_v1(p_category, p_push, p_email)`

```json
// bcr_notification_settings_v1()
{ "ok": true, "devices": 1, "email_available": true,
  "quiet_hours": { "start": 22, "end": 8, "time_zone": "America/Toronto" },
  "categories": [
    { "code": "photo", "fr": "Photos de toi", "en": "Photos of you", "push": true, "email": false },
    { "code": "highlight", "fr": "Moments forts", "en": "Highlights", "push": true, "email": false },
    { "code": "rating", "fr": "Cote BCR", "en": "BCR rating", "push": true, "email": false },
    { "code": "account", "fr": "Mon compte et ma fiche", "en": "My account and profile", "push": true, "email": false } ] }
// bcr_notification_settings_set_v1({ "p_category": "rating", "p_email": true })   (p_push absent : inchangé)
{ "ok": true, "code": "rating", "fr": "Cote BCR", "en": "BCR rating", "push": true, "email": true }
```

#### `bcr_notifications_v1(p_limit=20, p_before, p_before_id)` — boîte de réception

Du plus récent au plus ancien, 1 à 50 par page. Recopier `next.before` et `next.before_id` pour la page suivante.

```json
{ "ok": true, "unread": 3,
  "items": [
    { "id": "5d0e…", "category": { "code": "rating", "fr": "Cote BCR", "en": "BCR rating" },
      "title": { "fr": "Ta cote BCR a changé", "en": "Your BCR rating changed" },
      "body": { "fr": "Simple 1550 (+18) · Double 1490 (nouvelle)", "en": "Singles 1550 (+18) · Doubles 1490 (new)" },
      "data": { "changes": [ { "player": "BCR-…", "pool": "singles", "before": 1532, "after": 1550, "provisional": true },
                             { "player": "BCR-…", "pool": "doubles", "before": null, "after": 1490, "provisional": true } ] },
      "created_at": "2026-12-16T15:02:11Z", "read": false },
    { "id": "9a41…", "category": { "code": "photo", "fr": "Photos de toi", "en": "Photos of you" },
      "title": { "fr": "Nouvelles photos", "en": "New photos" },
      "body": { "fr": "2 nouvelles photos de toi ont été publiées.", "en": "2 new photos of you were published." },
      "data": { "count": 2, "media": ["…", "…"], "players": ["BCR-…"] }, "created_at": "…", "read": false } ],
  "next": { "before": "2026-12-16T14:10:00Z", "before_id": "9a41…" } }
```

`data` sert à la navigation : `photo` → fiche (`players`) et photos (`media`, à afficher par `bcr_player_media_v1` et le service média) ; `highlight` → `clip` (`bcr_highlight_v1`) ; `rating` → fiche et discipline ; `account` → `kind` `match_report` (`report_id`, `status`, `event`, `day`, `match`, voir `bcr_my_match_reports_v1`) ou `profile_review` (`decision` `approve`/`reject`/`detach`, `player`). Le texte est rendu à la lecture dans les deux langues ; le compte de photos de la boîte est celui du dépôt, le push donne le compte au moment de l'envoi.

#### `bcr_notifications_read_v1(p_ids)` — marquer comme lu

Une liste de 1 à 100 identifiants, ou rien pour tout marquer. Les identifiants d'autrui sont ignorés.

```json
{ "ok": true, "marked": 1, "unread": 2 }
```

### Désabonnement (anon, authenticated)

`bcr_notification_unsubscribe_v1(p_token, p_category)` : page web du lien des courriels. Sans catégorie, coupe tous les courriels. Réponse identique pour un jeton inconnu (`{ "ok": true, "unsubscribed": true, "category": "rating" }`), pour ne rien révéler. Le push n'est pas touché.

### Service (clé de service uniquement)

| Fonction | Rôle |
| --- | --- |
| `bcr_notify_claim_v1(p_channels, p_limit)` | Réserve jusqu'à 200 envois dus des canaux demandés et clôt ceux qui n'ont plus d'objet. Chaque envoi : `id`, `channel`, `notification_id`, `category`, `locale`, `attempt`, `title`, `body` (dans la langue du compte), `badge` (non lus), puis `devices` (`token`, `environment`) ou `email` et `unsubscribe_token`, dans le même objet : un élément du tableau par envoi. |
| `bcr_notify_result_v1(p_delivery, p_outcome, p_code, p_invalid_tokens)` | `sent`, `retry`, `failed` ou `skipped`, code court (`apns_unavailable`, `apns_auth`, `apns_rejected`, `invalid_token`, `log_only`), jetons à désactiver. |
| `bcr_notify_ratings_v1()` | Également pour l'administrateur. `{ ok, seeded, changed, notifications }`. |
| `bcr_notifications_cleanup_v1()` | Purge. `{ ok, notifications, keys, devices }`. |

### Administration

`bcr_admin_notifications_v1(p_days=7)` : nombre de notifications créées par catégorie, envois par canal, état et code, envois dus, appareils actifs. Aucun contenu ni destinataire.

## Service d'envoi

```
cd backend/media
BCR_SUPABASE_URL=https://<projet>.supabase.co BCR_STORAGE_SECRET=sb_secret_… \
BCR_APNS_KEY_ID=… BCR_APNS_TEAM_ID=… BCR_APNS_TOPIC=<bundle id de l'app> BCR_APNS_KEY_FILE=/chemin/AuthKey.p8 \
BCR_EMAIL_DRIVER=log BCR_UNSUBSCRIBE_URL=https://<page de désabonnement> \
node server.mjs notify            # un lot de 50, puis arrêt
node server.mjs notify-cleanup    # purge à 90 jours
```

Sans variables APNs, le push n'est pas réservé ; sans `BCR_EMAIL_DRIVER`, le courriel non plus. Le seul pilote de courriel est `log`. La clé .p8 reste sur la machine du service, jamais dans Git. Le push contient le titre, le texte, le badge, la catégorie et l'identifiant de la notification (`apns-collapse-id`), rien d'autre. Code de sortie 1 si un envoi n'a pas pu être traité.

## Tests

- SQL : [db/tests/21_notifications.sql](../db/tests/21_notifications.sql), en entier dans une transaction annulée, avec des comptes, fiches, photos, extraits et cotes fictifs : heures de silence (hiver, été, changement d'heure), réglages et droits, appareils (normalisation, transfert, retrait, plafond), photos (avant publication, regroupement, republication, nom ajouté après coup, nom retiré, panne simulée sans blocage de la publication), file (rien de dû avant la fenêtre, réservation unique, résultat inconnu ou rejoué, nouvel essai, jeton refusé, sans appareil, reprise après 15 minutes, plafond d'essais, déjà lu), décisions (signalement sans doublon, dissociation, préférence coupée), cotes (refus d'un compte, premier passage silencieux, regroupement, compte suspendu ignoré, rejeu sans effet, textes), courriel (adresse, jeton de désabonnement, pilote journal, désabonnement anonyme), moments forts (muets sans consentement, une seule notification par titulaire, retrait avant l'envoi), boîte (curseur, lecture ciblée), suivi, purge, RLS.
- Node : [notify.test.mjs](../backend/media/notify.test.mjs), 9 tests sans réseau externe : jeton ES256 vérifié et renouvelé, configuration refusée, vraie requête HTTP/2 vers un faux serveur Apple local (chemin, en-têtes, contenu), serveur injoignable, appareils mixtes, réponses d'Apple (400, 403, 410, 429, 503), courriel bilingue et lien de désabonnement, entrées inattendues, clé lue depuis un fichier. `npm test` : 46 tests.

## Limites et suite

- Aucun push réel : il faut le compte Apple Developer, la clé .p8 (Keys › Apple Push Notifications service), l'identifiant d'équipe, le bundle id et la capacité Push Notifications dans l'app iPhone, puis un essai sur un vrai iPhone en `sandbox`.
- Aucun courriel réel : fournisseur à choisir avec l'accord du propriétaire, domaine d'envoi à authentifier (SPF, DKIM), page de désabonnement à héberger.
- Envoi non planifié : avant l'ouverture, lancer `notify` chaque minute et `notify-cleanup` chaque jour sur la machine du service, et `bcr_notify_ratings_v1` juste après chaque actualisation des statistiques.
- Pas de notification aux parents d'un mineur ni aux abonnés d'une fiche : étapes 15 et 17.
- Android non prévu (app iPhone seulement).
