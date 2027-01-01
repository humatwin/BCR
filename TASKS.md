# Work queue

## Version 2.0.3 · 1er janvier 2027

- [x] Numéro de version et notes en trois langues.
- [x] Tests (261 réussis) et archive Release signée.
- [x] État de la 2.0.2 vérifié : approuvée, jamais publiée. JN a choisi de la remplacer.
- [x] Sortie de la 2.0.2 annulée et fiche passée en 2.0.3, en français et en anglais.
- [x] Build envoyé et soumis à la revue le 31 décembre à 21 h 13, avec l'accord de JN.
- [ ] Sur iPhone physique : mise à jour par-dessus la 2.0.1, connexion, achats, historique et H2H.
- [x] Sortie réglée sur automatique dès l'approbation, à la demande de JN.
- [ ] Vérifier que la 2.0.3 est sur l'App Store après l'approbation.

## Version 2.0.2 · 30 décembre 2026

- [x] Numéro de version, notes en trois langues, tests et archive signée avec le nouvel Analyste (build 20261231).
- [ ] Sur iPhone physique, avec cette version : partage vers Instagram et Messages, face-à-face, analyse d’un simple.
- [x] Envoi du build 20261231 à App Store Connect.
- [x] Version 2.0.2 créée dans App Store Connect et soumise à la revue.
- [ ] Après l’approbation : publier la version (sortie manuelle), avec l’accord de JN.
- [x] Reporter le numéro de version dans `dev/frontend`.

## Analyste IA · frappes et coups appris · 30 décembre 2026

- [x] Chercher les projets et jeux de données existants, avec leur licence.
- [x] Apprendre à repérer les frappes et à nommer les coups, mesuré sur des matchs non vus.
- [x] Fusion dans `dev/frontend` avec l’accord de JN, pour essais seulement.
- [ ] Sur iPhone physique : analyser un simple filmé de haut et comparer quelques échanges à la vidéo.
- [x] Inclure ces réseaux dans la 2.0.2 : décision de JN, 30 décembre 2026.
- [ ] Conseillé : avis juridique sur les vidéos télévisées qui ont servi à l’apprentissage (voir ANALYSTE.md).
- [ ] Apprendre sur des matchs filmés par BCR, avec l’accord des joueurs, puis réduire les coups en trop après la fin de l’échange.
- [ ] Relever à l’œil les types de coups d’un match de club, pour les contrôler hors des vidéos télévisées.

## Analyste IA · bon joueur en simple · 30 décembre 2026

- [x] Résoudre les frappeurs sur l’échange entier et retrouver le coup oublié, avec un contrôle à l’aveugle avant et après.
- [x] Remesurer les 333 coups annotés (FineBadminton 0013, 0016, 0018), fichiers retéléchargés avec l’accord de JN.
- [x] Coups en trop, passés de 19 à 32 sur ces vidéos : cause mesurée, un réglage essayé et non retenu, car son gain ne tient pas sur d’autres échanges.
- [ ] Sur iPhone physique : analyser un simple filmé de haut et comparer quelques échanges à la vidéo.
- [ ] Caméra basse : réduire les échanges encore inversés, puis mesurer sur un autre match.

## Analyste IA · caméra basse · 28 décembre 2026

- [x] Retrouver les frappes et le bon joueur quand la caméra est à hauteur d’épaule, masquer ce qui n’est pas fiable, avertir avant tout débit.
- [ ] Sur iPhone physique : analyser une vidéo filmée bas, vérifier l’avertissement et le rapport réduit.
- [ ] Mesurer des caméras placées entre 2 et 5 m de haut, puis ajuster le seuil de 3 m.

## Partage avec lien, défi et demande de note · 26 décembre 2026

- [x] Code QR et lien de l’App Store sur les images partagées, « Défie ce rival » au face-à-face, demande de note au bon moment.
- [ ] Sur iPhone physique : partager vers Instagram et Messages, viser le code QR d’une story avec un second téléphone.
- [ ] Publier le nouvel accueil de bcrapp.ca, puis inclure ces changements dans la version qui suit la 2.0.1.

## Moments forts plus rapides · 22 décembre 2026

