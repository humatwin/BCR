# Site web d'administration BCR

Demande du propriétaire (2026-12-20) : contrôler l'app depuis un site web séparé (courtes vidéos, annonces et le reste de l'administration) et retirer l'administration de l'app iPhone. Le compte du propriétaire reste administrateur en base et s'utilise comme athlète dans l'app.

Code : [`admin-web/`](../admin-web) (React 19, TypeScript, Vite, `@supabase/supabase-js`). Migrations [38](../db/backend/38_admin_mfa.sql) et [39](../db/backend/39_admin_console.sql), fonction Edge [`bcr-media`](../supabase/functions/bcr-media/index.ts) (CORS). **Depuis le 2026-12-22 (accord de JN), le site en ligne travaille sur la production `lzqcugneykyvfzttbjdm`** : lives, annonces, Journal, vidéos et comptes concernent la version App Store de l'app. Le staging `tfhofsevbgrdeypryuqk` reste possible en local ; tout autre projet Supabase est refusé au démarrage. L'environnement est écrit sous le logo.

## Décisions du propriétaire • 2026-12-20

- Hébergement **Cloudflare Pages** (gratuit, usage commercial permis), protégé par **Cloudflare Access** (gratuit jusqu'à 50 utilisateurs) : seuls les courriels autorisés voient la page. 0 $.
- Périmètre validé : courtes vidéos, annonces, fiches et usurpation, signalements de match, photos, comptes, réglages sportifs, tableau de bord, santé de la collecte, journal des actions, **Journal BCR** (générer, éditer, programmer, retirer ; voir [journal-bcr.md](journal-bcr.md)).

## Sécurité : trois barrières

1. **Cloudflare Access** devant le site (code envoyé par courriel aux seules adresses autorisées).
2. **Connexion Supabase** (même compte que l'app) puis **code 2FA (TOTP)**, inscrit au premier passage avec une app d'authentification.
3. **Le serveur exige la 2FA** (migration 38) : `bcr_app.usage_admin()`, la porte de toutes les fonctions d'administration, n'est vraie que pour une session `aal2`. Une session de l'app (mot de passe seul, `aal1`) agit comme un compte ordinaire : l'administration y est donc fermée côté serveur, pas seulement masquée. Un mot de passe volé ne suffit plus.

Autres protections : session gardée dans l'onglet seulement (`sessionStorage`), déconnexion après 30 minutes d'inactivité, en-têtes stricts (`public/_headers` : CSP limitée à la production, `frame-ancestors 'none'`, `noindex`), clé publiable seulement (une clé `sb_secret_` est refusée au démarrage), noms de fonctions limités à `bcr_*_vN`.

## Migration 38 • 2FA obligatoire pour l'administration

- `bcr_app.usage_admin()` : rôle `admin` en base **et** `auth.jwt()->>'aal' = 'aal2'`.
- `bcr_admin_session_v1()` (authenticated) : `{ok, admin, mfa, active}`. Un compte non administrateur reçoit `admin:false` et rien d'autre ; un compte suspendu reçoit `session_required`.
- Effet : toutes les RPC `bcr_admin_*`, la publication de moments forts, l'import vidéo de `bcr-media`, et les droits élargis de l'administrateur dans `bcr_media_untag_v1`, `bcr_highlight_untag_v1` et `bcr_video_clip_access_v1` demandent une session 2FA. Le déclencheur `check_reviewer` (étape 1) lit toujours le rôle en base, sans changement.
- Les suites SQL existantes simulent désormais `aal: aal2` dans leur JWT de test (une ligne par suite), pour garder leurs administrateurs fictifs.

## Migration 39 • Lectures du site

| RPC | Usage |
| --- | --- |
| `bcr_admin_accounts_v1(p_query, p_limit, p_offset)` | Recherche de comptes par fragment de courriel ou identifiant exact : rôles, fiche liée, suspension, 2FA, âge déclaré |
| `bcr_admin_activity_v1(p_limit, p_before)` | Journal des actions administrateur de toutes les sources (annonces, vidéos, fiches, comptes, signalements, photos, tournois pour la cote, sexe, tableaux), curseur `next` |
| `bcr_admin_collection_health_v1()` | Tâches `bcr-*` de pg_cron et leurs 5 dernières exécutions, dernière lecture par source avec refus sur 7 jours, journées de tournoi (états, erreurs, retards), classement national, dernière actualisation des statistiques et des classements |

Lecture seule, administrateur en 2FA seulement, aucune table ni droit client. Les courriels ne sont montrés qu'à l'administrateur.

## Fonction Edge `bcr-media` (version 4)

Ajout du CORS pour le navigateur : origines permises `http://localhost:5173`, `https://bcr.makebettertrade.workers.dev` (écrite dans le code en version 4, car l'enregistrement de secrets via l'outil était suspendu) et celles de la variable `BCR_ADMIN_ORIGINS` (liste séparée par des virgules, `https://` seulement). Réponse `204` au préflight d'une origine permise, `403` sinon. Aucun autre changement de comportement.

## Sections du site

| Section | Fonctions |
| --- | --- |
| Tableau de bord | `bcr_admin_metrics_v1`, `bcr_admin_growth_v1`, `bcr_admin_retention_v1` |
| Pannes | `bcr_admin_incidents_v1`, `bcr_admin_incident_test_v1` ([guide](alertes-pannes.md)) ; nombre de pannes en cours dans le menu |
| Courtes vidéos | import `bcr-media/bcr_admin_video_import_v1` (affiche JPEG tirée de la vidéo dans le navigateur), `bcr_highlight_submit_v1`, `bcr_admin_highlight_edit_v1`, `bcr_admin_highlight_update_v1`, `bcr_admin_highlight_review_v1`, `bcr_admin_highlight_publish_v1` (attestation des droits), `bcr_admin_highlights_v1`, aperçu `bcr_video_url_v1`, suppression `bcr_admin_video_remove_v1`, choix du tournoi et du match `bcr_find_events_v1`, `bcr_event_matches_v2` |
| Annonces | `bcr_admin_announcements_v1`, `_save_v1` (photo JPEG réduite à 300 Ko dans le navigateur), `_state_v1`, `_log_v1`, `bcr_announcement_photo_v1` |
| Journal BCR | `bcr_admin_journal_v1`, `_generate_v1`, `_get_v1`, `_save_v1`, `_state_v1`, `_log_v1` ([guide](journal-bcr.md)) |
| Fiches et usurpation | `bcr_admin_claim_alerts_v1`, `bcr_admin_profile_cases_v1`, `bcr_admin_review_profile_v1` (référence de preuve générée et affichée) |
| Signalements de match | `bcr_admin_match_reports_v1`, `bcr_admin_review_match_report_v1` |
| Photos | `bcr_admin_takedowns_v1`, `bcr_admin_takedown_decide_v1`, `bcr_admin_media_v1` |
| Comptes | `bcr_admin_accounts_v1`, `bcr_admin_account_suspend_v1`, `bcr_admin_account_suspensions_v1` |
| Réglages sportifs | `bcr_admin_disciplines_v1`, `_set_discipline_v1`, `bcr_admin_rating_events_v1`, `_set_rating_event_v1`, `bcr_admin_ranking_genders_v1`, `_set_ranking_gender_v1` |
| Santé de la collecte | `bcr_admin_collection_health_v1` |
| Journal des actions | `bcr_admin_activity_v1` |

## Mise en ligne (Cloudflare, gratuit)

L’interface actuelle de Cloudflare crée un « Worker » avec fichiers statiques (commande `npx wrangler deploy`, configuré par [`admin-web/wrangler.jsonc`](../admin-web/wrangler.jsonc)) : même résultat, même gratuité. Réglages : répertoire racine `admin-web`, commande de build `npm run build`, commande de déploiement `npx wrangler deploy`, previews désactivés, « Protect with Cloudflare Access » activé.

1. Créer un compte Cloudflare (gratuit), puis **Workers & Pages › Créer › Pages › Connecter à Git** et choisir `humatwin/BCR`.
2. Branche de production : `dev/backend`. Répertoire racine : `admin-web`. Commande : `npm run build`. Sortie : `dist`.
3. Variables : l'adresse et la clé publiable viennent de `admin-web/.env.production` (production) ; seulement `NODE_VERSION=22` dans Cloudflare. Une variable `VITE_*` posée dans Cloudflare aurait priorité sur ce fichier.
4. **Zero Trust › Access › Applications › Self-hosted** sur l'adresse `*.pages.dev` du projet, politique « Allow » limitée aux courriels des administrateurs (méthode : code à usage unique par courriel).
5. Adresse actuelle du site : `https://bcr.makebettertrade.workers.dev` (Worker `bcr`), déjà permise dans le code. Une autre adresse s'ajoute à `BCR_ADMIN_ORIGINS` dans les secrets de la fonction Edge `bcr-media` (Supabase, staging).

En local : `cd admin-web && cp .env.example .env.local` (clé publiable), `npm install`, `npm run dev`, puis http://localhost:5173.

## Tests

- `npm test` (Vitest) : 25 tests — décision d'accès (2FA, non-admin, suspendu), enveloppe des RPC et messages, garde-fous de configuration (production et clé secrète refusées), heure de Montréal, corps de l'import vidéo et limites du fichier. `npm run build` : compilation TypeScript stricte puis paquet de production.
- [db/tests/38_admin_mfa.sql](../db/tests/38_admin_mfa.sql) : 2FA (aal1, sans claim, aal2), athlète, administrateur suspendu, invité, droits, et les trois lectures de 39 (recherche, contrôle de saisie, bornes). Réussie sur staging dans la transaction de la migration, puis après installation, chaque fois annulée. Après coup : aucun compte de test, 2 administrateurs, 0 facteur 2FA.

## Non vérifié

- Connexion réelle avec 2FA et chaque écran dans un navigateur : demande le compte du propriétaire et son téléphone.
- Import d'une vraie vidéo depuis le navigateur et préflight CORS réel (l'environnement de développement n'atteint pas `supabase.co`).
- Aperçu des photos : le service média Node (`backend/media`) n'est pas hébergé ; la section Photos traite les demandes sans afficher l'image.

## Allègement des courtes vidéos • 2026-12-22

Avant l'envoi, le navigateur convertit la vidéo en MP4 H.264 (`src/lib/lighten.ts`, bibliothèque `mediabunny`, WebCodecs) : 1080 px sur le petit côté, 3 Mbit/s, 30 images par seconde, index au début du fichier. Rien ne passe par un serveur, aucun coût. L'original peut peser jusqu'à 500 Mo ; le fichier envoyé reste limité à 32 Mo. Une vidéo déjà légère est recopiée sans perte. Les données de l'original (appareil, lieu) ne sont pas recopiées.

Si le navigateur ne sait pas convertir, un original de 12 Mo ou moins part tel quel ; au-delà, le site demande Chrome ou Safari à jour.

Mesuré sur la capture d'écran publiée le 2026-12-22 (29,8 Mo, 9,7 Mbit/s, 1290 × 2796) dans Chromium avec la CSP du site : 9,3 Mo, même durée, son conservé. Safari non essayé.

## Live YouTube

Section « Live YouTube » du site, [migration 40](../db/backend/40_live.sql). Un seul live programmé ou en cours à la fois.

1. Préparer : titre, joueur ou équipe A et B (texte libre, « Dupont / Roy » pour un double), lien du live YouTube (facultatif au départ).
2. OBS : source **Navigateur** avec l'adresse `https://bcr.makebettertrade.workers.dev/overlay`, 1920 × 1080, au-dessus de la caméra. Fond transparent. Le tableau se met à jour en 1 à 2 secondes.
3. « Démarrer le live » : statut en direct ; l'app peut afficher la vidéo par `bcr_live_v1`.
4. Pendant le match : « +1 point » (donne aussi le service ; la manche se ferme seule à 21 avec 2 points d'écart, 30 au plus), « −1 », « Au service », « Annuler la dernière action », « Masquer le tableau », « Remettre à zéro ».
5. « Terminer le live » : il disparaît de l'app et du tableau, et ne peut plus être modifié.

Logo : icône officielle de l'app (`admin-web/public/bcr-icon.png`, 256 px) à gauche du tableau ; en bas à droite, filigrane blanc transparent (55 %) tiré du même logo que les photos (`admin-web/public/bcr-watermark.png`), affiché tant qu'un live est ouvert, même tableau masqué. Si Cloudflare Access est activé plus tard, ajouter une règle « Bypass » pour le chemin `/overlay`, sinon OBS verra la page de connexion de Cloudflare.

## Configuration du build

`admin-web/.env.production` (versionné) contient l'URL de la production et sa clé publiable, qui sont publiques et figurent de toute façon dans le JavaScript servi. Sans ce fichier, le build Cloudflare produisait une page vide. `.env.local` reste ignoré par git. Si la configuration est invalide, le site affiche un message au lieu d'une page vide.

## Bascule sur la production • 2026-12-22

- Autorisation de JN : « oui evidemment » à la question « est-ce que je relie le site admin à la production ? » (tout le site, pas seulement les lives).
- Changé : `.env.production`, CSP de `public/_headers`, garde-fou de `config.ts` (production et staging de BCR seulement), nom de l'environnement affiché.
- Vérifié en production avant la bascule : les 45 RPC du site existent et sont ouvertes à `authenticated` (les 3 autres appels sont des routes de `bcr-media`) ; `bcr_live_v1` répond `live: null` avec la clé publiable ; préflight CORS de `bcr-media` accepté depuis le site.
- Compte administrateur : aucun en production au moment de la bascule, et les comptes du staging n'y existent pas. Le propriétaire crée son compte, puis le rôle `admin` lui est donné en base ; la 2FA s'inscrit à la première connexion.
- L'app BCR Staging ne reçoit plus les lives ni les annonces créés sur le site en ligne.
- Constaté : le site répond sans Cloudflare Access (première barrière prévue). En l'activant, garder `/overlay` ouvert pour OBS.
- Retour arrière : revenir au commit précédent de `admin-web/`.

## Mot de passe oublié et fin d'inscription • 2026-12-22

- « Mot de passe oublié » sur l'écran de connexion : code envoyé par courriel (modèle « recovery »), puis nouveau mot de passe (8 caractères au moins, comme l'app). Le site ne dit jamais si un compte existe. Le mot de passe seul n'ouvre rien : la 2FA reste exigée, et Supabase la demande aussi pour changer le mot de passe d'un compte déjà en 2FA.
- Un compte connecté sans inscription BCR (créé par invitation, par exemple) voit « Terminer ton inscription » : `bcr_onboard_v1` sans aucun rôle.
- Le rôle `admin` ne vient jamais du site : `bcr_app.assign_owner(uuid, courriel)` en base, qui exige un compte confirmé et déclaré majeur.
