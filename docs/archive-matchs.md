# Archive compacte des matchs

Demande de JN, 2026-12-31 : garder tous les matchs publiés, de toutes les saisons, sans plan payant et sans moins d'information qu'aujourd'hui. Migrations [70](../db/backend/70_match_archive.sql), [71](../db/backend/71_archive_reader.sql), [72](../db/backend/72_archive_draws.sql) et [73](../db/backend/73_archive_api.sql). **Staging seulement.** Aucune page de l'app ne lit encore l'archive.

## Ce qui est gardé

Les neuf champs de `bcr_actif.lire_matchs`, rendus à l'identique : bloc (heure), tableau, tour, lieu (durée et terrain), noms avec leurs étiquettes `[1]`, numéros de membre, score de chaque manche, gagnant, forfait. S'y ajoutent le tournoi et le jour. Les matchs sans numéro de membre, sans gagnant ou par forfait sont gardés aussi.

`store_day` relit la journée tout de suite après l'avoir rangée. Une seule différence annule tout.

| Table privée | Contenu |
|---|---|
| `bcr_archive.days` | une ligne par journée de tournoi, matchs rangés par colonnes, compressés par PostgreSQL |
| `bcr_archive.people` | une ligne par numéro et nom publiés |
| `bcr_archive.presence` | les journées de chaque personne, pour trouver ses matchs sans tout ouvrir |
| `bcr_archive.tournaments` | titre, organisme, ville, dates |
| `bcr_archive.queue` | pages à lire et pages lues |

## Mesures sur le staging

- **Place.** 83 631 matchs de 2025-2026 : 1,8 Mo de données, soit 21 octets par match, contre environ 10 Ko dans le circuit actuel. Saison 2018-2019 : 41 743 matchs, 1,0 Mo.
- **Fidélité.** 83 631 matchs relus et comparés à la source, référence comprise : 0 différence. Seule la dernière version d'un match corrigé est gardée (80 versions antérieures restent dans `observations`).
- **Fiches.** 250 fiches tirées au hasard : leurs 7 095 matchs actuels sont tous dans l'archive avec le même score, le même côté et le même gagnant. L'archive en contient 9 953 pour ces fiches.
- **Vitesse.** Fiche la plus chargée (294 matchs, 67 journées) : 150 ms. Face-à-face de 47 matchs : 68 ms. Une fiche doit donc être lue par saison, pas d'un seul coup sur quinze ans.

## Lire une ancienne saison

```sql
select bcr_archive.plan('2018-09-01','2019-08-31');      -- une recherche par semaine
select cron.schedule('bcr-staging-archive','* * * * *','select bcr_archive.step(30,50)');
select kind,state,count(*) from bcr_archive.queue group by 1,2;
select cron.unschedule('bcr-staging-archive');           -- quand il ne reste aucun « todo »
```

Une page à la fois, une seconde entre deux pages, jamais en même temps que `historique.sql` (même verrou). Un refus du site (401, 403, 429) met la file en état `blocked` : plus aucune page n'est demandée tant qu'une personne n'a pas compris pourquoi.

**En cours depuis le 2026-12-31 (staging).** Deux tâches temporaires : `bcr-staging-archive` lit les pages, `bcr-staging-archive-saison` planifie la saison suivante, de 2025-2026 à 2009-2010, dès que la file est vide. Elle s'arrête si la base dépasse 700 Mo (disque de 2 Go) ou si le site refuse une page. Retirer les deux à la fin :

```sql
select cron.unschedule('bcr-staging-archive'),cron.unschedule('bcr-staging-archive-saison');
```

Saison 2018-2019 : 53 recherches, 313 tournois, 494 journées, 30 minutes, aucun échec.

## Matchs publiés seulement dans les tableaux (72)

127 des 313 tournois de 2018-2019 n'ont aucune page de matchs par jour. **Même trou dans la saison en cours : 88 des 349 tournois lus.** Une partie n'a rien publié (inscriptions, échelles sans résultat) ; les autres ont leurs matchs dans l'onglet « Matches » de chaque tableau, avec scores et numéros.

- Vérifié sur deux tournois qui ont les deux : 168 matchs retrouvés, mêmes joueurs, numéros, scores et gagnants. Le terrain n'est pas publié dans les tableaux. Les pages par jour contiennent déjà tous les matchs avec un score (trois tournois vérifiés, dont un en partie), donc les tableaux ne sont lus que s'il n'y a pas de page par jour.
- Jour non publié : le match est rangé au premier jour du tournoi et `bloc` vaut `null`. L'app devra écrire « date du tournoi », pas une date exacte.

**Lecture finie le 2026-12-31** pour 2018-2019, 2025-2026 et 2026-2027 : 2 587 tableaux de 215 tournois, aucun échec. 59 tournois n'ont aucun tableau publié. Environ 19 000 matchs n'existaient que là. L'archive contient alors 144 707 matchs en 17 Mo, index compris :

