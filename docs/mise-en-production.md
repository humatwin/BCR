# Mise en production du backend BCR • 2026-12-21

Autorisation : JN, 2026-12-21 17:40 UTC (« go je te laisse libre mets tout en mode production et prêt pour être publié sur App Store »). Cette autorisation lève, pour cette mise en production, la règle « jamais la production ».

Projet de production : Supabase `lzqcugneykyvfzttbjdm` (ca-central-1, plan gratuit : aucune sauvegarde automatique).
Clé publiable (non secrète) : `sb_publishable_5Em7s8uYnPwd5actc9zeOw_UTreCChA`.

## Avant l'installation

- **Dérive** : fonctions `bcr_actif` identiques à leur empreinte connue ; fonctions `bcr_sync` et colonnes `bcr_actif`/`bcr_sync` identiques au staging. Objets propres à la production conservés : schéma `bcr_sherbrooke`, `bcr_sync.console_devices`, `bcr_sync.stage`, `bcr_sync.search`, `public.bcr_console` et les tâches `bcr-qc-abc`, `bcr-actifs-bilan`, `bcr-ca-calendar`, `bcr-matchs-ca`, `bcr-identites`.
- **Sauvegarde** (migration `bcr_sauvegarde_20261221`) : schéma privé `bcr_sauvegarde_20261221` avec une copie des 18 tables `bcr_actif`/`bcr_sync`, la définition des 17 fonctions (`fonctions`) et les tâches pg_cron (`taches`). Comptes vérifiés égaux (ex. participations 30 838). À supprimer quand la production aura été validée quelques semaines.

## Installation

Installateur `bcr_deploy.install(p_path, p_sha256, p_edits)` : lit le fichier au commit `5b26e83` de `dev/backend` sur raw.githubusercontent.com, vérifie son SHA-256, applique des remplacements exacts (chacun doit apparaître une seule fois) puis l'exécute. Aucun fichier non vérifié n'est exécuté.

| Migration Supabase | Contenu |
| --- | --- |
| `bcr_deploy_installer` | installateur ci-dessus |
| `bcr_prod_01_05_statistiques` | 01 à 05 |
| `bcr_prod_06_18_comptes_profils_photos_classements` | 06 à 18 ; compartiments `bcr-originals` et `bcr-previews` créés avant 08 |
| `bcr_prod_historique_19_35_contenus` | `historique.sql`, puis 19 à 35 ; `bcr_sync.history_purge()` retirée (jamais de purge en production) ; 36 non installée (tâches du staging) |
| `bcr_prod_37_48_tableaux_live_journal_vente` | 37 à 48 ; aucune tâche `bcr-staging-*` ; réglage de réveil Cloud Run (48) ajouté le 2026-12-22, une fois le service de production en ligne |
| `bcr_prod_50_51_invites_site_fluidite` | 50, 49, 51 ; commandes Checkout `cs_test_` ou `cs_live_` ; commission 11 % |
| `bcr_prod_52_suppression_compte` | 52, le 2026-12-22 : adresse de production et tâche `bcr-account-cleanup` ([guide](suppression-compte.md)) |
| `bcr_prod_reprise_historique_lancement` | `history_start('2025-08-01')` et tâche temporaire `bcr-reprise-historique` (`history_step(40)` chaque minute) |
| `bcr_prod_taches_planifiees` | `bcr-stats` (*/15), `bcr-journal` (*/5), `bcr-upcoming-14d` (10 h 50 UTC) |
| `bcr_prod_57_etiquettes_association` | 57, le 2026-12-22 : association d'une fiche malgré une étiquette `[Q]` (accord de JN) |
| `bcr_prod_58_session_et_photos_de_profil` | 58, le 2026-12-25 : session vérifiée au passage vers le site, photo du titulaire actuel seulement (accord de JN) |

Comparaison au staging après installation : colonnes (831), index (223), politiques (5), déclencheurs (28) et vues (17) identiques ; fonctions identiques hors commentaires et espaces, à l'exception des objets propres à la production.

## Fonctions Edge (production, `verify_jwt` désactivé, contrôles dans le code)

