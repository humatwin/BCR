# BCR 2 · Données de compétition au Canada et au Québec

Relevé du 13 décembre 2026. [Inventaire CSV](inventaire.csv) · [Tournoi témoin](sherbrooke-2026.json) · [Code examiné](https://github.com/humatwin/BCR/blob/e22080950582680bfc34c59c4f9dfb6c77b1a74b/api/main.py)

## Portée et niveau de preuve

Le dictionnaire couvre le parcours sportif public de BCR v1 et les pages liées du tournoi ABC 1 de Sherbrooke. Chaque ligne décrit un groupe de champs, ses types cibles, une clé candidate, un contrôle et une URL. Les types et les fréquences sont des propositions. Les clés sont à valider avant d’imposer des contraintes en production.

- **Vu** indique une observation sur une page. La couverture des autres saisons et circuits reste à mesurer.
- **Partiel** indique que seule une partie de la page était lisible. **Code** indique un contrat trouvé dans v1. **Dérivé** désigne un calcul BCR.
- **Non vérifié** indique une capacité à confirmer avec le fournisseur. Aucun flux point par point n’a été établi.
- Les pages authentifiées, les exports privés, la couverture complète des circuits junior, para et maîtres et les droits de redistribution commerciale restent à vérifier. L’inventaire ne vaut pas licence. Ne pas publier les identifiants de membre dans les résultats de recherche par défaut.

## Deux liens entre fédérations

### Joueurs

Le [classement national de simple masculin](https://badmintoncanada.tournamentsoftware.com/ranking/category.aspx?category=151&id=55115) de la semaine 50-2026 affiche 571 résultats sur 23 pages. Sur ses 25 premières lignes, neuf numéros commencent par QC. Pour chacun, recherche du numéro exact dans le [tableau ABC](https://www.badmintonquebec.com/classement-elite-abc-2026-2027) daté du 2 novembre 2026 puis comparaison des mots du nom sans accents, casse ni ordre. Neuf numéros retrouvés avec noms concordants. Échantillon limité aux premiers rangs de cette discipline. Une présence sur une ligne ne garantit pas l’unicité dans toute la base.

1. Conserver chaque numéro comme texte avec ses zéros. Garder séparés le numéro de membre, le paramètre player du classement et l’identifiant local au tournoi.
2. Créer un identifiant BCR permanent et des références externes avec source, type, portée, valeur et dates de validité. Vérifier la stabilité de chaque type sur plusieurs éditions.
3. Proposer une correspondance si le numéro coïncide et le nom concorde. En cas de numéros contradictoires, de collision, de nom divergent ou absent, conserver les deux références et soumettre le cas à révision. Un club peut changer. Un nom seul ne permet aucune fusion.
4. Garder la preuve de chaque décision et permettre son annulation. Plusieurs classes pour un même numéro sont possibles. Ne pas écraser une classe par une autre.

### Tournois

Le [calendrier québécois](https://www.badmintonquebec.com/circuit-elite-abc-yonex-2-2449) nomme l’étape « Invitation de Sherbrooke ». Son lien de tirage mène à [ABC 1 - Sherbrooke 2026 - Yonex](https://badmintoncanada.tournamentsoftware.com/sport/draws.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c). Utiliser l’UUID du paramètre id de ce lien, normalisé en minuscules. Une même compétition a plusieurs titres et plusieurs URL. Conserver les alias. Sans lien, proposer les candidats selon les dates, la ville, l’organisateur et l’étape.

## Modèle logique proposé

| Ensemble | Relations et règles |
|---|---|
| Identités | Un joueur possède plusieurs références et alias. Affiliation datée entre joueur et club. Conserver le libellé brut des clubs inconnus. |
| Classements | Série → édition → catégorie → ligne → membres ordonnés. Une ligne représente un individu ou une paire selon la source. Conserver séparément rang publié, variation, points et rang calculé. |
| Québec | Une ligne ABC par édition, numéro et classe. Garder les 13 colonnes originales, dont les zéros. Documenter la formule NT23/Cote23 avant de la reproduire. Les cotes de double et mixte sont individuelles. |
| Compétition | Circuit → saison → tournoi → épreuve → tableaux. Dans une épreuve, relier les inscriptions aux membres, puis aux phases et aux tableaux. Conserver les réservistes. |
| Parties | Tableau → match → deux côtés → membres. Match → versions de programmation et de résultat → manches ordonnées. Le terrain et l’heure peuvent changer. En l’absence de clé stable, confronter tableau, tour, position et côtés avant d’accepter une mise à jour. |
| Provenance | Chaque version contient source, URL, clé externe, date effective, date de collecte UTC, empreinte de contenu et version du parseur. Historiser les corrections. Une seconde lecture identique ne crée aucune nouvelle version métier. |

## Contrôles d’import de Sherbrooke

- [Épreuves](https://badmintoncanada.tournamentsoftware.com/sport/events.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c) · Vérifier les 15 lignes du JSON, 121 tableaux et 451 inscriptions additionnées par épreuve. Garder indépendants les compteurs généraux de 274 entrées et 270 joueurs. Leur définition exacte reste à confirmer.
- [Double masculin A](https://badmintoncanada.tournamentsoftware.com/sport/event.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c&event=3) · 26 inscriptions annoncées, 42 lignes détaillées dont 25 Maindraw, 16 Playoff et 1 Reserve list. Conserver les phases séparément. Une paire qui progresse ne devient pas une nouvelle paire. Une inscription isolée reste incomplète.
- [Matchs](https://badmintoncanada.tournamentsoftware.com/sport/matches.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c) · Tester une finale en trois manches (15–13, 13–15, 17–15), un abandon et un forfait. Accepter une heure relative (« Followed by »). Une manche interrompue garde son score. Ne jamais inventer un score de forfait.
- [Palmarès](https://badmintoncanada.tournamentsoftware.com/sport/winners.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c) · Conserver les intervalles 3/4 et les ex æquo. Comparer le vainqueur à celui de la finale si publiée.
- Conserver les codes source. Pour ce tournoi, SMA, SDA, DMA, DDA, MXA donnent MS, WS, MD, WD, XD en classe A. Accepter les variantes SFA/DFA de v1 comme alias contextualisés. Séparer classe, discipline, groupe et âge. Un code inconnu reste visible dans le journal d’import.

## Collecte et recherche

**Jour** signifie contrôler le catalogue une fois par jour si l’accès le permet. **Édition** signifie parcourir toutes les pages lors d’une nouvelle publication ou correction. **Changement** signifie vérifier les pages liées si la compétition change. **Actif** correspond à une cadence à négocier pendant le tournoi. **Fin** prévoit un contrôle final et un nouveau contrôle après correction. **Flux** exige une source dédiée. Ces contrôles ne mesurent pas la fréquence réelle des sites.

Le [répertoire national](https://badmintoncanada.tournamentsoftware.com/ranking/ranking.aspx?rid=22) relie la semaine 50-2026 à l’édition 55115. Découvrir les liens de catégorie à chaque édition. Ne pas réutiliser 49797 ni figer l’URL ABC 2025-2026. Comparer les en-têtes, la pagination et les compteurs avant publication. Une page de consentement, une réponse vide inattendue ou une collecte interrompue doit laisser la dernière version valide accessible avec sa date.

| Recherche | Index PostgreSQL proposé |
|---|---|
| Membre exact | B-tree sur source, type, portée et valeur normalisée |
| Nom approximatif ou inversé | GIN pg_trgm sur alias normalisé et index B-tree sur alias exact. Conserver la graphie originale. |
| Tournoi par ville et période | B-tree sur ville normalisée et début, plus GiST sur période pour les chevauchements |
| Classement | B-tree sur édition, discipline, classe, rang et identifiant de ligne pour pagination stable |
| Matchs d’un joueur | Index sur joueur et match dans la relation de participation, puis date et identifiant dans la projection d’historique |
| Confrontations | Index sur les deux côtés ordonnés par identifiant, discipline et date. Distinguer adversaires et partenaires. |

Tester « Édouard » / « edouard », un nom inversé, deux homonymes, une même cote pour trois personnes, un changement de terrain et deux imports identiques. Mesurer la latence au 95e percentile et examiner les plans sur un volume représentatif avant de promettre un délai.

## Risques de v1 à corriger avant reprise

Dans [api/main.py](https://github.com/humatwin/BCR/blob/e22080950582680bfc34c59c4f9dfb6c77b1a74b/api/main.py), extraire les points selon leur en-tête au lieu du seuil de 1 000 (une [fiche nationale](https://badmintoncanada.tournamentsoftware.com/ranking/player.aspx?id=55115&player=5080919) comporte 450 points). Remplacer le regroupement par égalité de points vers la ligne 1273 par les paires explicitement publiées. Isoler toute simulation du classement historique, y compris quand aucun match n’est disponible. Le filtre par dates de la ligne 1055 signale un tournoi en cours, sans confirmer la présence de scores en direct.

## Critère de sortie du pilote

Rejouer le même tournoi deux fois sans doublon, appliquer une correction sans perte d’historique, vérifier le décompte par phase et retrouver une fiche sous ses deux graphies. Aucun test de charge, import autonome ou déploiement n’est inclus dans ce relevé.