- [x] Garder vidéos et affiches sur l’iPhone, afficher l’affiche au départ, préparer en Wi-Fi les vidéos de l’accueil dès l’ouverture et la vidéo voisine dans le lecteur.
- [ ] Sur iPhone physique : ouvrir un moment fort, fermer l’app complètement, passer en mode avion et le rouvrir depuis une liste déjà affichée.
- [ ] Augmenter le build et envoyer la prochaine version à l’App Store.

## BCR Photos · passage app → site · 21 décembre 2026

- [x] « Vendre mes photos » ouvre le site connecté (code à usage unique, migration 50, fonction `bcr-handoff`) ; invitation au catalogue sous Photos.
- [x] Appliquer la migration 50 sur staging (accord de JN) : `db/tests/50_web_handoff.sql` 13/13.
- [x] Déployer `bcr-handoff` sur staging (verify_jwt désactivé), refus vérifiés.
- [ ] Publier le site (`src/handoff.js`), puis tester sur iPhone : un clic, studio ouvert sans connexion ; second clic sur le même lien refusé.
- [ ] Reporter `db/backend/50` et `supabase/functions/bcr-handoff` sur dev/backend.

## Analyste IA · mauvais cadrages · 25 décembre 2026

- [x] Compenser la caméra qui bouge, recadrer les vues larges et verticales, mieux suivre le joueur éloigné, accepter un coin hors cadre.
- [ ] Sur iPhone physique, mesurer la durée d’analyse d’une vidéo tremblée et déplacer un coin dans la marge.
- [ ] Mieux détecter les coups : environ un sur quatre manque, surtout du côté éloigné.
- [ ] Filmer des matchs de club avec consentement, dans plusieurs gymnases, pour mesurer l’analyse complète en conditions réelles.

## Analyste IA · 21 décembre 2026

- [x] Ajouter les exercices par côté, la comparaison, le contrôle manuel des fautes directes, le zoom du terrain et actualiser le match exemple.
- [ ] Vérifier le déplacement des quatre coins à 1× et 2× sur iPhone physique.
- [x] Rendre l’analyse du match vendable : vidéo suivie en haut, résumé mesuré, profil de jeu et recommandations, retrait des fautes directes et des textes d’incertitude.
- [ ] Sur iPhone physique, analyser une vidéo personnelle, fermer puis rouvrir le rapport depuis l’historique et vérifier que la trajectoire réapparaît avec la vidéo.

## Analyste IA · contrôle indépendant et crédits · 20 décembre 2026

- [x] Revoir les fins près du filet et des lignes, comparer les résultats sur 200 rallyes et vérifier leur symétrie. Mesurer séparément sur 76 points de Chou – Gemke avec score à l’écran.
- [x] Afficher les points et fins renseignés avant de décompter une analyse partielle. Permettre de reprendre le cadrage ou d’annuler.
- [ ] Sur iPhone, vérifier les trois actions de l’aperçu avec essai, crédit et quota mensuel, y compris après interruption et changement de compte.
- [ ] Étudier les dernières frappes masquées au filet et la détection du premier échange dès le début de la vidéo. Réserver un autre match de club annoté à une nouvelle mesure indépendante.

## Analyste IA · 20 décembre 2026 · plan fixe en simple

- [x] Améliorer la reprise après occultation, les services en vue oblique et l’identification de la fin. Comparer les 151 points avec score et 49 points de Moncton sur les mêmes trajectoires.
- [ ] Mesurer sur un autre match de club avec score indépendant, sans nouveau réglage. Vérifier les volants qui touchent le ruban et les sorties près du poteau.
- [ ] Vérifier le suivi sur iPhone réel avec les deux côtés sélectionnés, particulièrement quand les chevilles du joueur du fond sont rarement visibles.

## Mes tournois · 20 décembre 2026

- [x] « J’y participe » sur la fiche du tournoi et rangée « Mes tournois » sur l’accueil.
- [ ] Vérifier sur iPhone avec un compte connecté et un tournoi à venir de staging.

## Journal BCR dans l’app iPhone · 20 décembre 2026

