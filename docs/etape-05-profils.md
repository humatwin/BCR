# Étape 5/20 • Profils et chronologie BCR

La migration 10 est installée sur le projet de staging `tfhofsevbgrdeypryuqk`. Les identifiants sportifs et les résultats existants sont conservés. Aucun compte BCR ne découle d'une importation. En production, la dernière inspection des seules quantités a trouvé 2 335 clés de membre avec nom au format attendu et 1 291 autres fiches. Ces chiffres ne garantissent aucune association.

## Accès et décisions

- Le répertoire est public, y compris pour les joueurs sans compte, les amateurs et les fiches sans numéro. La recherche et la chronologie sont ouvertes aux invités. Un blocage explicite de diffusion dans `player_settings` reste prioritaire. Aucun réglage personnel ne rend la fiche sportive privée. Les règles existantes des favoris et des mandats parentaux ne changent pas.
- La première association exige une session BCR confirmée en mode d'accès athlète, le nom complet et le numéro Badminton Canada. Le serveur conserve les zéros initiaux du numéro et reprend la normalisation existante des noms. Aucune recherche approximative. Les conflits avec les candidats en attente ou la liste ABC bloquent l'association directe.
- `linked` indique une déclaration personnelle. **Le premier demandeur peut usurper une fiche s'il connaît les deux renseignements.** Aucun badge officiel, autorisation parentale, preuve fédérale ou droit sur un original n'est accordé. Ne jamais qualifier la personne de vérifiée à partir de cet état. `approved` désigne une décision documentée de l'administrateur après examen manuel.
- Une fiche de compétition, un numéro, un compte et une empreinte de courriel confirmé ne peuvent avoir qu'un seul lien actif chacun. Le courriel vient de Supabase Auth. Son empreinte reste privée. Un nouvel appareil sur le même compte peut retrouver la fiche. Un changement d'adresse bloque l'accès à la personnalisation de la fiche officielle et maintient sa réservation jusqu'à examen.
- Une fiche amateur et une fiche officielle peuvent coexister sur un compte. Chacune conserve son identifiant et son historique. Aucun score ni classement n'est créé à l'inscription. Les résultats amateurs et l'extension du calcul de cote relèvent des étapes 8 à 10.
- Les champs personnalisés d'un compte déclaré mineur ne sont visibles que par son titulaire. La fiche sportive reste consultable. Ne pas inscrire de coordonnées privées dans un nom public. L'âge déclaré ne vérifie pas l'identité. Revoir la protection des mineurs et les autorisations avant une ouverture réelle.

## Transport

Envoyer `POST /rest/v1/rpc/<nom>` avec `Content-Type: application/json` et `apikey` publiable du projet. Les opérations personnelles et administratives exigent `Authorization: Bearer <JWT>`. Vérifier le statut HTTP et le champ `ok`. Éviter tout cache partagé des réponses contenant `can_edit` ou des champs personnels. Ne jamais enregistrer les corps de demande dans les journaux.

Les exemples emploient des identifiants fictifs. Les extraits de réponse illustrent les champs utiles.

### Parcours de l'athlète

1. Appeler `bcr_me_v1` après connexion et inscription. `{"athlete_id":null,"amateur_id":null,"association":null}` signifie qu'aucune fiche n'est actuellement accessible en gestion. Présenter le formulaire seulement au besoin.
2. Utiliser une des opérations suivantes puis relire `bcr_me_v1`. Le champ `association` vaut `linked`, `approved` ou `null`. La présence du rôle athlète seul ne donne aucun droit sur une fiche existante.

| RPC | Demande | Résultat |
| --- | --- | --- |
| `bcr_claim_profile_v1` | `{"p_name":"Éloïse Jean-Pierre","p_member":"QC00006"}` | `{"ok":true,"id_bcr":"BCR-00000000-0000-4000-8000-000000000001","status":"linked"}` |
| `bcr_amateur_create_v1` | `{"p_name":"Nom public"}` | `{"ok":true,"id_bcr":"BCR-00000000-0000-4000-8000-000000000002","status":"amateur"}` |
| `bcr_request_profile_v1` | `{"p_player":"BCR-00000000-0000-4000-8000-000000000001"}` | `{"ok":true,"case_id":"00000000-0000-4000-8000-000000000003","status":"pending"}` |