| Fonction | Source | État |
| --- | --- | --- |
| `bcr-stripe` | `supabase/functions/bcr-stripe` (accepte staging et production ; clé `sk_live_` seulement en production) | 503 `configuration` tant que `STRIPE_SECRET_KEY` et les secrets de webhook ne sont pas posés |
| `bcr-media` | `supabase/functions/bcr-media` | répond (moment fort inconnu : 404) |
| `bcr-account-cleanup` | `supabase/functions/bcr-account-cleanup` | en ligne depuis le 2026-12-22 ; sans clé Stripe, seuls les fichiers sont traités |
| `bcr-handoff` | `dev/frontend`, avec `allowedBase` de production et origines `https://bcrapp.ca`, `https://www.bcrapp.ca`, site ChatGPT | répond (code invalide : 400) |
| `bcr-web` | `supabase/functions/bcr-web` (reprise du code du site déployé sur staging, adapté : production seulement, site principal `https://bcrapp.ca`, abonnement en mode live si la clé est live, service média lu dans le secret `BCR_MEDIA_SERVICE`, jamais celui du staging) | galerie 200 ; médias reliés à `bcr-media-prod` depuis le 2026-12-22 (`BCR_MEDIA_SERVICE` posé) ; paiements 503 tant que Stripe n'est pas configuré |

### Stripe de production (vérifié le 2026-12-22)

Compte live `acct_1Uosr4RfzQxA7Xfw`. Deux destinations créées par Claude et actives, vers `https://lzqcugneykyvfzttbjdm.supabase.co/functions/v1/bcr-stripe/webhook` :

| Destination | Événements (comptes connectés) | Secret Supabase |
| --- | --- | --- |
| `we_1UpRyVRfzQxA7Xfw9OzZ5Ho5`, « BCR Photos production : paiements des photographes (Connect) », API `2026-12-16.endive` | `checkout.session.completed`, `.async_payment_succeeded`, `.async_payment_failed`, `.expired`, `charge.refunded`, `charge.dispute.created` | `STRIPE_WEBHOOK_SECRET` |
| `ed_61Vypw0Aeps9HacdC16VyGoRS1A8iFBQnX9d6I2M4BLs`, « BCR Photos production - comptes photographes », v2 thin | `v2.core.account[requirements].updated`, `v2.core.account[configuration.merchant].capability_status_updated` | `STRIPE_WEBHOOK_SECRET_V2` |

État avant la première vente :

- **compte BCR activé** (relu le 2026-12-22) : paiements et virements permis, virements en mode manuel. le formulaire de Stripe sur le modèle d'affaires est envoyé, réponse attendue (échéance du 2027-01-05) ;
- ~~secrets Stripe~~ : posés par JN le 2026-12-22 à 18 h 01 UTC. Le webhook sans signature répond 400 `signature`, l'achat d'invité 409 `not_for_sale`. Clé acceptée par Stripe : premier compte de photographe créé à 18 h 08 UTC. Reste à voir : signature des deux webhooks.

JN pose les clés lui-même, elles ne passent jamais par le chat. Dans la liste des webhooks de Stripe, celui des paiements (6 événements) apparaît seulement par son adresse.

## Reste à faire

1. ~~Reprise de l'historique~~ : terminée le 2026-12-21 vers 21 h 45 UTC (201 journées, 99 tournois). Tâche `bcr-reprise-historique` retirée ; `rapprocher_historique('2025-08-01')` a porté les rencontres intégrées de 7 384 à 17 661 ; `refresh_v1()` : 17 324 matchs, 1 575 lignes de classement, 972 joueurs classés.
2. ~~Service Cloud Run de production~~ : `bcr-media-prod` en ligne depuis le 2026-12-22 00 h 06 UTC (voir ci-dessous). Étapes suivies par JN, dans le même projet Google Cloud que le staging (même facturation, budget de 5 $ déjà en place). Mêmes étapes que [hebergement-service-media.md](hebergement-service-media.md), avec ces différences :
   - Secret Manager : nouveau secret `bcr-storage-secret-prod` = clé secrète Supabase **de production** (`sb_secret_…`, Supabase › projet de production › Project Settings › API Keys), et rôle « Accesseur de secrets » pour le compte de service ;
   - service `bcr-media-prod`, région `northamerica-northeast1`, même dépôt, branche `^dev/backend$`, `/backend/Dockerfile`, accès public, instances 0 à 2, 1 Gio ;
   - variables : `BCR_SUPABASE_URL` = `https://lzqcugneykyvfzttbjdm.supabase.co`, `BCR_PUBLISHABLE_KEY` = `sb_publishable_5Em7s8uYnPwd5actc9zeOw_UTreCChA`, secret `BCR_STORAGE_SECRET` → `bcr-storage-secret-prod`.
   Avec l'adresse (non secrète) : secret Edge `BCR_MEDIA_SERVICE` (adresse + `/`), ligne `bcr_app.media_process_settings` et tâche `bcr-media-process` (`select bcr_app.media_process_wake();` chaque minute), `BCR_MEDIA_URL` de l'app.
