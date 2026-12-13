# Sherbrooke 2026 · Pilote PostgreSQL 16

[Exécution réussie sur GitHub Actions](https://github.com/humatwin/BCR/actions/runs/49178376889) · [Modèle](modele-conceptuel.md) · [Import](pilote.mjs)

Le 13 décembre 2026, le pilote a chargé deux relevés publics dans un schéma PostgreSQL isolé, puis rejoué le même lot. Les 15 assertions SQL sont passées à chaque passage. Le journal confirme 121 tableaux et une variation en DMC de 32 à 31 entre les relevés A et B. Les 51 vérifications du modèle historique sont exécutées séparément sur SQLite. Le programme Node rejette aussi cinq cas de données invalides avant génération du SQL.

| Indicateur | [A](sherbrooke-2026.json) | [B](sherbrooke-b.json) |
|---|---:|---:|
| Épreuves | 15 | 15 |
| Tableaux annoncés | 121 | 121 |
| Joueurs annoncés | 270 | 269 |
| Entrées générales | 274 | 274 |
| Somme des inscriptions par épreuve | 451 | 450 |
| Inscriptions en double masculin C | 32 | 31 |

Les deux lectures de la [page des épreuves](https://badmintoncanada.tournamentsoftware.com/sport/events.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c) diffèrent. Les lettres indiquent l’ordre de lecture, sans garantie sur l’ordre des mises à jour du site. On ne peut pas conclure qu’un joueur s’est retiré. Les entrées générales et la somme par épreuve restent deux mesures distinctes.

Les 121 lignes des [tableaux](https://badmintoncanada.tournamentsoftware.com/sport/draws.aspx?id=51c05b7a-e9c0-4bf3-8cae-603eaf68474c) sont jointes au relevé B. Chaque ligne conserve le libellé, la capacité, le format, la phase et la consolation vide. Un tableau est identifié ici par son libellé dans son épreuve. Remplacer ces clés locales par les liens source validés avant de traiter des renommages. Les identifiants numériques internes sont réservés à cette base isolée.

## Reproduction

Avec Node.js 24 depuis la racine du dépôt, lancer `node docs/data/pilote.mjs` pour le contrôle local SQLite. Pour PostgreSQL 16, utiliser une base de test vide. Le script crée le schéma bcr_sherbrooke et rejoue le lot deux fois dans une transaction. Si le schéma existe déjà, la création échoue sans remplacer les données existantes.

```bash
set -eo pipefail
node docs/data/pilote.mjs --postgres | psql -X -v ON_ERROR_STOP=1 -q
```

### Option locale avec volume Docker

Depuis docs/data, définir BCR_PG_PASSWORD dans le gestionnaire de secrets local avant la première initialisation. Cette variante Docker Compose n’a pas été exécutée sur le poste de développement. Le service ne publie aucun port et le volume survit à l’arrêt du conteneur.

```bash
set -eo pipefail
docker compose up -d --wait
node pilote.mjs --postgres | docker compose exec -T db psql -X -U bcr -d bcr -v ON_ERROR_STOP=1 -q
docker compose exec -T db psql -X -U bcr -d bcr -c "SELECT * FROM bcr_sherbrooke.pilot_changes"
```

## Recherche vérifiable

```sql
SELECT label, format_name, phase, capacity
FROM bcr_sherbrooke.pilot_search
WHERE city = 'Sherbrooke' AND discipline = 'MD' AND tier = 'C'
ORDER BY label;
```

Résultat attendu de 11 tableaux. L’import traite des relevés figés. Il ne synchronise pas le site et ne charge aucun profil, match ou résultat individuel. Le service PostgreSQL du test est temporaire. Aucun déploiement Supabase, droit de redistribution ni accès à un flux direct ne découle de cette vérification.