- [x] Carte de l’accueil (compte à rebours, nouvelle édition, dernière édition) et ouverture unique sur la couverture.
- [x] Écran de l’édition, archive, badges du profil et « Ton mois en chiffres ».
- [x] Alerte locale de parution, avec « Tu es dans le Journal » pour la fiche associée.
- [ ] Vérifier sur iPhone avec une édition programmée sur staging.
- [ ] Plus tard : cartes Story des mentions (E4), notifications push à l’arrivée d’APNs.

## Analyste IA · services et rallyes en simple · 20 décembre 2026

- [x] Détecter les services quand le volant est masqué à la préparation et conserver les fragments pendant une perte de suivi en vol.
- [x] Comparer les deux versions sur un match complet à caméra fixe et sur un match télévisé, avec les mêmes observations vidéo.
- [x] Évaluer sans réglage supplémentaire les 83 points de Shi Yuqi – Su Li-yang et intégrer le meilleur rapport complet dans l’exemple gratuit.
- [ ] Revoir les services détectés pendant les pauses et les décisions de ligne après contestation, dont le 72e point de Shi – Su.
- [ ] Mesurer sur un autre match de club en plan fixe et sur iPhone physique les limites des rallyes, les services, les décisions et les abstentions.
- [x] Distinguer le premier impact du glissement, vérifier la chute au filet et réévaluer les 68 points du même match.
- [ ] Vérifier les retours bas en diagonale et les contacts masqués au filet sur un autre match annoté.

## Widgets et notifications iPhone · 19 décembre 2026

- [x] Conserver l’icône claire et ajouter la variante sombre fournie.
- [x] Séparer cote BCR et points de Badminton Canada dans deux widgets de la fiche connectée.
- [x] Ajouter les préférences, les rappels d’essai et les alertes locales de progression, de numéro un, de vidéos et de publications.
- [ ] Vérifier sur iPhone signé les groupes partagés, la livraison des alertes et les actualisations en arrière-plan.

Backend P0 remains open and separate. Frontend work is authorized on dev/frontend.

## Backend P0 • historical reference

- [ ] Investigate the default-plan timeout on bcr_actif.matchs_joueurs. Start with EXPLAIN without ANALYZE in staging, check cardinality and join plans against matchs_lies. The previous transaction disabled nested loops locally. Do not change global settings. Run the bounded check in DATABASE.md. Confirm 8,280 historical keys, balanced winner/loser counts, 2 or 4 unique participants per match and no overlap with incoming records. Compare live intake separately and explain exclusions. Verify individual profile latency.
- [ ] Rehearse the schema snapshot in a disposable database with jobs disabled. Confirm dependencies, grants, triggers and restored IDs. Compare with live definitions before any migration. There is no verified clean rebuild yet.

## P1 • Data reliability

- [ ] Audit identity holds and local aliases. Keep the 172 historical cases and 31–30 exception quarantined until evidence resolves them. Retain manual decisions. Check candidates older than 14 days, missing IDs and source corrections.
- [ ] Check stale and failed tournament days, unsupported formats, missing courts and repeated versions. Add monitoring only when authorized. Measure actual freshness before changing polling or expanding permissions.
- [ ] Verify current national edition, rankings history and competition coverage. Identify stable event and bracket edges. Map discipline, phase, scoring format and time zone before comparing performances.

## P2 • After validation

- [ ] Player statistics and H2H, then Elo. Define eligible events, doubles rules, small samples and same-day ordering before implementation.
- [ ] Player-facing web/mobile, accounts, social and private features, tournament tools and live operations per PROJECT.md.

## Done

- [x] Data inventory, isolated pilot, two baseline feeds and local read-only console.
- [x] Rolling identity registry, historical participation seed, match polling and reconciliation.
- [x] Historical scores uploaded and linked in private views. See P0 for remaining verification.

## Resume check • 2026-12-14

P0 remains open. Production project `lzqcugneykyvfzttbjdm` was verified read-only (`transaction_read_only=on`, role `supabase_read_only_user`). The user reports staging project `tfhofsevbgrdeypryuqk` configured, but its MCP tools are not available in this session, so write access cannot be verified. No production writes or staging queries/restores were performed. Once staging tools are available, verify write access, disable all staging cron jobs and external synchronization, then proceed with the P0 staging `EXPLAIN` and isolated snapshot rehearsal.


## Frontend

