# Decisions and failure modes

## Widgets et alertes locales · 19 décembre 2026

- Le groupe partagé ne contient ni identité de compte ni jeton. L’extension affiche le dernier relevé de l’app. La cote et le rang BCR d’une discipline restent distincts du rang et des points de l’édition de Badminton Canada.
- Les préférences locales sont séparées par compte. Les invitations personnelles dépendent de la fiche ou du droit à l’essai, et les alertes de publication utilisent les identifiants publics. Les messages ne reprennent pas le nom des adversaires ni le texte libre des publications.
- Les nouveautés du journal passent par les annonces de l’accueil. Aucune nouvelle route ni inscription APNs. Les résultats dépendent des lectures réussies et des fenêtres de rafraîchissement accordées par iOS.

## Interface iPhone · 19 décembre 2026

- La langue d’affichage est un réglage local, conservé entre les connexions. Le mandarin utilise les ressources `zh-Hans`. Les contrats d’inscription et d’annonces n’acceptent que `fr` et `en`, donc l’app leur transmet `en` pour le mandarin.
- Les favoris de tournois sont enregistrés séparément des favoris de joueurs pour chaque compte et pour les invités. Le titre sert uniquement à l’affichage et à la recherche. L’ouverture depuis Matchs utilise l’UUID du tournoi.
- La fiche présente la division fournie par `bcr_profile_v1` pour chaque discipline, sans la déduire de la cote. Les tableaux de classement conservent les positions numériques.

## Identity

- Activity is at least one observed game with points played during (local date minus one year, local date]. Absence means unobserved. Scored retirements and some single-game matches count toward activity only. Exclude future fixtures, cancellations, walkovers and byes.
- BCR-UUID is permanent. Keep member numbers, national profile parameters and tournament-local IDs separate. Never use a name, rank or rating as a permanent key. A BCR ID is not an authenticated account.
- Initial SQLite pass removes seed suffixes, accents, punctuation and case. A unique tournament name linked to one member number, or a compatible ABC match from the last three reference editions, is provisional. Otherwise keep a tournament-local profile. Never merge out-of-tournament hints. Preserve registre_bcr, affectations and arbitrages. Same-name opponents occurred at Sherbrooke. Hold collisions instead of guessing.
- Live processing reads member references from the published H2H links, preserves side order and compares normalized names. Existing keys use member| plus the number. Reconciliation checks 2–3 uppercase letters plus 1–12 digits, names with multiple components, pending candidates, registry and current ABC conflicts. A different local key for the same normalized name can block a merge. Only unambiguous complete teams proceed. Failed matches roll back new profiles. Multiple versions, overlaps or records outside the 14-day window can stay pending. Review with source evidence.

## Results

- Match identity includes tournament and source reference. Never add incoming matches over the original tournament-day batch. This conservative guard can also block genuinely missing results. Same participants in the same discipline/day may be a rematch. Hold for review. Revisions need adjudication.
- Match records, scheduled slots, event registrations, unique entrants, points contributions and actual people are different units. Compare winners against games, keep side order and separate raw activity from performance. Current 15–30 high-score range and best-of-three checks are structural. They miss alternate formats and do not enforce all sport rules. Never infer injury from a retirement.
- V1 used a fixed ranking edition, a points threshold that lost low scores, inferred partners from equal points and allowed simulated matches as an Elo fallback. Preserve published pairs and real outcomes. Calendar overlap means dates in progress only. A venue is not a court number.

## Collection and product

- Owner reported permission for match collection. Restrict requests to approved sources, honor backoff and confirm commercial redistribution rights separately. Keep sensitive data private. No point-by-point feed confirmed.
- Desired freshness is daily ranking/profile updates, six-hour calendar, hourly entries, ten-minute draws, one-to-five-minute schedules, 30–60 second results and streaming scores when available. DATABASE.md describes what runs today. Polling is shared, so per-event targets are not guaranteed.
- Identity quality and validated historical results precede analytics and Elo. No new feature was authorized by the handoff request.

## Frontend foundation

- Use a responsive React + TypeScript application built with Vite for the first frontend surface. It can serve desktop and mobile browsers with a local live preview, while the documented product needs web/mobile access and the repository has no current frontend project.
- Keep the API client read-only and typed against observed legacy FastAPI contracts. Default to mock metadata until backend integration is explicitly ready. Do not infer support for provincial rankings; the legacy route returns 501.
- Use lightweight CSS custom properties and reusable primitives for the initial design system. Keep feature flows and visual direction open for owner input.

