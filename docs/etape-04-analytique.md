# Étape 4/20 • Mesures d'utilisation BCR

Staging uniquement. Migration 09 installée après 08. Le suivi n'envoie aucun événement tant que le client ne l'appelle pas. Aucun service tiers, achat ou job. L'analytique sportive et les événements de tournoi restent indépendants.

## Ce qui est compté

- Un compte est une inscription BCR terminée, même sans rôle. Un joueur du registre peut exister sans compte. Les rôles actifs se cumulent, les comptes distincts ne sont comptés qu'une fois par fenêtre.
- Les dates suivent Montréal. Les fenêtres mobiles de 1, 7 et 30 jours incluent aujourd'hui. `open` mesure le passage au premier plan. `interaction` et les usages de fonctionnalités mesurent un geste volontaire. Une personne peut être active sans ouverture enregistrée et inversement. Ne pas envoyer un deuxième événement générique pour le même geste.
- La rétention mesure le retour exactement à J+1, J+7 et J+30 après la date d'inscription BCR. Pour chaque cohorte, le dénominateur est le nombre total d'inscrits ce jour-là. Les refus de mesure peuvent donc réduire le taux observé. Un jour inachevé ou futur donne `null`. Les jours sans inscriptions sont omis des cohortes.
- La conversion invitée est attribuée à la date de première observation du jeton sur 90 jours. L'inscription doit suivre cette visite dans les sept jours et être signalée dans les 24 heures suivant la création du compte. Un compte et un jeton ne comptent qu'une fois. Une cohorte récente peut encore évoluer. Une installation n'est pas une personne unique.
- Les statistiques de popularité totalisent les consultations, répétitions incluses. Les classements individuels sont réservés aux profils actuellement publics. L'ordre d'égalité est déterministe. Les vues ne contiennent aucune référence au visiteur.
- La dernière province volontairement fournie dans la période et les rattachements actuels aux clubs concernent les comptes actifs. Les clubs regroupent les entraîneurs vérifiés, profils amateurs et titulaires approuvés, sans doublon interne. Un compte peut intervenir dans plusieurs clubs. Aucune inférence géographique à partir du numéro de membre. Les valeurs manquantes sont omises.
- Le taux de revendication actuel utilise les liens approuvés de 06 et les fiches du registre hors amateurs. Adapter sa source à l'association directe lors de l'étape 5. `paid_subscribers` reste nul jusqu'à l'étape 18. Un dénominateur vide produit un taux nul au sens JSON. Une liste vide signifie qu'aucun signal n'est disponible. Une série à zéro indique zéro observation, sans garantir que le client est instrumenté.

## Contrat des RPC

Envoyer `POST /rest/v1/rpc/<nom>`, `Content-Type: application/json` et `apikey` publiable. Pour les comptes, ajouter `Authorization: Bearer <JWT>`. Les trois lectures administratives nécessitent une session confirmée et active du seul administrateur. Vérifier le statut HTTP puis `ok`. Les refus métier reprennent les [erreurs bilingues de 07](etape-02-auth.md). Ne pas mettre les réponses en cache partagé.

### bcr_track_event_v1

Exemples de corps indépendants. Réponse usuelle `{"ok":true}`. Sans accord explicite, réponse `{"ok":true,"tracked":false}` et aucune mesure d'usage écrite.

| Moment | Corps JSON |
| --- | --- |
| Ouverture d'un compte, province facultative | `{"p_event":"open","p_consent":true,"p_province":"QC"}` |
| Consultation du classement | `{"p_event":"rankings","p_consent":true}` |
| Fiche publique existante | `{"p_event":"profile","p_consent":true,"p_player":"BCR-00000000-0000-4000-a000-000000000001"}` |
| Première visite sans connexion | `{"p_event":"open","p_consent":true,"p_guest":"00000000-0000-4000-8000-000000000001"}` |
| Après onboarding du nouveau compte | `{"p_event":"signup","p_consent":true,"p_guest":"00000000-0000-4000-8000-000000000001"}` |

Les identifiants ci-dessus sont fictifs. Les autres valeurs permises sont `interaction`, `stats`, `matches`, `photos`, `tournaments`, `search`. Ne transmettre ni termes de recherche ni texte libre. Seule une ouverture authentifiée accepte une province canadienne à deux lettres. L'appel `signup` ne crée aucun compte et sa réponse ne révèle pas si la corrélation a réussi.

**Vie privée.** Le client doit recueillir l'accord applicable avant toute mesure, y compris pour les mineurs, et proposer un retrait. Générer après accord un UUID v4 aléatoire local par navigateur ou installation. Le garder au maximum 90 jours, l'effacer après conversion, connexion ou retrait et ne pas l'utiliser comme identifiant de compte. Ne pas appeler le suivi en cas de refus. La base ne conserve que des pseudonymes distincts pour invités et membres, sans table de correspondance entre eux. Cette mesure est pseudonyme. Les compteurs détaillés sont privés, sans historique individuel des fiches consultées, IP, courriel, GPS ou empreinte de navigateur. Vérifier séparément les journaux de la passerelle avant ouverture. Voir les [orientations de la Commission d'accès à l'information](https://www.cai.gouv.qc.ca/protection-renseignements-personnels/information-entreprises-privees/collecte-renseignements-personnels_entreprises).

Garde-fous de staging de 300 appels de mesure courants par acteur et jour et 2 000 jetons invités distincts par jour. Les appels de conversion sont contrôlés séparément. Les signaux clients sont déclaratifs et ne servent jamais à attribuer un droit. Prévoir une limitation par IP à la passerelle avant exposition publique.