3. Supabase Auth de production : fait le 2026-12-22 (UTC). Site URL `https://bcrapp.ca`, redirection `https://bcrapp.ca/recuperation`, SMTP Resend (`smtp.resend.com:465`, expéditeur `no-reply@bcrapp.ca`, limite de 30 courriels par heure), envoi réel vérifié. DNS chez Spaceship : garder les lignes du site (deux A `@`, `_openai-site-verification`, `_cf-custom-hostname`) et celles de Resend (`resend._domainkey`, `rsend`, `send`, `_dmarc`). Modèles de courriels : les cinq de `backend/auth/templates` sont installés (validés par JN). Depuis le 2026-12-22, « recovery » contient un code (`{{ .Token }}`, 8 chiffres, valable 1 heure) à saisir dans l'app, sans lien : la page `/recuperation` du site devra demander ce code avant la bascule du site en production.
   - **Installé le 2026-12-25 (accord de JN)** : le modèle « Confirm signup » (`confirmation.html`, contenu enregistré identique au dépôt) mène maintenant à `https://bcrapp.ca/confirmer?jeton=…`, où un bouton confirme l'adresse. Il dépend de cette page du site (dépôt `BCR-site`), déjà publiée. Retour arrière : remettre `{{ .ConfirmationURL }}` dans les deux liens. L'adresse Site URL ne doit pas finir par `/`.
   - Limites d'envoi : 100 courriels par heure dans Supabase depuis le 2026-12-25 (30 avant) et, si Resend est au forfait gratuit, 100 par jour. Au-delà, les inscriptions sont refusées.
4. Stripe : activer le compte live, puis poser les trois secrets (ci-dessus). Les webhooks sont créés.
5. ~~Site admin~~ : relié à la production le 2026-12-22 ([guide](site-admin.md)). App iPhone et site public : basculer sur l'adresse et la clé publiable de production.

## Service média de production (2026-12-22 UTC)

Adresse : `https://bcr-media-prod-471983012835.northamerica-northeast1.run.app` (projet Google Cloud `project-c3b49f84-2c44-4f6c-9e8`, compte propriétaire du staging).

- Premier déploiement en échec (« failed to start and listen on PORT=8080 ») : le service s'arrête au démarrage si `BCR_SUPABASE_URL`, `BCR_PUBLISHABLE_KEY` ou `BCR_STORAGE_SECRET` manque. Le port n'était pas en cause. Secret `bcr-storage-secret-prod` créé et réglages ajoutés par JN dans Cloud Shell.
- Traitement des photos, avec l'accord de JN : ligne `bcr_app.media_process_settings` (adresse sans `/` final) et tâche `bcr-media-process` chaque minute. File vide : `idle`, aucun appel. Suspendre : `update bcr_app.media_process_settings set enabled=false;`.
- App iPhone : `BCR_MEDIA_URL` de production, PR 50 fusionnée dans `dev/frontend`.
- Site : secret Edge `BCR_MEDIA_SERVICE` = la même adresse **avec** le `/` final, saisi par JN.

Vérifié : demande vide 400 `invalid_input` ; `bcr_media_process_v1` appelé depuis la base de production 200 `{"ok":true}` ; `bcr-web/bcr_media_url_v1` avec une photo inconnue 403 `role_denied` (refus venu de la base par le service, et non plus 503 `media_unavailable`). Non testé : parcours complet avec une vraie photo (aucune photo en production) et compilation de l'app.

## Cote par saisons et historique complet • 2026-12-31

Accord de JN le 2026-12-31 18:40 UTC (carte « Oui, installer maintenant »). 67 à 81 installées par `bcr_deploy.install_at(commit, chemin, sha256)`, archive copiée depuis le staging depuis septembre 2018 (437 114 matchs, empreintes égales), état de départ des cotes copié (12 837).

