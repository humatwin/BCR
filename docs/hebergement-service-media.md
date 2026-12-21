# Héberger le service média sur Google Cloud Run (staging)

Choix du propriétaire, 2026-12-21 : **Google Cloud Run**. Le service a besoin de `sharp` (filigrane, aperçus, téléchargement sans filigrane des photos achetées), qui ne tourne ni dans Supabase Edge Functions ni dans un Worker Cloudflare. Cloud Run se met en veille sans trafic et reste dans le palier gratuit au volume actuel ([tarifs](https://cloud.google.com/run/pricing)).

## Ce qui est prêt dans le dépôt

- [`backend/Dockerfile`](../backend/Dockerfile) : image Node 24 avec seulement les dépendances de production, sans tests ni `.env` ([`.dockerignore`](../backend/.dockerignore)). L'image tourne sous l'utilisateur `node`, pas `root`. Contexte de construction : le dossier `backend/`. Le Dockerfile n'utilise aucune option propre à BuildKit, car Cloud Build construit avec l'ancien moteur (`RUN --mount` y échoue).
- [`backend/media/server.mjs`](../backend/media/server.mjs) : `listenAddress()` lit `BCR_MEDIA_PORT` ou `PORT` (fourni par Cloud Run) et `BCR_MEDIA_HOST`. L'image fixe `BCR_MEDIA_HOST=0.0.0.0`, et la valeur par défaut hors conteneur reste `127.0.0.1`. Les autres valeurs sont refusées.
- Vérifié en local le 2026-12-21 : l'image se construit et écoute sur `PORT` sous l'utilisateur `node`. Sans session, `bcr_photo_download_v1` répond 401 `session_required`. `renderClean` produit un JPEG 4000 × 3000 sans EXIF. 53/53 tests du service média.

## Étapes pour le propriétaire (une seule fois)

Aucune clé ne doit passer par le chat.

0. Fusionner la PR 39 dans `dev/backend`, car Cloud Run déploiera cette branche.
1. Sur [console.cloud.google.com](https://console.cloud.google.com), créer un projet `bcr-staging` et lui associer un compte de facturation (carte demandée par Google, palier gratuit).
2. Dans **Facturation › Budgets et alertes**, créer un budget de 5 $ avec alertes à 50 %, 90 % et 100 %.
3. Dans **Secret Manager** (activer l'API si demandé), créer le secret `bcr-storage-secret` avec la clé secrète Supabase **staging**. On la trouve dans Supabase › Project Settings › API Keys, sous la forme `sb_secret_…`.
4. Dans **Cloud Run › Déployer un conteneur › Service**, choisir **Déployer en continu depuis un dépôt**, puis **Configurer avec Cloud Build** :
   - fournisseur GitHub, dépôt `humatwin/bcr` (autoriser l'application Google Cloud Build sur ce dépôt) ;
   - branche `^dev/backend$`, type de build **Dockerfile**, emplacement de la source `/backend/Dockerfile`.
5. Réglages du service :
   - nom `bcr-media`, région `northamerica-northeast1` (Montréal) ;
   - authentification : **Autoriser l'accès public**, car le service vérifie lui-même la session Supabase de chaque appel ;
   - instances minimum 0, maximum 2. Le maximum plafonne le coût ;
   - mémoire 1 Gio, 1 processeur, délai de requête 60 s.
   - Le compte de service de la révision (par défaut `<numéro>-compute@developer.gserviceaccount.com`) doit avoir le rôle **Accesseur de secrets Secret Manager** sur `bcr-storage-secret` : Secret Manager › `bcr-storage-secret` › Autorisations › Accorder l'accès.
6. Sous **Conteneurs › Variables et secrets** :
   - variable `BCR_SUPABASE_URL` = `https://tfhofsevbgrdeypryuqk.supabase.co` ;
   - variable `BCR_PUBLISHABLE_KEY` = la clé publiable staging (`sb_publishable_…`, non secrète) ;
   - **référence de secret** `BCR_STORAGE_SECRET` → `bcr-storage-secret`, version `latest`.
7. Créer le service, puis envoyer à Claude l'adresse `https://bcr-media-….run.app`. Cette adresse n'est pas secrète.

## Déploiement (2026-12-21)

Service `bcr-media` en ligne : `https://bcr-media-471983012835.northamerica-northeast1.run.app` (Montréal), déployé en continu depuis `dev/backend`. Le premier essai a échoué pour deux raisons : `RUN --mount` n'est pas reconnu par Cloud Build (corrigé, PR 40), et le compte de service n'avait pas accès au secret (rôle accordé par le propriétaire).

Essai réel sur staging, 2026-12-21 :
- Sans session : 401 `session_required`.
- Photographe fictif : original JPEG 1600 × 1200 avec EXIF déposé dans `bcr-originals` par la vraie politique RLS (`may_insert_original`).
- Acheteur payé : 200, `image/jpeg`, `attachment; filename="bcr-3c411d14.jpg"`, 1600 × 1200, **sans EXIF**.
- Auteur : 200, même fichier.
- Compte sans achat : 402 `purchase_required`.

Le fichier binaire ne peut pas passer par l'extension `http` de Postgres. L'essai a donc utilisé une fonction Edge temporaire, `bcr-e2e-media` (code dans [`tools/e2e/bcr-e2e-media.ts`](../tools/e2e/bcr-e2e-media.ts)). Après l'essai, elle a effacé l'original fictif, puis a été neutralisée : elle répond 410 à tout. Le propriétaire peut la supprimer dans le tableau de bord Supabase. Les données fictives ont été retirées, sauf le photographe bloqué lié au contrat en lecture seule.

## Traitement automatique des photos déposées (migration 48, 2026-12-21)

Choix du propriétaire : « Supabase réveille Cloud Run ». Pas de Cloud Scheduler ni de job Cloud Run.

- Sur Cloud Run, le processeur est coupé dès que la réponse est envoyée. Le service détecte `K_SERVICE` (variable fournie par Cloud Run) et ne lance donc plus le traitement en arrière-plan après `bcr_media_confirm_v1`. En local, rien ne change.
- Nouvelle route `POST /bcr_media_process_v1`, sans corps ni session. Elle ne fait que vider la file déjà en base (`bcr_media_claim_v1` avec la clé serveur), par lots de 3, pendant 40 s au plus, et répond `{"ok":true}` après la passe pour que Cloud Run garde le processeur. Une passe à la fois. Un second réveil dans les 5 s reçoit 429. Elle ne renvoie aucun identifiant ni compteur. Le journal Cloud Run garde `bcr.media.process` pour chaque photo.
- Migration [48](../db/backend/48_media_process_wake.sql) sur staging (`bcr_media_process_wake_v1`) : tâche pg_cron `bcr-staging-media-process` chaque minute. La fonction `bcr_app.media_process_wake()` n'appelle Cloud Run **que si une photo attend** (même condition que la file, index partiel `media_processing`). File vide : aucun appel réseau, aucun réveil, aucun coût.
- Réglage dans `bcr_app.media_process_settings` (une ligne, sans droit client) : `enabled`, `service_url`, et pour le suivi `last_wake_at` et `last_status` (`http_200`, `http_429`, `network_error`…). Suspendre : `update bcr_app.media_process_settings set enabled=false;`.
- Reprise manuelle toujours possible : `node media/server.mjs process`.

Le nouveau code n'est en ligne qu'après la fusion de la PR dans `dev/backend` (déploiement continu). Avant cela, un réveil reçoit 400 du service actuel, sans effet.

## CORS

L'image autorise `https://bcrapp.ca` (variable `BCR_MEDIA_ORIGINS` du Dockerfile, ajoutée le 2026-12-21 avec l'accord du propriétaire pour le téléchargement des photos achetées depuis le site). Sans cette variable, aucune origine n'est autorisée. Pour changer la liste, poser `BCR_MEDIA_ORIGINS` dans Cloud Run (origines HTTPS exactes, séparées par des virgules) : elle remplace celle de l'image. Les autres valeurs sont ignorées.

## Ensuite

- Brancher l'adresse dans l'app iPhone (`BCR_MEDIA_URL`, dans `dev/frontend`) : à faire avec l'accord du propriétaire, le frontend n'est pas dans le périmètre backend.

Non couvert ici : les commandes vidéo (`clips`, `sources`) tournent sur la machine qui reçoit les enregistrements, pas sur Cloud Run. Les notifications (`notify`) ont besoin de la clé Apple, à traiter à part.