### bcr_admin_metrics_v1

Requête `{"p_days":30,"p_limit":10,"p_offset":0}`. Fenêtre de 1 à 90 jours. Les classements des profils et des clubs partagent la même pagination, de 1 à 50 éléments. Les fenêtres d'activité et d'inscription demeurent fixes. Extrait illustratif

```json
{
  "ok":true,"accounts":3,"signups":{"1":0,"7":2,"30":2},
  "activity":{"7":{"member_open":2,"member_engaged":1,"guest_open":1,"guest_engaged":1}},
  "guest_cohort":{"visitors":2,"converted":1,"conversion_pct":50},
  "profiles":{"eligible":2,"claimed":1,"claimed_pct":50},
  "paid_subscribers":null,"roles":{"coach":1,"athlete":1,"admin":1,"parent":1},
  "provinces":{"QC":1},"features":[{"feature":"rankings","views":1}],
  "performance":[{"feature":"api","samples":2,"errors":1,"mean_ms":200,"error_pct":50}]
}
```

Les listes `top_profiles` et `clubs` contiennent respectivement `id_bcr, nom, views` et `club_id, name, accounts`. Les lectures sont agrégées et ne retournent pas de pseudonymes individuels.

### bcr_admin_growth_v1 et bcr_admin_retention_v1

Requête commune `{"p_days":1,"p_end":"2026-03-07"}`. Par défaut les 30 dernières dates. Consulter les pages antérieures en reculant la date de fin, maximum 90 dates par appel. Réponses illustratives

```json
{"ok":true,"days":[{"day":"2026-03-07","signups":2,"member_open":0,"member_engaged":0,"guest_open":1,"guest_engaged":1,"new_guests":2,"converted":1}]}
```

```json
{"ok":true,"cohorts":[{"day":"2026-03-07","signups":2,"returns":{"1":{"open_pct":100,"engaged_pct":50},"7":{"open_pct":50,"engaged_pct":50},"30":null}}]}
```

## Technique et conservation

La mesure technique facultative de [performance.mjs](../backend/analytics/performance.mjs) est reliée au [serveur média](../backend/media/server.mjs). Elle est désactivée tant que `BCR_METRICS_SAMPLE_RATE` vaut 0 ou est absent. Exemple futur de taux de 5 % avec `0.05`. Définir exclusivement dans l'hôte serveur `BCR_SUPABASE_URL` et `BCR_ANALYTICS_SECRET`, secret Supabase du projet. Aucun secret dans le client. Les appels se font hors du chemin de réponse, avec 4 appels simultanés maximum et expiration de deux secondes. Échec HTTP 5xx ou exception, délai du gestionnaire et nom de fonctionnalité seulement. Les résultats décrivent l'échantillon reçu et non la latence réseau du joueur. Aucun nouvel envoi actif en staging.

Seul le rôle serveur peut envoyer à `bcr_track_event_v1` un corps technique comme `{"p_event":"performance","p_feature":"media","p_ms":150,"p_failed":false}`. La réponse est `{"ok":true}`. La table agrège immédiatement volumes, erreurs et millisecondes par jour et catégorie.

La fenêtre détaillée inclut aujourd'hui et les 89 jours précédents. Les écritures d'usage retirent par petits lots les lignes expirées et les compteurs par profil. Les autres totaux journaliers demeurent. Hors trafic, la suppression physique exige l'appel serveur `bcr_usage_cleanup_v1` avec `{}` jusqu'à ce qu'il retourne `0` (nombre de lignes retirées par appel). Aucun cron en staging. Avant toute collecte réelle, prévoir cette maintenance quotidienne pour garantir le délai même sans trafic. Les données métier des comptes ont leur propre cycle de vie.

## Vérifier manuellement

1. Depuis la racine du dépôt, exécuter `node --test backend/analytics/performance.test.mjs`. Pour vérifier aussi le serveur média, installer ses dépendances avec `npm ci --ignore-scripts --no-audit --no-fund` dans `backend/media` puis lancer les deux suites depuis la racine avec `node --test backend/media/media.test.mjs backend/analytics/performance.test.mjs`.
2. Sur staging isolé vide au niveau 09, exécuter en entier [les scénarios SQL](../db/tests/09_usage.sql), puis [la mesure de volume](../db/tests/09_volume.sql). Attendre `bcr_usage_09 = OK`, puis 20 000 lignes journalières simulées et les mesures locales avant rollback. Ne pas exécuter en production.
3. Contrôler après les tests que `select count(*) from bcr_app.activity_days` et `select count(*) from bcr_app.usage_totals` donnent zéro. Vérifier que `bcr_app.usage_now()` suit à nouveau l'horloge réelle.
4. Lors du futur essai HTTP autorisé, vérifier qu'un invité et un compte ordinaire ne lisent aucun rapport. Après consentement, ouvrir deux fois le même jour puis consulter le classement. Le compte doit compter une seule fois dans chaque catégorie. Vérifier le retrait de visibilité d'une fiche, les dates de Montréal et le taux de conversion avec le même jeton. Ne pas créer de compte réel pour la suite SQL.
5. Sur une autre base isolée à 08, installer [09](../db/backend/09_usage.sql) dans une transaction. Le [retrait](../db/rollback/09_usage.down.sql) est protégé contre la perte d'historique. Ne pas rejouer l'installation sur le staging migré.
