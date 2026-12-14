# BCR APP — Étape 1/20, schéma central

Migration 06 appliquée au staging le 14 décembre 2026 sur la branche dev/backend. Aucun changement en production. Les migrations 01 à 05 et les schémas privés BCR doivent déjà être présents. Ce jalon ne crée aucun endpoint HTTP et ne modifie aucune RPC existante. Les exemples ci-dessous sont des requêtes SQL réservées au propriétaire de la base de staging.

## Modèle

| Objet privé | Garantie |
| --- | --- |
| users | Une ligne par compte Supabase Auth, sans mot de passe ni adresse dupliqués. Aucun compte créé à partir des profils sportifs. |
| user_roles | Rôles cumulables. Visiteur sans compte, aucune ligne. Le rôle choisi à l'écran ne constitue pas une autorisation. |
| photographer_contracts, photographer_acceptances | Texte et version conservés, case explicitement vraie et date fixée par la base. Le rôle photographe exige la preuve du même compte pour la version indiquée. Aucune validation administrative du photographe. |
| players, player_settings | Vue sur bcr_actif.registre avec visibilité privée par défaut dans ce modèle. Les identifiants sportifs existants restent intacts. |
| amateur_profiles, player_claims | Profil amateur lié à la clé interne amateur suivi du séparateur vertical et de l'UUID du compte. Une seule revendication de compétition active par compte et par joueur. Les deux parcours peuvent coexister sans fusion automatique. |
| identity_verifications | Preuve liée au compte, au joueur et au motif. Référence opaque uniquement. Vérification manuelle par un administrateur distinct. La méthode badminton_canada réserve une future intégration. |
| favorites, visible_favorites, guardians | Un favori ne donne aucun droit. Relire visible_favorites pour respecter une perte de visibilité. Un parent vérifié peut suivre un enfant privé. Une preuve de tutelle ne permet pas de revendiquer le profil comme athlète. |
| clubs, club_members, club_coaches | Plusieurs clubs par entraîneur, validation administrative par club. Un joueur peut être membre sans compte. |
| events, matches | L'événement sportif reprend l'UUID source. Les matchs proviennent de matchs_lies. Aucune nouvelle copie des scores ni import du calendrier. |
| rating_history, ratings | Historique Glicko-2 v1 et dernière période jouée par profil, groupe et version. Le double mixte reste inclus dans le double à ce stade. |
| media, media_players | Métadonnées privées, auteur et contrat au moment du dépôt. Une attribution avec match exige le bon événement et une participation réelle. Une attribution seule n'autorise aucune diffusion. |

Les 16 tables ont la sécurité par ligne activée sans politique cliente. Les cinq vues appliquent les droits de l'appelant. Aucun droit direct pour anon, authenticated ou service_role. Les écritures passent à terme par des opérations serveur autorisées. Les contraintes protègent les relations, elles ne prouvent pas à elles seules la provenance d'une requête.

## Contrat photographe

Aucun texte commercial n'a été publié. La case devra être vide par défaut. Le futur serveur doit identifier l'utilisateur depuis sa session, afficher le texte exact de la version proposée et vérifier la version reçue. Une acceptation et l'attribution du rôle devront appartenir à la même transaction. Une demande répétée devra retrouver la preuve existante. Le rôle peut être retiré sans effacer l'acceptation ni modifier l'auteur des dépôts passés. Le choix de la version applicable et les règles de renouvellement restent à définir. Le contrat photographe ne vaut pas consentement des joueurs photographiés.

## Vérification manuelle en staging

1. Ouvrir l'éditeur SQL du projet de staging tfhofsevbgrdeypryuqk. Confirmer le projet dans la barre de navigation. Ne pas réappliquer 06 sur le staging installé.
2. Exécuter cette lecture du catalogue. Résultat attendu sur cette version, 16 tables, 16 protégées, 5 vues et deux valeurs false.

```sql
select count(*) filter(where relkind='r') as tables,
       count(*) filter(where relkind='r' and relrowsecurity) as rls,
       count(*) filter(where relkind='v') as vues,
       has_schema_privilege('anon','bcr_app','usage') as anonyme,
       has_schema_privilege('authenticated','bcr_app','usage') as connecte
from pg_class where relnamespace='bcr_app'::regnamespace;
```

3. Sur staging vide sans automatisation, exécuter en entier [06_central.sql de tests](../db/tests/06_central.sql) dans une seule session. Il utilise des comptes fictifs et annule toutes les écritures. En cas d'erreur, annuler la transaction avant une nouvelle tentative. Dernière ligne attendue avant ROLLBACK.

```json
{"resultat":"OK","comptes":4,"clubs_geres":2,"attributions":2}
```

4. Vérifier dans ce test le refus d'une case manquante ou fausse, d'un autre signataire ou d'une autre version. Vérifier aussi le suivi privé, les homonymes, la double propriété, l'historique amateur, la gestion de deux clubs et l'attribution à un joueur absent du match.
5. Exécuter le test de non-régression [04_player_api.sql](../db/tests/04_player_api.sql) sur le même staging vide. Le résultat confirme les droits, réponses et pages des RPC existantes. Les exemples HTTP existants restent dans [le contrat joueur](backend-interface.md).
6. Vérifier que les données de test ont disparu. Le résultat attendu est zéro dans les quatre colonnes.

```sql
select (select count(*) from bcr_app.users) as comptes,
       (select count(*) from bcr_app.photographer_acceptances) as acceptations,
       (select count(*) from bcr_actif.registre) as profils,
       (select count(*) from bcr_app.media) as medias;
```

## Installation et réversibilité

Sur une base de répétition vide au niveau 05, appliquer [06_central.sql](../db/backend/06_central.sql) une seule fois dans une transaction. Pour retirer uniquement cette migration, utiliser [06_central.down.sql](../db/rollback/06_central.down.sql) dans une transaction dédiée. Le script verrouille les tables et refuse la suppression dès qu'une ligne existe. Les dépendances ultérieures sont protégées par RESTRICT. Après une mise en service avec données, préparer une migration de conservation adaptée avant tout retrait.

## Limites du jalon

Aucun nouveau compte réel, secret, document d'identité, objet de stockage, règlement commercial ou connexion à Badminton Canada. La création et la révocation des rôles par un utilisateur, la preuve de session, les permissions par action et les erreurs HTTP relèvent de l'étape 2 ou des parcours concernés. Pour les changements de rôle, tenir compte des relations actives de tutelle, de club et de profil avant un retrait. Les règles d'effacement et de conservation doivent être définies avant l'arrivée de données réelles. Les essais ne constituent ni un test de charge à 100 000 comptes ni une validation juridique.
