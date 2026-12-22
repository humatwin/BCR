# Decisions and failure modes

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

## Performance evidence v1 • 2026-12-14

Require a linked, dated tournament match, complete numbered roster, ordered seats and a valid best of three with a consistent target of 15 (cap 21) or 21 (cap 30). Historical candidates need documented independent roster review, even if a member number was proposed. Incoming results require matching integrated reception and observation evidence. Hold pending corrections, ambiguous repeated matches, conflicting revisions and local-only IDs for review. Identical observation replays count once. Use source discipline labels verbatim. A player faces both opponents in doubles, each match contributes once per player. Winning streaks use consecutive undefeated playing dates since within-day order is unreliable. Zero games gives a null win rate. Always return sample counts.

## BCR Glicko-2 v1 • 2026-12-14

[Reference algorithm](https://www.glicko.net/glicko/glicko2.pdf). Use 1500, RD 350, volatility 0.06, tau 0.5, scale 173.7178 and solver tolerance 1e-6. Monday through Sunday in Montréal is a simultaneous period. Rebuild the open week on each refresh. Apply elapsed empty weeks to RD before the next period, capped at 350. No simulated outcomes, margin multiplier or carried-over official ranks. Match counts and uncertainty accompany estimates. No published rating before a first eligible result.

Singles and doubles have independent player histories. Doubles includes mixed. Use an additive team strength model with independent uncertainties. For each seat the equivalent rival rating is both opposing ratings summed minus the partner rating. Its RD is the square root of the sum of all three other variances. Each seat gets one binary outcome per match. This BCR extension needs calibration on held-out real events. Ordering within a period only fixes floating-point accumulation. A full chronological rebuild handles late and removed matches without changing earlier algorithm versions.

[Badminton Canada announced 3×15 for national competition](https://www.badminton.ca/news/163475/Note-de-service-sur-les-Reglements-generaux-pour-les-competitions). Validate every game against one common format, including the two-point margin and the final cap exception. See the [BWF alternative laws](https://system.bwfbadminton.com/documents/folder_1_81/Regulations/Laws/Part%20II%20-%20Section%201B%20-%20Appendix%203%20-%20Other%20Scoring%20Systems.pdf). Source discipline, date or a single high score cannot reliably identify the scoring system.

## Comptes et contrat photographe • 2026-12-14

Un seul compte peut cumuler plusieurs rôles. Suivre un profil public ne permet pas de le gérer. La relation parentale et la direction de chaque club sont vérifiées séparément. L'historique d'un amateur est conservé quand il revendique un profil de compétition. Ne jamais déduire la propriété d'un profil d'un simple nom ou numéro. L'association à une fiche et la vérification de l'identité ont des portées distinctes.

Le photographe n'a pas besoin d'une approbation administrative. Il doit accepter explicitement par case à cocher une version identifiée du contrat. Conserver le texte, la version, le compte et l'heure serveur, puis la version associée au dépôt. Aucun consentement de publication n'en découle pour une personne photographiée.

## Authentification et preuve d'identité • 2026-12-14

Supabase Auth assure les mots de passe et sessions. Le parcours invité ne crée aucun compte. Les rôles sont cumulables. Le dernier mode est mémorisé par compte. Les droits exigent une session active, le rôle en base et la preuve pour la cible. Un seul administrateur attribué hors API après vérification indépendante. Aucune désignation du premier inscrit. Le photographe signe le contrat courant sans approbation manuelle. Une nouvelle version suspend le rôle effectif jusqu'à la nouvelle signature.

Vérification des métadonnées des schémas métier en lecture seule. Aucun champ courriel fédéral dans les données intégrées. Une connexion confirmée ne prouve pas l'identité sportive, même avec un nom et un numéro exacts. Séparer le parent du joueur et les homonymes. Ne jamais demander de mot de passe Badminton Canada.

Choix prudent provisoire BCR pour les inscriptions autonomes et signatures, détails et limites dans le [guide Auth](docs/etape-02-auth.md). Aucun consentement d'image déduit de la connexion. La déclaration de capacité et d'âge ne suffit pas comme preuve. Revue juridique et contrôle du parcours avant collecte requis avant ouverture au public.

### Périmètre de la revendication • 2026-12-14

Le propriétaire a retenu l'[association directe du joueur](docs/etape-02-auth.md#association-directe-du-joueur) sans intégration officielle. À l'étape 5, l'athlète saisira son nom complet et son numéro de membre. Si les deux correspondent à une seule fiche disponible, l'association sera immédiate, exclusive à son compte et à son courriel BCR confirmé. Aucun tiers ne pourra se l'attribuer ensuite. La vérification par un entraîneur ou en tournoi est écartée. La première déclaration peut être frauduleuse. Distinguer cette association d'une preuve d'identité et prévoir un recours.

## Photos et flux de live • 2026-12-14

Un athlète peut déposer son avatar. Seul un photographe ayant accepté le contrat courant peut déposer une photo de galerie sur son profil ou proposer une photo sur une fiche joueur. Conserver l'original privé et une variante optimisée. Le téléchargement gratuit d'une photo de photographe exige la variante filigranée. Aucun lien de secours vers l'original. Supprimer sans corbeille après avertissement et confirmation. Retrait de visibilité immédiat pour les nouvelles demandes, reprise de la suppression physique en cas d'erreur.

Les utilisateurs ne déposent aucune vidéo. Le traitement interne reçoit un flux des lives et ne conserve pas sa source dans l'application. Les plafonds de staging protègent le stockage disponible et restent ajustables. Aucun quota commercial fixé. Voir [portée et limites du stockage](docs/etape-03-stockage.md).

## Mesures de l'application • 2026-12-14

Compter séparément les ouvertures et les interactions sur 1, 7 et 30 jours. Mesurer les retours exacts à J+1, J+7 et J+30. Dédupliquer les comptes multiappareils et distinguer les invités consentants par jeton aléatoire pseudonymisé. La conversion est une estimation sur sept jours, sans conserver le lien entre les deux identifiants. Conserver 90 dates de détail puis uniquement les agrégats généraux. Aucun profilage individuel des consultations. La province reste facultative et les clubs sont issus de liens métier, sans géolocalisation.

Les quatre fonctions de suivi et de lecture sont documentées dans le [guide](docs/etape-04-analytique.md). Mesure technique facultative par échantillonnage, désactivée par défaut pour limiter les ressources. Utiliser une valeur nulle pour les abonnements indisponibles et les taux sans dénominateur. Les périodes de rétention incomplètes restent nulles.

## Profils et chronologie • 2026-12-14

Les fiches sportives restent consultables sans connexion, même sans propriétaire ou numéro de membre. Aucun choix de fiche privée. Un blocage d'exploitation explicite reste possible. Les informations personnalisées des comptes déclarés mineurs restent réservées au titulaire. Nom sportif, résultats et cote sont protégés. Le club déclaré n'accorde aucun droit.

L'association directe est déclarative. Le nom complet et le numéro peuvent être connus d'un tiers. L'administrateur seul peut réattribuer ou retirer la fiche sur dossier, avec une trace de sa décision. Le retrait interdit toute reprise automatique. Conserver les historiques amateur et officiel distincts. Les fiches sans clé de membre ont un parcours manuel. Chronologie limitée aux rencontres validées et aux périodes Glicko-2. Aucune déduction de podium ni de rang. Voir [étape 5](docs/etape-05-profils.md).

## Photos et attribution • 2026-12-15

Le propriétaire a retenu la publication directe par le photographe, sans autorisation préalable du joueur, y compris pour les mineurs. Le photographe en porte la responsabilité par le contrat accepté avant le premier dépôt. Cette décision remplace le principe selon lequel le contrat ne valait pas consentement de la personne photographiée. Le contrat doit être complété et validé juridiquement avant toute inscription réelle. Le titulaire d'une fiche peut retirer son nom d'une photo, définitivement. L'administrateur peut retirer un nom et suspendre une photo. Au plus quatre joueurs, rencontre validée facultative mais vérifiée, aucune attribution automatique. Doublons détectés par empreinte par photographe. Voir [étape 6](docs/etape-06-photos.md).

## Traitement et filigrane • 2026-12-15

Le propriétaire a retenu un badge « © Nom de crédit · BCR » semi-transparent en bas à droite plutôt qu'un motif répété, pour rester lisible tout en protégeant la future vente sans filigrane. Le nom de crédit est choisi par le photographe et figé sur chaque photo au moment du traitement. Deux tailles filigranées, 480 et 2048 px. La déclaration du photographe est intégrée au contrat accepté avant le premier dépôt.

Le traitement se fait dans le service média Node avec sharp, bibliothèque libre, plutôt que dans une Edge Function ou un service payant : aucun coût, pas de nouvelle infrastructure, tests locaux sur de vraies images. Les pixels sont décodés, les métadonnées jamais recopiées. Sans badge dessinable, aucune diffusion. La file reste en base, rejouable et sans planificateur. Un fichier refusé est retiré de Storage avant l'enregistrement du refus. Voir [étape 7](docs/etape-07-traitement.md).

Révision du même jour par le propriétaire : pas de badge nominatif, seulement le logo BCR, transparent et sans couleur, en bas à droite. Le logo est une image livrée avec le service, ce qui supprime la dépendance aux polices de l'hôte. Le nom de crédit n'est plus exigé ; il est conservé en base, sans affichage, plutôt que supprimé, pour ne rien perdre si un crédit visible revient. Les invités voient les photos publiées (vignette et grande version) mais ne téléchargent pas : cela remplace, pour les photos uniquement, la règle de l'étape 3 qui exigeait une session. Pas de galerie publique par photographe pour l'instant.

## Matchs officiels et lives amateurs • 2026-12-15

Le propriétaire a écarté la saisie de matchs par les joueurs et leur confirmation mutuelle. Les matchs viennent uniquement de tournamentsoftware : c'est la seule source fiable, et un score déclaré ouvrirait la porte aux abus sur les cotes. La « confirmation par les parties » devient un signalement d'erreur par le titulaire d'une fiche, examiné par l'administrateur, qui ne modifie jamais un résultat : la correction suit le circuit de collecte existant.

Les matchs amateurs n'existeront que par un live filmé dans l'app par un abonné, avec un pointage automatique simple par IA (noms, courte description), diffusé dans une section amateur séparée, dès le lancement mais dans une étape ultérieure. Ils n'alimentent aucune cote. L'abonnement est le même que le Premium et que la future analyse des matchs. Le fournisseur vidéo (Cloudflare Stream envisagé) sera choisi plus tard ; les coûts de diffusion et la commission des magasins d'applications ont été présentés au propriétaire. Le consentement à l'image des personnes filmées, notamment des mineurs, devra précéder toute diffusion.

Le type simple, double ou mixte est déduit du libellé source par une règle prudente. Au Québec, DM signifie double messieurs et MX double mixte. Un libellé inconnu ou contredit par le nombre de joueurs reste à classer plutôt que deviné ; l'administrateur peut le classer à la main. Le libellé brut reste la référence. Les matchs, les rencontres d'un tournoi et la recherche de tournois sont publics comme les fiches ; les statistiques détaillées et l'historique des cotes restent réservés aux sessions. Voir [étape 8](docs/etape-08-matchs.md).

## Fiabilité et anti-abus • 2026-12-15

L'ancienne étape 9 (vérification des matchs de club et auto-déclarés) est abandonnée avec la saisie de matchs par les joueurs. Elle devient la fiabilité des matchs tournamentsoftware et la protection contre les abus, avant l'adaptation des cotes. L'état d'un match est calculé à la lecture à partir des observations et de l'instantané publié, sans table ni déclencheur supplémentaire, pour ne rien changer au circuit de collecte. Les matchs non validés n'exposent ni nom ni numéro, et « sans résultat » n'est jamais présenté comme « en direct ».

Le propriétaire a retenu 5 échecs d'association par heure et 20 par 24 heures. Le blocage s'applique même à une bonne réponse, sinon l'énumération continuerait ; le numéro saisi n'est pas conservé. Une tentative exacte sur une fiche déjà détenue est signalée à l'administrateur car elle peut venir du vrai titulaire. La suspension réutilise `account_settings.blocked_at`, déjà vérifié par toutes les sessions, et ajoute un historique. La limite par adresse IP des invités ira dans la passerelle plutôt qu'en base, où chaque lecture deviendrait une écriture. Le droit d'exécution de `rls_auto_enable` est retiré aux clients ; le déclencheur reste actif. Voir [étape 9](docs/etape-09-fiabilite.md).

## Cote BCR Glicko-2 v2 • 2026-12-15

Le propriétaire a retenu trois cotes indépendantes (simple, double, mixte) et la moyenne des deux partenaires comme force d'une paire, conformément à sa demande initiale. La v1 (double incluant le mixte, modèle additif) reste calculée pour comparaison et n'est plus publiée. En double, le rival équivalent d'un joueur vaut sa propre cote plus l'écart entre la moyenne adverse et la moyenne de sa paire ; son incertitude est la racine de la somme des trois autres variances divisée par deux. Extension BCR à calibrer sur de vrais tournois avant les classements publics.

Une cote est provisoire sous 15 matchs dans sa discipline. Le chiffre reste affiché avec la mention, et les cotes provisoires seront écartées des classements. Un joueur inactif garde sa cote, dont l'incertitude grandit ; l'exclusion des inactifs des classements relève de l'étape 11.

Seuls les tournois organisés par Badminton Canada, Badminton Québec (ABC) ou le RSEQ comptent. L'organisateur affiché sur tournamentsoftware est souvent le club hôte : une règle prudente reconnaît les cas évidents (organisateur, mot ABC ou RSEQ), les compétitions historiques tirées des classements sont reconnues, et tout le reste attend la décision de l'administrateur plutôt que d'être deviné. Un libellé de discipline non classé reste aussi hors de la cote. Voir [étape 10](docs/etape-10-cotes.md).

## Classements • 2026-12-15

Les classements sont tirés de la cote publiée (v2) et calculés à l'actualisation, jamais à la lecture. Le propriétaire a retenu cinq listes (simple et double par sexe, mixte), l'exclusion des cotes provisoires et des joueurs sans match reconnu depuis 12 mois dans la discipline, et une lecture publique.

Aucune source ne donne le sexe, l'adresse ni la date de naissance. Le sexe est déduit des tableaux genrés et de la classe ABC ; un conflit ou une absence d'indice laisse la fiche hors des listes simple et double jusqu'à la décision de l'administrateur, plutôt que de deviner. La province vient de la déclaration d'un titulaire majeur, sinon du classement ABC (Québec), jamais du lieu d'un tournoi. Le classement par ville, d'abord prévu, a été retiré : le propriétaire juge les classements par province suffisants. Les renseignements d'un compte mineur ne sont pas utilisés. La catégorie d'âge suit les tableaux joués dans les 12 derniers mois ; aucun âge n'est demandé ni affiché. Voir [étape 11](docs/etape-11-classements.md).

L'app affiche seulement deux classements : celui de BCR (Elo) et le classement national de Badminton Canada, celui que les joueurs connaissent. Le classement ABC n'est pas affiché, ses résultats entrant déjà dans la cote BCR. Le Général BCR est la moyenne des cotes classées du joueur, par sexe : simple à comprendre et neutre envers les spécialistes d'une discipline. Le propriétaire indique avoir l'autorisation de tournamentsoftware pour une lecture automatisée, avec la consigne de ne pas lire le fichier robots.txt ; la collecte reste lente (une page par seconde, une fois par semaine) et ne recalcule rien. Un joueur national n'est relié à une fiche BCR que par son numéro de membre et son nom, jamais par le nom seul.

## Lives et shorts • 2026-12-15

Le propriétaire a retenu YouTube pour diffuser les lives officiels : gratuit, avec le lecteur YouTube intégré à l'app pour regarder sans la quitter, YouTube décidant des publicités. L'habillage (noms des joueurs tirés de tournamentsoftware, score saisi à la main) est ajouté par OBS avant l'envoi. La reconnaissance des visages est écartée (données biométriques, mineurs, Loi 25). Le pointage entièrement automatique n'existe dans aucun projet libre fiable ; le score officiel reste celui de tournamentsoftware.

Les conditions de YouTube interdisent de télécharger une vidéo pour la réutiliser. Les shorts sont donc découpés dans la copie locale enregistrée par OBS pendant le live, jamais dans YouTube. Cette copie n'est pas conservée : déclarée en base, elle est effacée dès que ses extraits sont faits et au plus tard 72 h après, ce qui respecte la règle « aucun stockage durable des sources ». Le découpage se fait avec ffmpeg dans le service média existant plutôt qu'avec un fournisseur payant : aucun coût, tests locaux sur de vraies vidéos.

Recommandations acceptées : fond flouté plutôt qu'un recadrage au centre, qui couperait les côtés du terrain, ou qu'un suivi du volant, qui demande de l'IA ; extraits de 5 à 60 secondes ; logo BCR comme sur les photos ; demandes réservées au système et à l'administrateur ; aucun extrait visible avant le consentement à l'image. L'IA qui choisira les meilleurs moments viendra dans une étape dédiée et passera par la même file. La publication automatique sur Instagram (Reels, compte professionnel, gratuite) viendra après le consentement à l'image ; elle exige que la vidéo soit accessible par un lien public au moment de l'envoi. Voir [étape 12](docs/etape-12-video.md).

## Moments forts • 2026-12-16

Un moment fort est un extrait de l'étape 12 enrichi, pas un nouveau fichier : une seule source de vérité pour la vidéo, effacée avec l'extrait. Les joueurs sont repris des places validées du match déclaré avec l'enregistrement, jamais d'une reconnaissance des visages ni du nom seul ; l'administrateur corrige par identifiant BCR. Comme pour les photos, le retrait d'un nom par le titulaire est définitif sur ce moment. La future IA ne publie rien elle-même : elle dépose des candidats que l'administrateur approuve.

La diffusion dépend d'une seule fonction, `bcr_app.highlight_consented`, fermée tant que le consentement à l'image n'existe pas : l'étape 17 n'aura qu'à la remplacer. Le titre est calculé à la lecture pour suivre les corrections de noms. La publication sur Instagram est reportée après l'étape 17 et soumise à l'accord du propriétaire, conformément au document de reprise. Voir [étape 13](docs/etape-13-moments-forts.md).

## Divisions de la cote BCR • 2026-12-16

Choix du propriétaire (carte du 2026-12-16) : divisions calculées dans le backend et versionnées, seuils fixes Bronze < 1400, Argent, Or 1550, Platine 1700, Diamant 1850, Élite ≥ 2000, aucune division sous 15 matchs, tampon de descente de 25 points. Les seuils ont été contrôlés sur les vraies cotes du staging (médiane ≈ 1600, Élite 1 à 3 %), des seuils fixes restent stables quand la population grandit. La cote est comparée arrondie à l'entier, comme elle est affichée. Pas de division sur le Général BCR (moyenne de disciplines). Noms non confirmés : ils vivent dans une table, l'app ne garde que le palier. Jalons uniquement tirés de résultats réels : jalons de cote recalculables, jalons de rang notés à partir de l'installation, faute d'historique des rangs. Un changement de seuils exige une nouvelle version (`divisions-v2`), les jalons de la v1 restent.
## Notifications • 2026-12-16

Seul le titulaire d'une fiche est prévenu de ce qui le concerne : photo publiée où il est identifié, moment fort diffusé, changement de cote, décision sur un signalement ou un dossier d'association. Les événements sont saisis par des déclencheurs plutôt qu'en modifiant les fonctions déjà publiées ; une erreur de notification est journalisée et ne bloque jamais l'action d'origine. Les textes ne nomment ni une autre personne ni un lieu, pour éviter de révéler la présence d'un tiers sur un écran verrouillé.

Le push passe directement par APNs (gratuit, sans Firebase ni tiers supplémentaire) ; l'app est iPhone seulement. Le courriel reste un pilote journal tant qu'aucun fournisseur n'est approuvé (Resend envisagé) ; il est coupé par défaut, choisi par catégorie, et chaque message porte un lien de désabonnement sans connexion, conformément à la LCAP. Aucun push entre 22 h et 8 h, heure de Montréal : l'envoi est reporté, pas perdu. Les photos sont regroupées par heure et les changements de cote en une seule notification par actualisation ; le premier passage des cotes est silencieux. La boîte de réception reste la source de vérité, l'envoi n'est qu'un rappel. Voir [étape 14](docs/etape-14-notifications.md).

## Favoris et partage • 2026-12-16

Le propriétaire a écarté le fil d'actualité, les J'aime et les commentaires prévus à l'étape 15 : pas de contenu publié par les utilisateurs, donc pas de modération à prévoir à ce stade. L'étape se limite aux favoris : tout compte peut suivre des fiches, sans droit de gestion ni compteur d'abonnés public. Un favori sert à retrouver la fiche dans « Trouve un joueur » et à placer en tête les tournois du joueur, puis ceux de ses favoris.

La priorité des tournois est calculée à la lecture, sans table de copie, et limitée aux tournois en cours ou terminés depuis 14 jours (validé par le propriétaire) pour ne pas enterrer l'actualité sous de vieux tournois. Elle repose sur les matchs publiés, faute de collecte des inscriptions. Une nouvelle version `bcr_find_events_v2` porte ce tri pour ne pas changer le contrat de v1 déjà branché dans l'app.

Le partage Instagram est dessiné par l'app, à partir d'une carte publique qui reprend les fonctions de fiche et de classement pour hériter de leurs protections (mineurs, suspensions) ; aucun rendu d'image côté serveur, aucun hébergement ni coût. La règle de suivi de l'étape 1 est alignée sur le répertoire public de l'étape 5 : une suspension explicite reste prioritaire, et la tutelle vérifiée permet toujours de suivre une fiche suspendue. Voir [étape 15](docs/etape-15-favoris.md).

## Annonces de l'accueil • 2026-12-17

Le propriétaire a choisi des annonces gérées dans BCR plutôt qu'une feuille Google (ancienne route `/news`) : contrôle d'accès en base, programmation et expiration, historique, aucune dépendance à l'ancienne API. Seul l'administrateur publie, ce qui reste cohérent avec le refus du fil d'actualité à l'étape 15 : aucune modération de contenus d'utilisateurs. Pas de push à la publication pour l'instant ; l'étape 14 permettra de l'ajouter sans refonte.

Une annonce est en ligne entre `starts_at` et `ends_at` (exclu), sans tâche planifiée : la lecture filtre sur l'heure de la demande. L'accueil est plafonné à 10 annonces (épinglées, puis récentes). Les liens se limitent à `https://`, une fiche publique ou un tournoi collecté ; un lien devenu invalide est retiré à la lecture sans masquer l'annonce. La révision obligatoire évite qu'un administrateur écrase la modification d'un autre. Voir [annonces](docs/annonces-accueil.md).

## Libellé du meilleur classement sur la carte • 2026-12-17

La carte de partage affiche un seul classement, le meilleur, avec sa portée en toutes lettres, calculé par le backend pour que l'app, le web et le futur Journal BCR disent la même chose. Plus petit rang d'abord ; à égalité, la portée la plus large (Canada, puis province ; toutes catégories, puis âge), le classement officiel de Badminton Canada avant celui de BCR, puis simple, double, mixte et général. Ni club ni ville : les classements BCR n'en ont pas (décision de l'étape 11). La source est toujours nommée pour ne pas confondre le classement BCR et celui de Badminton Canada.

## Plusieurs administrateurs • 2026-12-17

Le propriétaire veut deux administrateurs. La limite d'un seul administrateur (07) est levée ; le rôle reste attribué en base seulement, jamais par le JWT ni par le mode actif, et un administrateur ne peut toujours pas en suspendre un autre.

## Changements faits hors dépôt, rendus officiels • 2026-12-20

Le propriétaire a modifié staging avec un autre assistant du 17 au 19 décembre, puis a demandé de rendre ces changements officiels directement dans `dev/backend`. Ils sont repris tels qu'appliqués, sans réécriture, avec une empreinte qui prouve l'identité du SQL (voir [guide](docs/changements-hors-depot-2026-12.md)).

Le propriétaire a validé trois écarts aux règles précédentes. Un administrateur peut publier un moment fort en attestant les droits, sans attendre l'étape 17 ; le consentement par joueur et l'autorisation parentale s'y ajouteront. Une tâche `pg_cron` quotidienne tourne sur staging pour les tournois à venir, par exception à « aucun cron sur staging ». La production reste sans changement. Enfin, l'offre analyste devient un service payant d'analyse de partie par IA : seul le contrôle d'accès existe, avec un rapport d'essai gratuit. Tout fournisseur d'IA ou de paiement demandera son accord, car il entraîne un coût.

La liaison d'une fiche accepte l'ordre ABC « Nom, Prénom », sans tri approximatif des mots, pour ne pas affaiblir la règle « jamais de fusion sur le nom seul ».

## Outils des photographes • 2026-12-17

Le propriétaire a retenu les séances de dépôt par tournoi, la réservation et l'attribution en lot, la recherche de rencontre par nom de joueur et la demande de retrait d'une photo par le titulaire d'une fiche ; les droits des parents attendent les autorisations parentales de l'étape 17. Un lot ne compte qu'un appel dans le quota par minute, mais chaque photo garde ses propres contrôles (doublon, plafond de stockage, contrat, quatre joueurs) et réussit ou échoue seule : un lot partiellement refusé ne bloque pas le reste. Les fonctions de 11 et 13 sont découpées en fonctions internes partagées plutôt que dupliquées, pour que la règle reste à un seul endroit.

La demande de retrait vise la photo entière ; retirer son nom reste immédiat (étape 6). Pour protéger les mineurs, la photo est masquée dès la demande d'un compte mineur ou d'âge inconnu ; pour un adulte, elle reste visible jusqu'à la décision, afin qu'une demande abusive ne suffise pas à retirer le travail d'un photographe. Accepter suspend la photo (même effet que la suspension administrative) au lieu de l'effacer : l'auteur garde son original et la décision reste réversible par l'administrateur. Les notifications ne nomment ni le joueur ni le demandeur. `notification_text` est redéfinie avec une garde d'empreinte pour ne pas écraser une autre modification. Voir [étape 16](docs/etape-16-photographes.md).

## Site web d'administration • 2026-12-20

Le propriétaire a sorti l'administration de l'app : un site web séparé, hébergé gratuitement sur Cloudflare Pages derrière Cloudflare Access. Plutôt que de seulement masquer les écrans dans l'app, le serveur exige une session 2FA (`aal2`) pour tout droit administrateur : la séparation tient même si une ancienne version de l'app ou un client modifié appelle les RPC, et un mot de passe volé ne suffit plus. Le rôle reste en base ; le compte reste utilisable comme athlète. Le TOTP de Supabase Auth est gratuit ; aucun SMS. Le site parle au staging seulement et refuse l'adresse de production. Les lectures propres au site (comptes, journal des actions, santé de la collecte) sont des RPC en lecture seule plutôt qu'un accès direct aux tables, pour garder les schémas privés fermés aux clients. Voir [site admin](docs/site-admin.md).

## Live YouTube et tableau de score • 2026-12-20

Le propriétaire diffuse avec OBS (gratuit) sur sa chaîne YouTube. Le tableau de score n'est pas incrusté par un service payant : c'est une page publique du site admin (`/overlay`) ajoutée dans OBS comme source navigateur, donc il apparaît dans la vidéo YouTube et dans l'app sans travail supplémentaire. La page relit le live toutes les 1,5 s plutôt que d'ouvrir un canal Realtime, pour garder la table privée et rester simple ; un seul lecteur (OBS) suffit. Les règles de score (21 points, 2 d'écart, 30 au plus, 2 manches gagnantes) sont calculées dans le site et le serveur ne fait que borner les valeurs, avec une révision pour éviter qu'un double clic écrase un point. Ces scores sont saisis à la main pour la diffusion : ils ne sont pas des résultats validés et ne touchent ni la cote ni les statistiques.
## Classements des doubles et du mixte par paires • 2026-12-20

Demande du propriétaire : une position de double ou de mixte est une paire. La cote de la paire reste la moyenne des deux cotes individuelles (étape 10) plutôt qu'une cote propre à la paire, qui demanderait beaucoup plus de matchs ensemble pour être fiable. Une paire doit avoir joué ensemble dans les 12 derniers mois et chaque partenaire doit être lui-même classable (15 matchs, actif), pour garder les mêmes garanties que le simple. Un joueur peut apparaître avec plusieurs partenaires, comme au classement de Badminton Canada. Le Général BCR reste individuel. Voir [classements par paires](docs/classements-paires.md).

## BCR Photos : vente sans filigrane avec Stripe Connect • 2026-12-21

Le propriétaire ouvre la vente des photos maintenant, avant le lancement, et exige que les photographes paient les frais Stripe. Une place de marché classique (charges « destination ») ferait payer les frais à BCR et la rendrait responsable des remboursements et des litiges. On retient donc les **charges directes** sur le compte Stripe de chaque photographe (Accounts v2, tableau de bord complet, `fees_collector` et `losses_collector` à `stripe`). Le photographe est le marchand officiel. BCR ne prélève que sa commission (`application_fee_amount`, 10 %, choix du propriétaire) et n'est jamais exposée à un solde négatif. Le planificateur d'intégration de Stripe recommande ce montage pour cette exigence.

Le photographe fixe le prix de chaque photo entre 3 $ et 100 $ CA (choix du propriétaire). La page de paiement est hébergée par Stripe : aucune donnée de carte ne passe par BCR. Seul le webhook signé rend une commande payée, jamais le retour du navigateur. La version vendue est rendue à la demande depuis l'original, sans logo ni métadonnées, pour ne stocker aucune copie de plus. Le logo des versions gratuites (étape 7) ne change pas. Une photo retirée, suspendue ou masquée n'est plus vendue ni téléchargeable, pour que la protection des personnes photographiées l'emporte sur la vente. Mode test et staging seulement. La clé secrète reste dans les secrets Supabase, jamais dans le dépôt ni dans le chat. Le passage en live demandera l'accord du propriétaire et la validation juridique de la clause de vente.

## Suppression du compte • 2026-12-22

La suppression est immédiate et définitive, sans délai de grâce, pour répondre à la règle Apple 5.1.1(v). La règle de l'étape 2 s'applique : la fiche n'est pas libérée. On garde seulement « cette fiche a déjà été associée », sans empreinte du courriel, donc la même personne qui revient passe par un examen. Les fichiers et Stripe passent par une file, car une panne externe ne doit ni bloquer ni annuler la suppression. Choix du propriétaire (2026-12-22) : l'original d'une photo déjà vendue reste accessible à ses acheteurs, qui l'ont payée, mais n'est plus public ni en vente.

## Jalons de rang provisoires pendant la semaine • 2026-12-22

Un jalon de rang ne devient définitif qu'à la fin de la semaine. Les cotes sont calculées par semaine et changent à chaque résultat reçu : garder chaque passage intermédiaire donnait plusieurs « N° 1 au Canada » pour la même liste. Effacer seulement les faux jalons aurait laissé le défaut revenir à la prochaine correction. Installation approuvée par JN le 2026-12-22.

## Contrat des photographes, version 1 • 2026-12-22

JN a approuvé le texte et choisi de le publier en production sans attendre l'avis d'un juriste. Cela remplace, pour cette version, la règle du 2026-12-15 qui exigeait cet avis avant toute inscription réelle ; l'avis reste à obtenir. Pour toute personne identifiable de moins de 18 ans, le photographe doit avoir l'autorisation d'un parent ou tuteur avant le dépôt. BCR ne la vérifie pas d'avance, mais peut en demander la preuve. Cela précise la décision du 2026-12-15 sur la publication directe.

Autres règles du contrat : commission de 11 %, ou 6 % avec Photographe Pro (9 $ CA par mois), ce qui remplace les 10 % du 2026-12-21 ; préavis de 30 jours avant un changement de tarif ; commission gardée après un remboursement, sauf si BCR a retiré la photo sans faute du photographe ; remboursement par le photographe si une photo payée est retirée avant son téléchargement ; usage personnel pour l'acheteur, réseaux sociaux personnels compris. Le remboursement de la commission et le préavis se font à la main.

## Achats Analyste dans l'app • 2026-12-22

JN veut les abonnements Analyste dans la 2.0. Achats par Apple seulement ; la vente web par Stripe du service local n'est pas reprise. La vérification des reçus tourne dans le service média existant et le registre dans Postgres, pour ne pas ajouter de serveur. Voir [le guide](docs/abonnements-analyste.md).

## Taxes sur les tarifs de BCR • 2026-12-22

JN a choisi d'ajouter la TPS et la TVQ à ses tarifs plutôt que de les inclure. Calcul dans la base et taux Stripe manuels, gratuits : Stripe Tax coûterait 0,5 % et n'a pas été approuvé. Le taux suit la province déclarée du photographe. Sans province, une fois les taxes actives, la vente est refusée plutôt que faite sans taxe. Activation et contrat à approuver par JN ([guide](docs/taxes-bcr.md)).