| Saison | Tournois avec matchs | Matchs |
| --- | ---: | ---: |
| 2018-2019 | 241 | 49 687 |
| 2025-2026 | 224 | 64 663 |
| 2026-2027 (jusqu'à fin décembre) | 98 | 30 357 |

Il manque encore les tournois hors cote de ces deux dernières saisons, en cours de lecture. Les suites 71 à 73 n'ont pas été lancées sur le staging : elles demandent une file vide.

## Fonctions pour l'app (73)

[73](../db/backend/73_archive_api.sql) ajoute deux fonctions publiques. Aucune fonction existante ne change, l'app actuelle n'appelle donc rien de nouveau.

| Fonction | Rend |
|---|---|
| `bcr_history_v1(p_player, p_season)` | la liste des saisons, puis tous les matchs d'une saison (la plus récente par défaut) : tournoi, ville, jour, heure, tour, terrain et durée, manches, têtes de série, forfait |
| `bcr_head_to_head_v2(p_player, p_opponent, p_together, p_limit, p_offset)` | sans adversaire : adversaires (ou partenaires avec `p_together`), simple et double séparés ; avec adversaire : bilan simple, double et ensemble, et tous les matchs |

- `day_exact:false` : la source ne donne que les dates du tournoi. Une saison est nommée par son année de départ (2018 : du 1er septembre 2018 au 31 août 2019).
- Forfaits et matchs sans gagnant : montrés, jamais comptés dans un bilan.
- Fiche cachée : ni nom ni identifiant, même sous une autre orthographe du même numéro. Personne sans fiche BCR : nom publié, sans lien.
- Comparé à `bcr_head_to_head_v1` sur 300 paires de simple : aucune n'a moins de matchs ou de victoires, 2 en ont plus.
- Fiche la plus chargée, sur deux saisons : une saison en 250 à 400 ms, adversaires en 245 ms, duel en 85 ms. La limite pour un visiteur est de 3 s. La liste des adversaires grandit avec le nombre de saisons : à mesurer de nouveau quand toutes seront lues.

## Relier un match à une fiche

Même règle que `publier` : même numéro de membre **et** même nom. Un numéro sous un autre nom n'est jamais relié tout seul. 118 fiches ont ainsi 655 journées à vérifier : souvent un deuxième prénom en plus ou en moins, mais aussi deux personnes de la même famille sous un seul numéro. Il faudra une liste à confirmer dans l'admin.

## Compter les matchs de l'archive dans la cote (75)

[75](../db/backend/75_archive_seats.sql), [retrait](../db/rollback/75_archive_seats.down.sql), [tests](../db/tests/75_archive_seats.sql). Requiert [74](../db/backend/74_light_refresh.sql).

La cote n'est juste entre provinces que si les matchs de toutes les fédérations comptent ([mesures](etape-10-cotes.md)). Par le circuit actuel (`observations`, `reception`, `resultats`, `participations`), chaque match prend environ 6 500 octets, plus ses places. Depuis l'archive, il ne prend que ses places.

- Mêmes règles que le circuit actuel : tournoi reconnu, deux ou quatre joueurs avec un numéro de membre et une fiche, score complet et valide, aucun forfait.
- Une nouvelle fiche suit les règles de `rapprocher_historique`. Deux noms pour un numéro, ou deux numéros provinciaux pour un nom : le match attend. Le compte est dans `bcr_archive.seated` (`held`).
- Un match déjà intégré par le circuit actuel n'est jamais compté deux fois. Une contradiction relevée par ce circuit reste respectée.
- Un match sans jour publié (72) compte au premier jour de son tournoi.
- Un tournoi n'est relu que s'il a changé, cent tournois au plus par passage.
- **Même numéro provincial, nom écrit avec ou sans second prénom.** C'est la même personne si le numéro officiel est le même **et** si l'un des deux noms contient tous les mots de l'autre, deux mots au moins (`bcr_archive.same_member`). Sur le staging, 11 555 matchs attendaient, surtout en Alberta et dans les Maritimes ; 6 765 attendent encore. Un numéro porté par un nom vraiment différent n'est toujours jamais relié.

Vérifié en local : les mêmes 2 719 matchs fictifs, par le circuit actuel, par l'archive seule ou moitié-moitié, donnent des places, cotes, classements, divisions et jalons identiques ([comparer_75.sh](../db/replay/comparer_75.sh)).

## Vider les copies lourdes des vieux tournois (76)

[76](../db/backend/76_compact_results.sql), [retrait](../db/rollback/76_compact_results.down.sql), [tests](../db/tests/76_compact_results.sql).

Chaque nuit, `bcr_archive.compact(40)` vide les tables lourdes des tournois finis depuis plus de 60 jours, mais seulement si l'archive porte exactement les mêmes résultats, les mêmes fiches et tous les autres matchs vus. Au moindre écart, le tournoi reste tel quel et la raison est notée dans `bcr_archive.compacted`.

Un tournoi rangé garde ses places jusqu'à sa relecture (`seated.read_at = -infinity`). Sans cela, ranger plus de cent tournois d'un coup vidait les places des suivants pendant un passage : vu sur le staging le 2026-12-31, corrigé, et vérifié par la suite 76.

Les écrans lisent ensuite l'archive pour les matchs non publiés et les tours. Vérifié en local : journées, tableaux, état du tournoi, matchs du mois, page d'un match, places et cotes identiques avant et après.

Sur le staging, le 2026-12-31 : 201 tournois sur 201 rangés (24 373 matchs, 187 926 lignes effacées), aucun refusé. Places, cotes, classements et divisions identiques. Journées et tableaux de 19 tournois comparés : identiques, sauf une journée qui montre un match de plus, connu de l'archive seulement. Les tables `observations`, `participations`, `resultats` et `reception` passent de 124 à 24 Mo environ après `vacuum full`.

**Le compactage efface des lignes.** L'archive permet de tout relire, mais pas de recréer les anciennes versions d'une observation (une étiquette de tour ou une durée corrigée ensuite).

Tâches ajoutées par 76 : `archive` (lecture, une page par seconde, seulement s'il y a de quoi lire), `archive-semaine` (mardi, tournois finis la semaine d'avant), `archive-compactage` (nuit).

### Matchs récents, recherche et simple ou double (77)

[77](../db/backend/77_h2h_filters.sql), [retrait](../db/rollback/77_h2h_filters.down.sql), [tests](../db/tests/77_h2h_filters.sql). L'archive ne lit un tournoi qu'une à deux semaines après sa fin.

- Les deux fonctions ajoutent les matchs publiés par le circuit actuel dont la journée manque à l'archive, sans doublon, et répondent `recent:true`. `hour`, `place` et `round` y sont null.
- `bcr_head_to_head_v2` : `p_query` (mêmes règles que `bcr_find_profiles_v1`) et `p_kind` (`singles`, `doubles`) filtrent la liste, total et suite compris. Avec un adversaire, `p_kind` filtre aussi les matchs, pas `summary`.
- `career` et `opponent_career` : simples de toutes les saisons. `page` : `bcr_match_v1` ouvre ce match, avec `off-` devant `match` (sans, pour le premier import).
- Pas encore fait : recherche des anciens tournois par saison (`bcr_find_events_v4`) et leurs pages, demandées pour l'app iPhone.

### Bilans gardés d'avance (78)

[78](../db/backend/78_faced_sums.sql), [retrait](../db/rollback/78_faced_sums.down.sql), [tests](../db/tests/78_faced_sums.sql). Une fiche de 40 journées et plus garde son bilan par adversaire, refait chaque nuit (`keep_faced`). Un bilan dépassé n'est jamais servi : calcul direct. Fiche la plus chargée, serveur occupé : liste des adversaires de 2 108 à 443 ms. À remesurer au repos, quand tous les bilans sont écrits et toutes les saisons lues.

## Reste à faire

État au 2026-12-31, 15 h 45 UTC. Tout est sur le staging, rien en production.

1. **Lecture des saisons.** Elle tourne seule dans la base (tâches `bcr-staging-archive` et `bcr-staging-archive-saison`), sans session ouverte. 395 381 matchs lus, 0 échec ; saisons 2018-2019 et 2021-2022 à 2026-2027 présentes, 2021-2022 en cours. Elle finit à 2009-2010. Suivi : `select kind,state,count(*) from bcr_archive.queue group by 1,2` (échecs : `failed` ou `blocked`). La tâche `-saison` s'arrête si la base dépasse 700 Mo, et une file `blocked` l'arrête aussi : ne pas insister auprès du site. Une fois finie, retirer `bcr-staging-archive-saison`.
2. Ensuite, lire septembre à décembre 2026 pour tous les organisateurs (tournois hors cote compris) et remesurer `bcr_head_to_head_v2` (limite de 3 s pour un visiteur).
3. **Durée.** Une actualisation complète avec 490 nouvelles places (190 214 en tout) : 97 s sur le staging, crédit de calcul épuisé par les essais. Rien de nouveau : moins d'une seconde. À remesurer au repos, et regarder la première calibration du lundi (cinq passes, dix minutes permises).
4. **Taille.** `vacuum full` par une tâche pg_cron unique après un gros rangement : la place effacée n'est pas rendue toute seule. Les deux bases ensemble dépassent 500 Mo : une deuxième organisation gratuite pour le staging garde le coût à 0 $.
5. Suites 71 à 73 sur le staging, dans une transaction annulée, quand la file est vide.
6. Liste, pour l'administrateur, des fiches dont le numéro porte un autre nom dans l'archive. 6 765 matchs attendent encore une identité.
7. Brancher l'app sur `bcr_history_v1` et `bcr_head_to_head_v2` (travail du frontend, sur demande de JN).
8. **Production** : une seule carte de décision pour JN (67 à 76, lecture des saisons, rangement). 76 efface des lignes. Ne pas publier le site admin de cette branche avant 67. Post Instagram sur la cote à corriger.
