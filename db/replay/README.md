# Rejouer la base en local

Base PostgreSQL jetable, sans donnée réelle : tout le schéma est rejoué en trois secondes, puis rempli de matchs fictifs.
Les fonctions de statistiques et la vue `eligible_v1` obtenues ont la même empreinte que celles du staging (2026-12-31).

```bash
export PGHOST=/tmp/pg70 PGPORT=5470 PGUSER=postgres   # un PostgreSQL 16 ou 17 local, jamais Supabase
bash db/replay/rejouer.sh bcr          # schéma jusqu'à la dernière migration
bash db/replay/rejouer.sh bcr 73       # schéma jusqu'à 73 comprise
psql -d bcr -v weeks=68 -v players=160 -v per=40 -f db/replay/matchs_fictifs.sql
bash db/replay/comparer_74.sh          # 74 : ancienne et nouvelle actualisation, mêmes résultats
bash db/replay/comparer_75.sh          # 75 : circuit actuel ou archive, mêmes places et mêmes cotes
```

- `simulacres.sql` remplace Supabase (auth, storage, vault, cron, http). Aucun appel réseau : `http` renvoie vide.
- Les migrations 48, 52, 55, 57, 58, 62, 63 et 65 ne passent pas ici : elles dépendent d'objets installés hors dépôt
  ([liste](../../docs/changements-hors-depot-2026-12.md)). `rejouer.sh` les nomme et continue ; les autres doivent passer.
- Le script efface et recrée la base nommée. Il refuse un hôte qui n'est pas local.