- **Résultat** : 340 tournois reconnus, 184 082 places, 2 060 joueurs classés (615 avant), seuils 2026 : 1210, 1450, 1680, 1910, 2170. Aucune notification. API publiques essayées : profil, carte, matchs, historique, face-à-face, classements, divisions, tournoi.
- **Taille** : 356 Mo au repos. La base a atteint 442 Mo pendant l'installation (deux alertes à JN) : les tables temporaires comptent dans la taille. 80 et 81 réduisent ce travail. Nettoyage par `vacuum full` et `reindex`, une table à la fois.
- **Compactage (76)** : 34 vieux tournois, 63 584 lignes effacées après contrôle ; 8 tournois du premier import gardés.
- **Sauvegarde** `bcr_sauvegarde_20261231` : tables `bcr_stats`, registre, définitions des fonctions, vues, tâches. `places_compactes` (places d'avant, une ligne de texte par place) et `lignes_compactes` (`participations`, `resultats`, `reception`, `observations` d'avant le compactage). Relecture vérifiée identique :
  `select x.* from bcr_sauvegarde_20261231.lignes_compactes c cross join lateral jsonb_populate_recordset(null::bcr_actif.resultats,c.lignes::jsonb) x where c.source='resultats';`
- **Retour arrière** : remettre ces lignes (`on conflict do nothing`), puis `db/rollback` de 81 à 67, puis les tables de la sauvegarde.
- **Garde-fou** : recalcul complet mesuré en production avec 81 : 3 min 12 s, pointe de 413 Mo pour 356 au repos. `bcr_deploy.etape(sql, max_mo)` annule une étape qui dépasse la taille et l'inscrit dans `bcr_deploy.journal`, sans tâche en échec.
- **Tâches** : `bcr-archive-semaine` lit les tournois terminés (celle du staging est arrêtée, pour ne pas lire deux fois). `bcr-cotes-v1` reste arrêtée : l'ancienne cote prendrait environ 20 Mo de plus et aucun écran ne la lit.
- **Saisons 2009-2010 à 2017-2018 et automne 2026, copiées le 2027-01-01** (oui de JN à 2 h 50 UTC) : journée par journée avec `bcr_archive.store_day`, qui relit chaque journée et annule au premier écart. 4 699 journées, 271 810 matchs, 2 062 tournois. Mêmes empreintes que le staging pour chaque saison ; contenu complet comparé pour 2010-2011 et 2026-2027. Six journées de trois tournois reconnus avaient 138 lignes de moins qu'au staging : rangées de nouveau, puis cotes recalculées (1 min 41 s, 69 960 cotes).
- **Contrôles** : historique, duels et carte ouverts en anonyme sur quatre fiches ayant joué en 2009-2010, 0,3 s au plus pour l'historique et 1,4 s pour les adversaires avant le calcul des bilans. `faced_sums` : 2 779 sur 2 779.
- **Retour** : `delete` des `days` d'avant le 2018-09-01 et de leurs numéros dans `presence`, sans effet sur la cote.
- **À faire** : retrait de la sauvegarde du 31 décembre une fois validée (celles du 21 et du 22 sont effacées), places plus compactes (environ 700 octets par place, 2,8 Ko par match de double).

## Retour arrière

Les tables d'origine sont copiées dans `bcr_sauvegarde_20261221`. Les fichiers `db/rollback/*.down.sql` retirent chaque migration. Les fonctions Edge peuvent être supprimées sans effet sur les données.

## Un match par ligne (82) • 2027-01-01

- **Accord** : carte de JN, « Oui, installer », 16 h 32 UTC. Installée à 16 h 38 UTC en 40 s, commit `7264e52`, empreinte vérifiée.
- **Place** : base de 374 à 300 Mo au repos, 436 au plus fort pendant l'installation.
- **Contrôles** : mêmes empreintes avant et après pour les matchs, duels, historique et fil de 25 joueurs, pour les matchs et le statut de 10 tournois, et pour les 69 960 cotes.
- **Calcul complet essayé puis annulé** : 1 min 54 s, places identiques, base à 327 Mo à la fin du calcul, aucune alerte.
- **Retour** : `db/rollback/82_seats_space.down.sql`, essayé sur le staging.