## iPhone • 2026-12-14

- Prioritize native SwiftUI for iPhone, starting at iOS 16. Dynamic Type, VoiceOver, photo and video frameworks can be used directly. Keep the web prototype separate. No Android implementation is implied by this choice.
- Use the supplied logo and brand colours. Use system typography and adaptive surfaces. Keep preview interactions local and separate from player data.
- Use the versioned contracts from dev/backend, starting at 65a1699. Check for changes before wiring a feature. Backend and frontend step numbers are independent.

## iPhone · Direction visuelle • 2026-12-15

- Le propriétaire demande une app très inspirée des captures d'une app de badminton existante : thème sombre, accent rouge, barre du bas avec bouton central mis en avant, menu Plus plein écran, pastilles de filtre, cartes. On reprend la structure et l'ambiance, jamais le nom, le logo ni les textes de cette app.
- Le bouton central est **Ma fiche** et non un direct : BCR n'a pas de score en direct et n'en simule jamais.
- Aucune photo de joueur, de tournoi ou d'ambiance pour l'instant : avatar générique et visuels graphiques BCR. Les composants gardent la place d'une vraie image pour plus tard.
- Si une fonction backend manque, l'écran affiche un état vide propre plutôt qu'une donnée fictive. Données fictives seulement dans les aperçus Xcode (`#if DEBUG`).
- Lecture directe des RPC publiques par `URLSession`, sans dépendance externe. La clé publiable du staging est embarquée : elle est conçue pour un client et ne donne que les droits `anon`. Aucune clé secrète dans l'app.
- Design v2 (2026-12-15) : l'app garde l'esprit sombre et rouge mais se distingue de la référence (titres condensés italiques à gauche, barre flottante, bouton central carré, motif de terrain, blocs calendrier, grille de tuiles).
- Classements : deux sources seulement, la cote BCR (Elo propre à BCR, qui intègre les résultats de Badminton Québec) et le classement officiel de Badminton Canada. Pas de classement Badminton Québec séparé. Le Général BCR (étape 11 du backend) est la moyenne des cotes déjà classées du joueur dans ses disciplines, avec une liste hommes (OM) et une liste femmes (OW). Dans l'app, la cote BCR est désignée par le mini logo BCR et non par un symbole système (demande du propriétaire du 2026-12-15). Le choix de la province passe par une pastille « Canada ⌄ » et non par une rangée de toutes les provinces (même demande).
- Accueil : les moments forts viendront uniquement des lives BCR (étapes 12–13 du backend), en format vertical.
- Chaque fonction du backend a une place visible dans l'app (2026-12-15, demande du propriétaire). Une fonction qui exige un compte ou le service photo s'affiche en ligne « Bientôt », atténuée et non interactive, plutôt que masquée. L'administration reste dans un outil séparé. Tableau : ios/FONCTIONS.md. Exception du 2026-12-22 : en production, ces lignes sont masquées pour la revue Apple (règle 2.1).
- Aucune administration dans l'app iPhone (2026-12-20, demande du propriétaire). Les annonces de l'accueil, les courtes vidéos et le contrôle de l'app passent par un site web d'administration séparé. Un compte admin se connecte dans l'app comme n'importe quel athlète, sans option en plus ; le rôle reste côté serveur (exemption Analyste comprise).
- Mesure d'usage dans l'app : désactivée par défaut, activée seulement par l'utilisateur dans les réglages, conformément à l'étape 4 du backend (accord explicite, identifiant aléatoire de 90 jours, effacé au retrait, aucun terme de recherche). Avant une ouverture publique : politique de confidentialité et règle pour les mineurs à valider.
- Moments forts : lecteur plein écran à pagination verticale (glisser vers le haut), demande du propriétaire du 2026-12-15. Compatible iOS 16 sans dépendance.
- Accueil de connexion (2026-12-16, demande du propriétaire) : quatre modes avant l'app. Le mode décide de ce qui s'affiche (espace photographe pour les photographes seulement, favoris pour les coachs et parents, fiche associée pour les joueurs) ; les droits restent vérifiés par le serveur à chaque appel. Coach et parent partagent une carte mais restent deux rôles distincts dans le backend.
- Connexion par courriel et mot de passe avec Supabase Auth, appelée en REST sans SDK pour garder l'app sans dépendance. Jetons dans le trousseau (cet appareil seulement), jamais dans les réglages ni les journaux. Le joueur s'identifie ensuite par son nom complet et son numéro de membre Badminton Canada, comme prévu à l'étape 2 du backend ; « associée » n'est jamais présentée comme « vérifiée ». Mot de passe de 8 caractères au minimum, à la demande du propriétaire (l'adaptateur Node du backend en exigeait 12 ; l'app ne l'utilise pas).
- Favoris sur l'appareil en attendant une fonction backend : effacés à la déconnexion pour ne pas passer d'un compte à l'autre.
- Directs vidéo (2026-12-15, demande du propriétaire) : le direct domine la fiche du tournoi et une notification compacte apparaît en haut de l'accueil. Ils n'apparaissent que si le backend sert une diffusion réelle ; une date en cours ou un match sans résultat ne suffisent jamais. Lecture HLS par AVPlayer, sans dépendance. Le mode démo n'existe que dans les compilations Debug.

## Analyse des échanges · 2026-12-17

La demande d’automatisation remplace la saisie manuelle du 16 décembre pour les nouveaux rapports. Trajectoire temporaire, résultats privés, aucun impact sur le score. Le joueur choisit son côté et peut ajuster le terrain. Seules les issues avec une chute exploitable entrent dans le bilan. Une analyse sans suivi exploitable reste sans débit. Le classement direct ou provoqué des fautes demeure hors périmètre.

## Accès aux analyses · 2026-12-16

Décision du propriétaire sur BCR-staging. Le deuxième administrateur conserve son rôle joueur et reçoit une exemption explicite. L’exemption dépend du compte, du courriel confirmé inchangé et du rôle admin. Elle ne consomme ni essai ni crédit et ne s’étend pas automatiquement aux autres administrateurs. Les autres comptes ont droit à un seul premier rapport, sur l’ensemble de leurs appareils.

## Analyse vidéo et tarification · 2026-12-16

Le propriétaire choisit une vidéo sur le téléphone et reporte les prix. Le premier rapport utilisable est offert une fois par compte. L’analyse reste sur l’appareil. Les points et les coups sont annotés manuellement et restent privés. Hypothèse à valider pour l’offre mensuelle BCR Premium, analyses illimitées tant que la période est active. Le prix d’une analyse et celui du forfait viendront de StoreKit.

## Points de l’Analyste IA · 20 décembre 2026

Le côté qui sert au début de l’échange suivant permet de vérifier le point précédent. Quand ce service est fiable, il prime sur une chute contradictoire. Dans ce cas la cause reste incertaine. Les fautes et coups gagnants exigent un indice visuel compatible. Le rapport conserve le côté et l’instant du service pour la relecture. Voir [les critères et les limites](ios/ANALYSTE.md).

## Rapport Analyste IA · 2026-12-17

Le lecteur utilise un seul AVPlayer et la vidéo choisie dans Photos. L’historique conserve les statistiques et invite à choisir à nouveau le fichier. Les points estimés excluent les fins indéterminées.

## Intégration locale de l’analyste · 2026-12-17

Le propriétaire a validé l’intégration de l’analyste avec la relecture. Les abonnements, les paiements et les tarifs sont reportés à une autre séance. L’essai unique et les droits existants restent inchangés.

## Tarifs Analyste IA · mise à jour du 2026-12-18

Le propriétaire fixe l’unité à 9,99 $, cinq analyses à 10,99 $ par mois et le forfait illimité Coachs / Parents à 29,99 $ par mois. Ce nom n’impose aucune condition de rôle. Devise retenue pour le Canada, CAD. Le compteur suit chaque période payée, sans report. L’essai et les unités restent distincts. StoreKit gère les achats sur iPhone et Stripe Checkout accepte Apple Pay sur le web. Le registre commun appartient au service séparé BCR-analyst-service.

## Mise à jour iPhone 2.0 · 2026-12-17

Le propriétaire conserve la fiche BCR et son identifiant `com.badmintoncanada.bcr` pour déployer le nouveau code. La version commerciale passe à 2.0. Le numéro de build reste 1 pour cette première compilation. La cible iPhone utilise iOS 17 au minimum, comme dans la configuration locale déjà testée. La publication reste une étape séparée.

## Fiche et publications de l’accueil · 2026-12-17

Le logo ouvre la fiche associée et le bouton ☰ regroupe les fonctions du compte. Le recadrage est confirmé avant envoi. Les liens d’annonce sont choisis par nom avec sélection explicite de la fiche ou du tournoi, identifiant conservé. La photo reste indépendante du lien. Les administrateurs peuvent ajouter une vidéo depuis Photos et gérer les extraits BCR. Le traitement et le consentement conditionnent la diffusion. Le propriétaire a autorisé uniquement la préparation et les essais locaux du complément serveur, conservé à part dans BCR-home-media.

## Médias sur BCR-staging · 2026-12-18

Le propriétaire a autorisé le déploiement en préproduction et les essais sur son iPhone. La version de prévisualisation garde son identifiant distinct. Sans URL de média explicite, le client utilise la fonction Edge uniquement sur BCR-staging. L’iPhone prépare le MP4 et la vignette. Le serveur contrôle la session, les droits et les accès aux objets privés. Le consentement à l’image reste requis pour la diffusion publique.

## Publication des moments forts · 18 décembre 2026

Sur BCR-staging, ajouter un moment fort le garde privé. Après prévisualisation, toucher « Publier sur l’accueil » puis « Je confirme et je publie » après vérification des droits. Toute personne, même sans compte, peut alors le voir. Gérer → Suspendre bloque les nouveaux liens. Les liens déjà émis restent valides jusqu’à 60 secondes. L’attestation manuelle est conservée par extrait avec le compte et la date. Une nouvelle approbation après rejet requiert une nouvelle confirmation.

## Gestion des moments forts · 18 décembre 2026

La modification porte sur le type et la légende. Elle conserve la vidéo, les attributions, l’attestation et la visibilité. Le serveur compare les anciennes valeurs pour éviter d’écraser une modification concurrente. La suppression exige une confirmation explicite qui précise le retrait définitif des fichiers. La suspension reste réversible.

## Lancement Xcode · 18 décembre 2026

Le projet BCR en Debug et les deux configurations de BCR-Staging utilisent le même fichier de réglages de préproduction. Les anciennes entrées de Xcode sur le Mac de développement pointent sur les dossiers synchronisés actuels. Une modification enregistrée dans ces dossiers est prise en compte au prochain ⌘R. Les réglages locaux de signature restent en dehors de Git. La configuration Release du projet BCR conserve son identité de distribution.

## iPhone · Favoris et division Élite · 18 décembre 2026

- Les favoris locaux sont associés à l’identifiant du compte ou au mode invité. La déconnexion les conserve. L’effacement sur cet iPhone demande confirmation et ne supprime aucun compte sur le serveur.
- L’effet cristal colore uniquement les lettres du nom et dépend du palier 6 actuel, toutes disciplines confondues. Elle repose sur l’identifiant BCR, indépendamment du rang et des homonymes.

## Fiche « À propos » • 2026-12-20

Demande du propriétaire : l'athlète déclare son âge, sa ville, depuis quand il joue, son idole et son style de jeu, visibles par tous dans l'onglet Progression de sa fiche seulement et modifiables dans Réglages (précisé le 2026-12-21). Cela remplace, pour la fiche seulement, la règle de l'étape 11 « aucun âge n'est demandé ni affiché » ; les classements n'utilisent toujours pas l'âge déclaré. L'âge est gardé par l'année de naissance pour ne pas vieillir ; l'affichage (année en cours moins l'année de naissance) peut dépasser d'un an avant l'anniversaire. Tout est facultatif. La règle de l'étape 5 est conservée : les renseignements d'un compte mineur ne sont visibles que du titulaire. Migration 41, aucune table ni coût.

## Photos de tournoi · 20 décembre 2026

Le photographe fixe le prix. La vente est ouverte à tous sur le site, même sans compte BCR. Aucun joueur obligatoire pour la galerie. Chaque joueur coché apparaît dans le lot par identifiant BCR et la photo rejoint sa fiche. La plateforme reçoit 11 % ou 6 % avec un abonnement mensuel de 9 $ CA. Le compte Stripe du vendeur paie les frais de traitement des ventes. Choix d’implémentation de préproduction, prix par photo commun au lot et achat invité associé au navigateur. Les liens d’achat restent en Debug en attente de validation App Store. Exception du 2026-12-22, choix de JN malgré le risque de refus Apple (règle 3.1.1) : un lien neutre « Voir les photos sur bcrapp.ca », sans mention d’achat ni de prix, figure sur la fiche joueur dans la version App Store. Le même jour, JN remet aussi « Vendre mes photos » dans l’espace photographe, pour que les photographes sachent qu’ils peuvent mettre leurs photos sur le site. « Acheter » reste hors de la 2.0.
