# Sauvegarde de la production sur le Mac

Choix de JN le 2026-12-26 : copie gratuite sur son Mac « pour l'instant », au lieu du forfait Supabase Pro.

- **Quand** : une copie par jour. launchd essaie chaque heure et à l'ouverture de session ; le script s'arrête si la dernière copie réussie a moins de 20 h. Le Mac doit être allumé, session ouverte, avec Internet.
- **Où** : `~/BCR-sauvegardes` (accès réservé au compte). Jamais dans Git, iCloud ou un dossier partagé : les copies contiennent les courriels et les mots de passe hachés des comptes.
- **Contenu** : schémas `bcr_*`, `public`, `auth`, `storage` et `supabase_migrations`, et la liste des tâches pg_cron dans `*.taches.csv`.
- **Absent** : les fichiers du stockage (photos de profil, photos, vidéos), les secrets Supabase, les réglages Auth et les fonctions Edge (leur code est dans Git, sauf `bcr-handoff`, sur `dev/frontend`).
- **Conservation** : 14 dernières copies et la première de chacun des 12 derniers mois. Une copie illisible ou incomplète est rejetée.
- **Alerte** : notification du Mac si aucune copie n'a réussi depuis 2 jours. Journal : `~/BCR-sauvegardes/journal.log`.

## Installation

1. PostgreSQL 17 ou plus récent (`brew install postgresql@17`) ; il n'a pas besoin de tourner.
2. `~/Library/Application Support/BCR-sauvegardes/config`, sans mot de passe :

   ```sh
   PGHOST=<hôte du « Session pooler », Supabase › Connect>
   PGPORT=5432
   PGUSER=postgres.lzqcugneykyvfzttbjdm
   PGDATABASE=postgres
   PG_BIN=/opt/homebrew/opt/postgresql@17/bin
   ```

3. Ouvrir `activer.command` : mot de passe rangé dans le trousseau, première copie, essai de restauration, tâche `ca.bcrapp.sauvegarde`.

Copie immédiate : `sauvegarder.sh --force`. Arrêt : `launchctl bootout gui/$(id -u)/ca.bcrapp.sauvegarde`, puis supprimer `~/Library/LaunchAgents/ca.bcrapp.sauvegarde.plist`.

## Restaurer

`essai-restauration.sh` restaure la dernière copie dans un PostgreSQL local temporaire, sans toucher à Supabase. Une vraie restauration se fait d'abord dans un nouveau projet Supabase, jamais par-dessus la production sans l'accord de JN. Activer d'abord les extensions `pg_trgm`, `unaccent`, `http` et `pg_cron`. `auth` et `storage` y existent déjà : n'y charger que les données. Cette procédure n'a pas encore été répétée sur un projet Supabase.
