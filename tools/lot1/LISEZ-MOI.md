# BCR Canada | Collecte sportive du 13 décembre 2026

Lot de travail privé. Ouvrir BCR.sqlite pour les requêtes et work/couverture.csv pour le bilan par tournoi. Les CSV sont encodés en UTF-8. Conserver les identifiants comme texte. Les pages publiques indexées ont des dates de consultation et de mise en cache différentes. Le lot ne se met pas à jour et n’a pas été importé dans Supabase. Vérifier les modalités d’accès automatisé et de réutilisation commerciale avant diffusion. Ne pas exposer les numéros de membre.

## Fonctions et données

| Fonction BCR | Données recueillies | Dépendance restante |
|---|---|---|
| Classement canadien | canada, édition 55115 de la semaine 50 de 2026. Rang, membre ou paire, points, nombre de tournois, clubs. 571 MS, 207 WS, 498 MD, 252 WD, 477 XD. | 83 pages. Quatre entrées de double ont un seul nom. Ne pas inventer le partenaire. |
| Classement provincial | abc, membre, classe, club, cotes simple, double et mixte, combiné et rang Rg23 | Québec Élite ABC uniquement. Le rang combiné diffère d’un rang national filtré. Pas de rang officiel par discipline déduit des cotes. |
| Évolution | abc contient 11 relevés. Comparer uniquement des classes, disciplines et barèmes compatibles. | 2016 et 2017 puis saisons 2021-22 à 2026-27. Deux éditions n’ont que la saison. Pas d’interpolation. Une seule édition canadienne, donc aucune courbe nationale. |
| Historique | matchs, participants, competitions, contributions. Dates, tableaux, tours, côtés A et B, scores, statut. | 35 tournois avec fiches. Il manque des journées, des éditions et les identifiants permanents des matchs et des joueurs. Les points d’un tournoi ne prouvent pas le détail de ses matchs. |
| Tournois à venir et en direct | circuit contient 10 étapes ABC et leurs dates. competitions contient les 50 compétitions associées au classement, dont 48 avec lien vers un tournoi. | Le calendrier canadien mobile du collecteur existant reste séparé. Une date en cours ne prouve pas qu’un match se joue. Aucun flux direct validé. |
| Pourcentage de victoires | Résultats, gagnant, côtés, statut, période | Calcul futur sur matchs joués et attribués. Afficher le dénominateur. Isoler forfaits, abandons, exemptions et annulations. |
| Performance par discipline | Tableau et tour, membres, manches | Harmoniser les codes locaux et nationaux, séparer catégories et consolations. |
| Partenaires de double | Deux membres du même côté et adversaires | Confirmer les deux identités. Comparer le bilan et le volume par paire. |
| Blessures privées | Aucune donnée collectée | Saisie volontaire séparée par le joueur, accès limité au propriétaire, suppression possible. Ne rien inférer des abandons. |
| Elo BCR | Dates, côtés, adversaires et résultats réels | Résoudre les identités et l’ordre des rencontres, définir la règle de double et rejouer les corrections. Aucun Elo produit. |
| Prochain match | Date, bloc horaire local ou ordre de passage, site, tour, côtés | Confirmer le joueur et les changements. « Followed by » indique une séquence, sans heure garantie. |
| Terrain | site_terrain et terrain quand le numéro est explicite en suffixe | Dans les 486 créneaux SJE, aucun numéro extrait. Ne pas confondre nom du gymnase et numéro. |
| Retard estimé | Heure prévue ou ordre, terrain parfois présent | Débuts et fins réels, file actualisée par terrain et durées. Ne pas publier de délai fictif. |
| Tableau interactif | tableaux, nom, taille, format, phase, consolation, 514 lignes des quatre premières étapes ABC | Positions des entrants, liens vers les matchs suivants et règles de qualification à obtenir. |
| Résultats des amis | Résultats et identités candidates | Comptes, abonnements et visibilité gérés dans BCR. |
| Alertes horaires | Date, horaire, terrain et site observés | Identifiant stable du match, versions horodatées, autorisation de notification et dédoublonnage. |
| Adversaires possibles | Tour, tableau et certains libellés de qualification | Relier chaque sortie de groupe et chaque vainqueur à la bonne case suivante. |

## Contrôles et limites

- Les tables sources et lectures donnent les URL. Pour le classement, la page figure dans canada. Le paramètre p désigne la page et ps vaut 25. Les URL dans competitions donnent les contributions par tournoi. Les URL dans circuit donnent les tableaux.
- Les 8 367 lignes ABC ont une clé unique par édition, membre et classe. 62 sont à revoir. Les valeurs négatives restent intactes. Les classements nationaux contiennent 2 005 entrées, les contributions en contiennent 3 375. Une paire compte pour une entrée.
- Les 126 lectures de pages de matchs ont donné 82 journées de tournoi retenues. Une seule lecture par tournoi et date, en privilégiant celle qui contient le plus de fiches. Une page sans fiche ne prouve pas une absence de matchs. La clé id_tournoi, date, ligne vaut seulement pour ce lot. Le champ ligne correspond à la position du texte extrait.
- 9 884 fiches du 27 décembre 2025 au 19 décembre 2026, dont 486 créneaux futurs. Le champ controle signale 774 cas à examiner, y compris 118 créneaux futurs. Le champ detail_si_incomplet conserve des éléments utiles pour les revoir. Les horaires du 20 décembre restent à confirmer.
- La vue resultats_a_valider filtre les 8 453 fiches avec deux côtés lisibles et un gagnant compatible avec les scores sur deux ou trois manches. Les points sont alternés A puis B par manche. Le contrôle est structurel. Il ne certifie ni la validité sportive de chaque point ni l’identité. Les formats en une manche restent à examiner. Le numéro de terrain est extrait de façon conservatrice.
- participants contient une ligne par place occupée dans les fiches sans signalement. Une correspondance de nom normalisé unique dans les contributions du même tournoi donne un candidat, jamais une identité certaine. 11 338 places sur 26 702 ont un candidat. Les non-classés, graphies différentes et homonymes demandent une référence officielle. Ne pas fusionner automatiquement.
- La vue couverture réunit les compétitions et les étapes avec identifiant, sans doubler Sherbrooke et Édouard-Montpetit. Les deux compétitions sans identifiant restent dans competitions. Les autres tables sont aussi livrées en CSV. Les vues sont dans la base SQLite.
