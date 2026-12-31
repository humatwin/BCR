# Archive compacte des matchs

Demande de JN, 2026-12-31 : garder tous les matchs publiés, de toutes les saisons, sans plan payant et sans moins d'information qu'aujourd'hui. Migrations [70](../db/backend/70_match_archive.sql), [71](../db/backend/71_archive_reader.sql) et [72](../db/backend/72_archive_draws.sql). **Staging seulement.** Aucune page de l'app ne lit encore l'archive.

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

## Relier un match à une fiche

Même règle que `publier` : même numéro de membre **et** même nom. Un numéro sous un autre nom n'est jamais relié tout seul. 118 fiches ont ainsi 655 journées à vérifier : souvent un deuxième prénom en plus ou en moins, mais aussi deux personnes de la même famille sous un seul numéro. Il faudra une liste à confirmer dans l'admin.

## Reste à faire

1. Finir la lecture des saisons depuis 2009-2010, puis de septembre à décembre 2026 (tournois hors cote compris).
2. Lire l'archive dans les fiches et le face-à-face (simple, double, mixte), avec le même contrat public ou un contrat additif.
3. Décider si les matchs des tableaux de la saison en cours comptent pour la cote.
4. Production : après accord de JN sur une carte de décision.