- [x] 2026-12-16 · Liaison ABC corrigée sur staging, rôles et lien revérifiés, raccourci Plus et actualisation du compte. Essai et exemption Analyste IA centralisés sur staging. Voir ios/ANALYSTE.md.
- [ ] Avant toute vente, valider le parcours sur appareil, les produits, les prix et la vérification des reçus Apple en Sandbox.

- [x] Establish React + TypeScript + Vite shell, CSS tokens and UI primitives, typed legacy API boundary, mock preview, local live server and passing lint/build. See STATE.md.
- [x] 1/18 · iOS design system and local component guide (2026-12-14). Pending owner validation.
- [x] Navigation sombre et écrans publics inspirés des captures du propriétaire, branchés en lecture sur le staging (2026-12-15). En attente de validation. Voir STATE.md.
- [x] Accueil de connexion avec quatre modes, inscription avec contrôle d'âge, connexion réelle sur le staging, onboarding, association de fiche et contrat photographe (2026-12-16). En attente d'essai avec un vrai courriel. Voir STATE.md.
- [x] 2026-12-18 · Favoris locaux pour tous, noms Élite en cristal bleu argenté, bilan en pourcentage, simplification de Plus et des tournois, compte et suppression des données locales dans Réglages.
- [ ] Si souhaité, synchroniser les favoris des comptes via les fonctions de l’étape 15.
- [x] 2026-12-21 · Mot de passe oublié dans l'app : code par courriel, puis nouveau mot de passe.
- [ ] Installer le modèle « recovery » avec le code dans Supabase production (et staging), puis vérifier le parcours sur iPhone.
- [ ] Site : quand il passera en production, sa page `/recuperation` devra demander le code, car le courriel ne contiendra plus de lien.
- [ ] Retour dans l'app après la confirmation d'une inscription.
- [ ] Demande d'examen et fiche amateur (`bcr_request_profile_v1`, `bcr_amateur_create_v1`) pour les joueurs sans numéro ou en conflit.
- [ ] Affichage des photos publiées quand le service média sera hébergé (`bcr_media_url_v1`, vignette et grande version).
- [x] Chaque fonction du backend reliée à un élément visible, « Bientôt » sinon (2026-12-15). Voir ios/FONCTIONS.md. Classements de la cote BCR branchés sur l'étape 11.
- [x] Retours visuels du 2026-12-15 : bouton central blanc, « BCR » en texte, sans surtitre, moments forts en plein écran façon Reels.
- [x] Classement « Général » de la cote BCR (hommes, femmes) et classement Badminton Canada affichés (2026-12-15). Vides sur le staging jusqu'au calcul des cotes et à la première collecte nationale.
- [ ] Moments forts : brancher les extraits des lives quand le backend les servira (le lecteur est prêt).
- [x] Diffusion en direct : direct dominant dans la fiche du tournoi, notification sur l'accueil, plein écran spectateur (2026-12-15). Écrans prêts, mode démo Debug.
- [ ] Brancher les directs sur la fonction backend des lives quand le fournisseur vidéo sera choisi (`LiveDirectory.refresh`).
- [x] 2/18 · 19 décembre 2026 · Choix de langue à la connexion et dans Réglages, mémorisé sur l’iPhone. Français, anglais et mandarin en chinois simplifié.
- [x] 19 décembre 2026 · Réunir les actions du compte, enregistrer les tournois favoris, ouvrir une fiche tournoi depuis Matchs et afficher les rangs par discipline dans Classement.
- [ ] 3/18 · App navigation and session management, after step 2.
- Later phases · 4–8 player profiles and photos, 9–11 matches and ratings, 12–14 highlights and notifications, 15–17 community and photographers, 18 subscriptions, consent, settings and release preparation.

## Analyste IA · 2026-12-16