La création amateur renvoie la fiche existante en cas de répétition. Un titulaire déjà associé à une fiche de compétition ne peut pas créer une nouvelle fiche amateur. La demande manuelle convient aux profils sans numéro exploitable, aux discordances et aux contestations. Maximum trois demandes ouvertes par compte. Une répétition renvoie le même dossier. La demande ne crée aucun droit et ne réserve pas la fiche.

### Consulter

| RPC | Demande | Extrait de réponse |
| --- | --- | --- |
| `bcr_find_profiles_v1` | `{"p_query":"Élo","p_limit":20,"p_offset":0}` | `{"ok":true,"items":[{"id_bcr":"BCR-00000000-0000-4000-8000-000000000001","name":"Éloïse Jean-Pierre","kind":"competition"}]}` |

Recherche (correctif du 2026-12-16, `bcr_profiles_v1_search_words`) : chaque mot cherché doit commencer un mot du nom, dans n'importe quel ordre ; accents, majuscules et traits d'union ignorés. « normandin », « normandin jean » et « Jean-Nicolas » trouvent « Jean-Nicolas Normandin ». Les noms qui commencent par la recherche passent en premier. Au plus 6 mots, une recherche sans lettre ni chiffre est refusée (`invalid_input`). Aucun numéro de membre n'est cherché ni renvoyé. Tests : `db/tests/recherche.sql` (tourne aussi sur un staging rempli). Environ 20 ms sur 2 756 fiches.
| `bcr_profile_v1` | `{"p_player":"BCR-00000000-0000-4000-8000-000000000001"}` | `{"ok":true,"name":"Éloïse Jean-Pierre","kind":"competition","fields":{},"ratings":[],"can_edit":true,"revision":0}` |
| `bcr_profile_timeline_v1` | `{"p_player":"BCR-00000000-0000-4000-8000-000000000001","p_limit":20,"p_offset":0}` | `{"ok":true,"snapshot":null,"items":[],"next_offset":null}` |

Recherche par début du nom enregistré, deux caractères minimum, sans distinction de casse. Les homonymes sont départagés par identifiant BCR. Limite de 50 éléments par page. La liste des cotes résume chaque catégorie avec `pool`, `rating`, `uncertainty`, `matches`, `version`. Les [statistiques détaillées existantes](backend-interface.md) restent accessibles après connexion.

La chronologie réunit les matchs validés et les périodes Glicko-2, les plus récents en premier. Une ligne `match` fournit le jour, l'UUID du tournoi, la discipline, le côté, le résultat et les manches dans l'ordre de la source. Une ligne `rating` fournit le lundi de la semaine, la catégorie, la cote, l'incertitude et le nombre de matchs. La semaine ne représente pas l'heure du match. Passer le `snapshot` complet comme `p_snapshot` avec le prochain `p_offset`. Repartir à zéro si le lot change. Aucun podium ou classement historique déduit d'un simple résultat.

### Personnaliser

Envoyer à `bcr_update_profile_v1` une modification partielle avec la révision de la dernière lecture. Exemple

```json
{
  "p_player": "BCR-00000000-0000-4000-8000-000000000001",
  "p_revision": 0,
  "p_patch": {
    "bio": "Je joue surtout en double.",
    "city": "Montréal",
    "province": "QC",
    "club": "Club exemple",
    "hand": "right",
    "disciplines": ["doubles","mixed"],
    "racket_brand": "Marque",
    "racket_model": "Modèle",
    "sponsors": ["Partenaire"],
    "instagram": "https://www.instagram.com/exemple",
    "tiktok": "https://www.tiktok.com/@exemple",
    "youtube": "https://www.youtube.com/@exemple"
  }
}
```

Réponse `{"ok":true,"revision":1}`. Un champ absent reste intact, une valeur JSON `null` l'efface. Accepter `left`, `right`, `both` et les disciplines `singles`, `doubles`, `mixed`. Biographie de 500 caractères maximum, dix commanditaires au maximum. Le club affiché n'accorde aucun accès à sa gestion. Afficher en texte simple. Le nom sportif, l'identifiant, les résultats, les cotes et la visibilité ne font pas partie du formulaire.

