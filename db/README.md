# BCR · Collecte privée

Installé dans Supabase le 13 décembre 2026, PostgreSQL 17.12. Le schéma bcr_sync fonctionne indépendamment du pilote bcr_sherbrooke. Ne jamais lancer le pilote dans ce schéma.

## Installation sur un projet vierge

Exécuter [collecteurs.sql](collecteurs.sql) une seule fois avec le rôle administrateur Supabase. Les extensions http, pg_cron, pg_trgm et unaccent doivent être disponibles. Pour initialiser et contrôler les données avant de programmer les mises à jour, exécuter les commandes suivantes séparément.

```sql
select bcr_sync.refresh_feed('ca');
select bcr_sync.refresh_feed('qc');
select id,src,at_utc,state,n,version_id,reason from bcr_sync.runs order by id desc limit 10;
```

Après vérification, [planification.sql](planification.sql) configure la recherche et deux tâches nommées dans pg_cron. Le projet actuel utilise GMT. Chaque jour, le calendrier est relu à 10 h 10 UTC et le classement à 10 h 25 UTC. Pour suspendre une tâche, utiliser le tableau de bord Cron de Supabase. Aucune clé de service n’est nécessaire dans GitHub.

## Exploitation

```sql
select * from bcr_sync.current_versions;
select * from bcr_sync.search('quebec abc');
select count(*) from bcr_sync.review_abc;
select jobname,active,schedule from cron.job where jobname like 'bcr-%';
select j.jobname, d.start_time, d.status, d.return_message
from cron.job_run_details d join cron.job j using(jobid)
where j.jobname like 'bcr-%' order by d.start_time desc limit 10;
```

Contrôler les deux journaux. Un appel Cron réussi peut correspondre à un lot rejeté. Dans runs, published crée une version, unchanged référence la précédente et rejected conserve la dernière valide. Une erreur de connexion ou une annulation SQL peut interrompre la transaction avant journalisation. Surveiller également les sources sans succès depuis plus de 26 heures. Pas d’alerte externe configurée.

## Périmètre

- [Canada](https://www.badminton.ca/tournaments/) couvre la liste retournée par défaut, via son formulaire de pagination de 100 résultats, maximum 10 pages. Le calendrier est une fenêtre mobile. Les anciennes versions restent dans tournaments. Conserver les dates brutes et traiter le 1er janvier 9999 comme fin inconnue. Le calendrier n’est pas une archive exhaustive.
- [Québec](https://www.badmintonquebec.com/classement-elite-abc-2026-2027) couvre les 13 colonnes ABC. L’URL de saison bascule le 1er septembre, heure de Montréal. Vérifier la nouvelle URL à chaque saison. Les clés sont numéro de membre et classe par version. Un même numéro peut avoir plusieurs classes. Les valeurs -1 restent brutes. Une classe sans suffixe, un nom vide ou une cote négative déclenchent un signalement dans review_abc. Exclure ces anomalies des calculs tant que leur sens reste incertain.
- Les collecteurs refusent les réponses vides, les doublons de clés, les écarts entre compteurs et le recul de plus de 30 % du volume. Ce seuil est un choix de prudence à revoir lors d’un changement de saison. Une modification de structure HTML peut nécessiter une nouvelle version des parseurs.
- Les accès anon et authenticated sont fermés. La recherche interne renvoie des clés de source, à ne pas publier telles quelles. Pas de rapprochement automatique avec un profil national. Les quatre pages initiales de diagnostic restent dans la table privée stage sur le projet de développement, hors chemin de synchronisation.
- Aucun parcours automatisé des pages /sport/, /ranking/ ou /player/ exclues par les consignes des sites. Les résultats détaillés et le pointage restent à intégrer avec un flux autorisé. Les droits de redistribution commerciale restent à confirmer.

## Vérification initiale

Deux passages sur chaque source ont donné 181 tournois et 886 lignes ABC pour 757 numéros distincts, dont 8 lignes à examiner. Les seconds passages ont renvoyé unchanged. Une simulation transactionnelle de page ABC tronquée a conservé les 886 lignes. Les recherches « ABC Québec » et « quebec abc » ont renvoyé chacune 7 tournois. Les premiers passages planifiés restent à observer.