- [x] 2026-12-20 · Vérifier le point avec le service suivant, distinguer le gagnant de la cause et permettre de revoir le service.
- [x] 2026-12-19 · Inviter les visiteurs à se connecter avant l’analyse vidéo et présenter la première analyse gratuite en français et en anglais.
- [x] Première version vidéo en FR et EN dans la copie isolée. Exemple, suivi des deux côtés, annotations, historique, essai par compte et intégration StoreKit désactivée en attente de configuration.
- [x] 2026-12-17 · Suivi TrackNet sur l’appareil, classifieur de coups, décisions prudentes en fin d’échange, relecture et proposition de cadre. Aucune saisie de coup ou de résultat requise.
- [ ] Mesurer séparément les contacts manqués, les familles de coups, les erreurs d’attribution et les fins indécises sur des matchs de club annotés. Inclure sorties, filet et changements de côté.
- [ ] Valider sur iPhone physique, plusieurs angles et un match entier, notamment en double. Comparer les déplacements à une annotation indépendante avant de vendre des analyses.

- [x] 2026-12-17 · Rapport vidéo en premier, plein écran, défilement du résumé des deux côtés et relecture depuis Photos sans débit.
- [x] 2026-12-17 · Intégration locale de l’analyste automatique et du lecteur dans l’application iPhone, avec conservation des réglages Xcode.
- [x] 2026-12-17 · Trois offres en CAD, solde par période, StoreKit et page web Stripe avec Apple Pay dans le service local.
- [x] 2026-12-17 · Tester le catalogue canadien dans StoreKit Test sur simulateur avec les trois achats et les deux niveaux d’abonnement.
- [x] 2026-12-18 · Préparer les trois produits canadiens dans App Store Connect, en français et en anglais. Prix vérifiés à 9,99 $, 10,99 $ et 29,99 $ CA.
- [ ] Configurer le service HTTPS, la confidentialité, Stripe Test et les notifications. Tester sur appareil avec Apple Sandbox et Stripe Test, ajouter les captures pour validation puis soumettre les produits avec BCR 2.0 après accord.

## BCR 2.0 · 2026-12-17

- [x] Configurer la version 2.0 et l’identifiant de la fiche existante en Debug et Release.
- [x] 2026-12-21 · Réglages de build staging / production, build 20261221, manifeste de confidentialité.
- [x] 2026-12-21 · Remplir `BCR_MEDIA_URL` de production (`bcr-media-prod`).
- [ ] Revue Apple : page de confidentialité et page de support en ligne.
- [ ] Compiler et vérifier l’app sur iPad, puis faire les captures iPad 13 pouces.
- [ ] Valider la migration depuis la 1.0 sur appareil de test, la signature et les services de production avant diffusion.

## Fiche et médias · 2026-12-17

- [x] Logo vers la fiche, menu ☰, aide de la cote, recadrage, choix des liens, photo des annonces et gestion des moments forts dans la copie iPhone.
- [x] Préparation et tests locaux du complément serveur BCR-home-media.
- [x] 18 décembre 2026 · Déployer les photos et le service vidéo sur BCR-staging. Vérifier depuis l’iPhone la sauvegarde du brouillon, l’import vidéo, la miniature, la lecture privée et le refus de diffusion sans consentement. Retirer les essais.
- [x] Tester la publication avec confirmation des droits, la lecture invitée et la suspension sur BCR-staging.
- [x] Modifier et supprimer un moment fort publié sur BCR-staging et vérifier la lecture invitée sur iPhone.

## Lancement iPhone · 18 décembre 2026

- [x] Relier les anciens projets aux sources actuelles, vérifier les quatre compilations et lancer sur iPhone les versions issues de BCR-frontend et de BCR-Staging.

## Tournois · 18 décembre 2026

- [x] Afficher par défaut les 14 prochains jours tous circuits confondus, relier les tableaux officiels et retirer la pastille de vérification.
- [x] Après 14 jours, afficher les gagnants par catégorie et le palmarès officiel sans supprimer l’historique.
- [x] Sur BCR-staging seulement, actualiser le calendrier et activer la tâche quotidienne à 10 h 40 UTC avec l’accord du propriétaire.

## Photos de tournoi · 20 décembre 2026

- [x] Galerie et studio local, recherche par tournoi, match et joueur, inscription sur les fiches et paiement simulé sans compte.
- [ ] Héberger les deux services HTTPS, valider et publier le contrat de test, configurer Stripe Test et BCR_PHOTO_URL. Vérifier une vraie session, le filigrane, les deux commissions et les frais avant ouverture. Valider les liens externes par boutique.