Les champs `avatar` et `cover` reçoivent chacun l'UUID d'un média prêt, du bon type, appartenant au compte. Utiliser le [service média](etape-03-stockage.md) avec `p_use:"avatar"` ou `p_use:"cover"` sans cible tierce. Une place par type et par athlète. La publication exige une variante autorisée. Avant le traitement de l'étape 7, ne pas afficher un original à sa place. Les liens signés du service média exigent toujours une session. Les UUID de photos supprimées ou absentes sont filtrés à la lecture.

### Examen administratif

Le propriétaire doit recevoir son rôle d'administrateur en privé selon le guide Auth. Aucun compte réel n'a été créé. Vérifier la demande par un canal indépendant et ne conserver qu'une référence opaque à la décision.

1. `bcr_admin_profile_cases_v1` avec `{"p_limit":25,"p_offset":0}` renvoie les demandes en attente. Ajouter `p_player` pour trouver aussi le lien actif d'un joueur. Réponse `{"ok":true,"items":[{"case_id":"00000000-0000-4000-8000-000000000003","status":"pending","active_case":null}]}`. Chaque élément comprend également le nom, l'identifiant BCR, l'UUID du compte demandeur et la date.
2. `bcr_admin_review_profile_v1` avec `{"p_case":"00000000-0000-4000-8000-000000000003","p_action":"approve","p_evidence":"00000000-0000-4000-8000-000000000004"}` renvoie `{"ok":true,"id_bcr":"BCR-00000000-0000-4000-8000-000000000001","action":"approve"}`.
3. Pour remplacer le titulaire, fournir en plus `p_expected_owner` égal à **l'identifiant du dossier actif** affiché dans `active_case`. Si l'association a changé depuis la lecture, recharger avant toute décision. L'ancien lien et les champs de personnalisation de la fiche sont retirés dans la même transaction. Les médias du titulaire précédent ne sont pas transmis au nouveau. Les résultats et l'historique amateur demeurent.
4. `reject` ferme une demande. `detach` prend le dossier actif et bloque une nouvelle attribution automatique de cette fiche. Toute nouvelle attribution passe par l'administrateur. L'administrateur ne peut pas approuver sa propre demande. Chaque décision réussie est tracée.

### Refus à prévoir

`unavailable` regroupe numéro absent, nom incompatible, collision et indisponibilité de la fiche sans révéler l'adresse associée. `conflict` impose une relecture. `invalid_input` indique une donnée ou une pagination invalide. `role_denied` impose de contrôler la session et le rôle. `rate_limited` limite les écritures à 20 par minute par compte. Prévoir également une limite de lecture à la passerelle avant exposition publique.

### Vérification

1. Sur environnement isolé après 09, appliquer [10](../db/backend/10_profiles.sql) en transaction. Ne pas rejouer sur le staging déjà migré. La migration s'arrête si des liens approuvés ou en attente demandent de réconcilier leur ancien courriel. Le [retrait](../db/rollback/10_profiles.down.sql) refuse des données présentes.
2. Exécuter [les essais 10](../db/tests/10_profiles.sql) en entier sur staging vide. Attendre `bcr_profiles_10 = OK` puis annulation des données. Pour la concurrence sur une base jetable, exécuter successivement le script de préparation, A et B dans deux connexions simultanées puis impérativement le nettoyage [dans ce dossier](../db/tests/profile_race). Seul ce test conserve brièvement deux comptes fictifs sans mots de passe afin de partager la même fiche entre connexions. Vérifier un gagnant et zéro lien résiduel.
3. Dans `backend/media`, installer avec `npm ci --ignore-scripts --no-audit --no-fund`. Depuis la racine exécuter `node --test backend/media/media.test.mjs backend/analytics/performance.test.mjs`. Le serveur écoute localement. Les requêtes Supabase du SDK sont simulées.
4. Lors d'un futur essai HTTP autorisé, vérifier l'annuaire avant connexion, les deux homonymes puis l'association, le refus de la seconde adresse, la révision périmée et la contestation. Refaire la lecture après transfert avec les deux sessions et confirmer que les contenus du précédent titulaire ne sont pas conservés sur la fiche.
