# Étape 2/20 • Authentification et rôles BCR

Branche `dev/backend`, projet staging `tfhofsevbgrdeypryuqk`. Migration 07 installée et testée en PostgreSQL. Les essais du SDK utilisent un transport simulé. Aucun serveur Node hébergé, aucun changement des fournisseurs externes, aucune donnée de production transférée.

## Association directe du joueur

**Décision de produit pour l'étape 5.** À sa première connexion en mode athlète, le joueur indique son nom complet et son numéro de membre Badminton Canada. BCR associe automatiquement la fiche de compétition existante si les deux correspondent sans ambiguïté et si elle est libre. Le joueur retrouve alors ses statistiques, ses résultats et sa cote BCR. Il n'a pas à répéter la saisie lors des connexions suivantes. Aucune intégration fédérale, approbation de club, intervention administrative ou vérification en tournoi pour le parcours normal.

### Règles de liaison

1. Utiliser la session BCR active, le compte Auth et son adresse de connexion confirmée côté serveur. Le registre sportif ne fournit aucune adresse fédérale. Ne jamais accepter de courriel du formulaire pour attribuer la fiche.
2. Chercher le numéro de membre complet dans le registre de compétition, en conservant les zéros initiaux. Vérifier le nom complet selon les règles de normalisation existantes. Ne pas utiliser de rapprochement approximatif. Refuser en cas de discordance, de donnée manquante, de conflit de sources ou de résultat ambigu. Ne pas créer ni fusionner de fiches sportives par ce parcours.
3. Réserver atomiquement le numéro et l'identifiant BCR existant à un seul compte et un seul courriel confirmé. L'unicité du simple couple nom et numéro serait insuffisante si l'orthographe change. La première association valide gagne, y compris en cas de demandes simultanées. Un nouvel essai identique du même compte et du même courriel doit retrouver la fiche.
4. Refuser tout autre compte ou adresse, même via un autre fournisseur de connexion. Un changement de courriel ou une suppression puis recréation du compte ne doit pas transférer ou libérer automatiquement la fiche. Conserver les identifiants sportifs et l'historique amateur. Un parent suit un parcours distinct. Depuis la migration 52, une fiche dont le compte a été supprimé reste réservée à un examen ([guide](suppression-compte.md)).
5. Ne jamais divulguer le courriel associé ou confirmer à un tiers le lien entre un compte et un joueur. Limiter les tentatives. Prévoir un recours en cas d'erreur ou d'usurpation avant le lancement. Aucun transfert automatique sur contestation.

### Limites et état du backend

Un tiers qui connaît les deux renseignements pourrait s'inscrire en premier. L'exclusivité empêche la deuxième association mais ne prouve pas l'identité du premier demandeur. Distinguer « associé » et « identité vérifiée ». Ne pas fabriquer une attestation manuelle ou fédérale. L'association seule ne justifie aucun badge de vérification, accès à des médias privés, consentement à l'image ou droit parental.

Depuis la [migration 10](etape-05-profils.md), `bcr_me_v1` expose le champ `association` et l'identifiant de la fiche accessible en gestion. Le statut `linked` correspond à la déclaration, `approved` à une revue manuelle. La confirmation du courriel seule ne suffit jamais.

Tester les homonymes avec des numéros distincts, les zéros initiaux, les variantes de nom, les erreurs de saisie, l'absence de correspondance, les tentatives concurrentes, le rejeu légitime, le deuxième courriel, les changements de fournisseur ou d'adresse et les fiches déjà attribuées. Vérifier la confidentialité des refus et la conservation de l'historique.

## Utilisation depuis l'application

Utiliser un client Supabase pour le projet de staging avec la clé **publiable**. Pour chaque RPC, envoyer `POST /rest/v1/rpc/<nom>` avec `apikey`, `Content-Type: application/json` et le jeton utilisateur dans `Authorization: Bearer <JWT>` pour les appels authentifiés. Pour l'invité sans compte, omettre le jeton et appeler uniquement `bcr_me_v1`. Ne jamais exposer de clé privilégiée. Désactiver la mise en cache partagée de ces réponses.

### Exemples de RPC

| RPC | Corps JSON | Réponse attendue |
| --- | --- | --- |
| `bcr_me_v1` | `{}` | Invité `{"ok":true,"state":"guest","roles":[]}`. Après confirmation et avant inscription BCR `{"ok":true,"state":"onboarding","roles":[]}`. Ensuite l'état complet ci-dessous. |
| `bcr_onboard_v1` | `{"p_roles":["athlete","parent"],"p_locale":"fr","p_age":18,"p_province":"QC","p_understood":true}` | État complet ci-dessous. Le premier rôle devient actif. Une répétition retourne `already_registered`. |
| `bcr_roles_v1` | `{}` | `{"ok":true,"roles":["athlete","parent"],"active_role":"athlete"}` |
| `bcr_add_role_v1` | `{"p_role":"coach"}` | État complet avec `"roles":["athlete","coach","parent"]` et `"has_club":false`. L'ajout peut être répété. |
| `bcr_switch_role_v1` | `{"p_role":"parent"}` | État complet avec `"active_role":"parent"`. Le dernier choix vaut pour tous les appareils du compte. |
| `bcr_contract_v1` | `{}` | Actuellement `contract_unavailable`. Exemple après publication `{"ok":true,"version":"test-1","body":"FR / EN","published_at":"2026-12-14T18:00:00+00:00"}`. |
| `bcr_accept_contract_v1` | `{"p_version":"test-1","p_checked":true}` | État complet avec `photographer` et `"contract_accepted":true` si la version affichée est toujours en vigueur. Aucune approbation d'administrateur. |

Exemple d'état complet après inscription

```json
{
  "ok": true, "state": "ready", "locale": "fr",
  "roles": ["athlete","parent"], "active_role": "athlete",
  "athlete_id": null, "association": null, "amateur_id": null, "has_guardianship": false,
  "has_club": false, "contract_accepted": false
}
```

Les rôles sont triés et limités à cinq. `has_guardianship` et `has_club` indiquent l'existence d'au moins un lien validé. Chaque future opération sensible devra contrôler le lien avec **la cible exacte** à l'instant de l'écriture. Ne jamais autoriser une action à partir du dernier rôle affiché, des métadonnées du JWT ou de ces indicateurs. Un changement sur un autre appareil impose une relecture. Aucune suppression de rôle en libre-service si des liens en dépendent.

Les refus métier retournent un JSON avec `ok:false`, y compris en HTTP 200. Toujours vérifier à la fois l'erreur de transport et le résultat métier. Exemple

```json
{"ok":false,"code":"role_denied","message":{"fr":"Rôle indisponible.","en":"Role unavailable."}}
```

- `session_required` — se reconnecter ou confirmer le courriel. Un JWT absent, invalide ou expiré peut être rejeté plus tôt par la passerelle. L'adaptateur traduit les erreurs connues. Ne pas afficher les messages techniques.
- `onboarding_required`, `already_registered` — relire `bcr_me_v1`. Le serveur n'accepte qu'une déclaration initiale.
- `invalid_input`, `guardian_required`, `role_denied` — revoir les données ou la capacité d'agir. Ne pas réessayer automatiquement.
- `contract_required`, `contract_changed`, `contract_unavailable` — récupérer le texte actuel ou attendre sa publication. Demander une nouvelle action explicite.
- `rate_limited` — attendre une minute. Quota SQL de 20 tentatives d'écriture par compte confirmé et par fenêtre de 60 secondes, refus métier inclus. Les erreurs de format rejetées avant l'appel et les lectures n'entrent pas dans ce quota. Le frontal HTTP doit aussi limiter les abus par IP, surtout si un serveur intermédiaire partage une adresse de sortie.

### Adaptateur serveur et Supabase Auth

[Code Node](../backend/auth/auth.mjs) et SDK officiel verrouillé dans `backend/auth/package-lock.json`. Node 22 ou plus récent. Dans `backend/auth`, exécuter `npm ci --ignore-scripts --no-audit --no-fund` puis `npm test`. Définir les variables suivantes hors du dépôt pour une utilisation réelle.

| Variable | Rôle |
| --- | --- |
| `BCR_SUPABASE_URL` | Origine HTTPS du projet staging |
| `BCR_PUBLISHABLE_KEY` | Clé publiable de ce projet |
| `BCR_AUTH_CALLBACK` | URL HTTPS fixe et explicitement autorisée de retour dans l'application |

Créer une instance par appareil et contexte de connexion. Fournir à `createBcrAuth({storage,log})` un stockage serveur protégé et durable par session avec `getItem`, `setItem`, `removeItem`. Retrouver le même stockage au retour PKCE, isoler les parcours simultanés, ne pas partager les jetons entre utilisateurs. Le serveur appelant est responsable du stockage, de l'expiration, d'un identifiant de session opaque renouvelé à la connexion, de cookies sécurisés HttpOnly et de la protection CSRF. Le module est une bibliothèque, sans service HTTP intermédiaire déployé. Le frontend peut aussi utiliser son propre client Supabase avec les mêmes RPC. Les journaux structurés de l'adaptateur contiennent l'action et son résultat. Ne journaliser ni corps HTTP, ni paramètres de retour, ni courriels, ni jetons.

| Appel et exemple | Opération Supabase | Résultat illustratif |
| --- | --- | --- |
| `guest()` | Aucune requête, contexte vierge | `{"ok":true,"state":"guest","roles":[]}` |
| `signUp({email,password,eligibility})` | `POST /auth/v1/signup` | `{"ok":true,"state":"check_email"}` |
| `login({email,password})` | `POST /auth/v1/token?grant_type=password` | `{"ok":true,"state":"signed_in"}` |
| `oauth("google",eligibility)` ou `oauth("apple",eligibility)` | URL `/auth/v1/authorize` avec PKCE S256 | `{"ok":true,"url":"https://…"}` à ouvrir dans le navigateur système |
| `exchange(code)` | `POST /auth/v1/token?grant_type=pkce` après le retour | `{"ok":true,"state":"signed_in"}` |
| `recover(email)` | `POST /auth/v1/recover`, puis `exchange(code)` | `{"ok":true,"state":"check_email"}` |
| `reauthenticate()`, `updatePassword(password,nonce)` | `GET /auth/v1/reauthenticate` si nécessaire, `PUT /auth/v1/user` | `{"ok":true}`, terminer une récupération avec `logout("global")` puis se reconnecter |
| `refresh()` | `POST /auth/v1/token?grant_type=refresh_token` | `{"ok":true,"state":"signed_in"}` |
| `logout("local")`, `logout("others")`, `logout("global")` | `POST /auth/v1/logout?scope=…` | `{"ok":true}` pour cet appareil, les autres ou tous |

Le SDK gère le stockage de session et l'échange [PKCE](https://supabase.com/docs/guides/auth/sessions/pkce-flow). Après connexion, appeler `me()` puis, si demandé, `onboard(["athlete","parent"],eligibility)`. Les autres méthodes sont `roles()`, `addRole("coach")`, `switchRole("parent")`, `contract()`, `acceptContract(version,true)`. La confirmation et la récupération nécessitent le contexte qui a commencé la demande. Pour se déconnecter, utiliser le SDK même si un écran passe en mode invité. Les nouvelles RPC revalident la [session Supabase](https://supabase.com/docs/guides/auth/sessions) en base et l'état du compte. Les trois lectures sportives de 04 conservent leur contrat antérieur et dépendent de l'expiration du JWT.

## Mineurs et photographes

Exemple de déclaration `{age:18,province:"QC",locale:"fr",understood:true}`. Présenter une information adaptée à l'âge **avant** de demander une adresse ou de démarrer OAuth. Le module refuse de lancer l'inscription ou OAuth si l'âge déclaré est inférieur à 14 ans, si la capacité de compréhension n'est pas confirmée ou si les données sont inconnues. Orienter alors vers un adulte qui utilise son propre compte, avec validation distincte de sa tutelle. Aucune ouverture de compte enfant par délégation à cette étape. La RPC répète le contrôle à l'inscription BCR. Elle stocke uniquement la catégorie de majorité, la langue et l'heure de la déclaration, sans date de naissance, âge précis ou province. Les transitions d'âge et corrections nécessitent un examen de confiance avant mise en service.

Ce seuil canadien prudent est un choix BCR. Au Québec, consulter les articles 4.1 et 14 de la [loi sur le secteur privé](https://www.legisquebec.gouv.qc.ca/fr/document/lc/P-39.1). Ailleurs, tenir compte de la capacité de compréhension et des [orientations sur le consentement valable](https://www.priv.gc.ca/en/privacy-topics/privacy-for-businesses/appropriate-handling-of-personal-information/collecting-personal-information-and-consent/consent/gl_omc_201805). Ce contrôle déclaratif ne vérifie pas l'âge et ne prouve aucun consentement à l'image. L'accès direct à Supabase Auth peut contourner le précontrôle du module avant collecte. Avant de recevoir de vrais mineurs, valider le parcours et imposer le contrôle de création côté fournisseur pour tous les canaux ou fermer ceux qui ne le permettent pas. Aucun hook de création activé en staging.

La signature autonome est réservée par prudence aux adultes selon la [majorité par province ou territoire](https://www.canada.ca/fr/immigration-refugies-citoyennete/services/etudier-canada/permis-etudes/preparer/enfant-mineur.html). Un photographe seul peut commencer avec `p_roles:[]`. Présenter le texte complet, français d'abord, et la case vide. La signature de la version courante ajoute le rôle immédiatement, dans la même transaction. Le rôle devient inactif si une version plus récente est publiée. Le prochain parcours de dépôt devra lui aussi revérifier la version courante à chaque écriture. Ne jamais interpréter la signature comme le consentement du sujet. Aucun dépôt ni diffusion ici.

[L'ébauche bilingue](contrat-photographe-draft.md) reste hors base. Avant publication, compléter les champs, valider juridiquement le texte et la politique de retrait, notamment au regard des articles 35 et 36 du [Code civil du Québec](https://www.legisquebec.gouv.qc.ca/fr/document/lc/CCQ-1991) et de l'article 55 de la [Charte de la langue française](https://www.legisquebec.gouv.qc.ca/fr/document/lc/C-11). Un opérateur autorisé insérera ensuite une version et un corps bilingue dans la table privée. Aucun texte commercial publié en staging.

## Vérification manuelle et activation

1. **SQL maintenant.** Sur staging isolé et vide, exécuter [07_auth.sql de tests](../db/tests/07_auth.sql) en entier. Attendre `bcr_auth_07 = OK`, puis zéro compte, preuve et session. Les scénarios créent des utilisateurs fictifs dans une transaction annulée. Ne jamais les exécuter en production ou sur une base peuplée. Les essais de régression sont [06](../db/tests/06_central.sql) et [04](../db/tests/04_player_api.sql).
2. **Installation sur une copie vide à 06.** Appliquer [07](../db/backend/07_auth.sql) une fois dans une transaction. Ne pas répéter sur le staging déjà migré. Le [retrait](../db/rollback/07_auth.down.sql) doit être exécuté dans une transaction. Il refuse les données existantes et n'efface aucune preuve de 06.
3. **SDK maintenant.** Lancer les deux commandes Node ci-dessus. Attendre dix tests réussis sans appel externe pendant les essais. Les simulations valident les requêtes, les erreurs, le vérificateur PKCE et les modèles. Elles ne vérifient ni la délivrance du courriel ni la passerelle HTTP.
4. **Avant un essai réel séparément autorisé.** Dans [URL Configuration du staging](https://supabase.com/dashboard/project/tfhofsevbgrdeypryuqk/auth/url-configuration), remplacer la cible locale de test et autoriser exactement le retour HTTPS du projet. Lors du contrôle, l'adresse du site était `http://localhost:3000` et la liste de redirections vide. Laisser les connexions anonymes Supabase désactivées pour le mode invité sans compte. Garder la confirmation du courriel **activée**. Vérifier la politique serveur de mots de passe, la réauthentification et les [limites](https://supabase.com/docs/guides/auth/rate-limits). L'adaptateur impose au moins 12 caractères et au plus 72 octets à la création ou modification. Le tableau de bord indiquait 30 inscriptions/connexions, 30 vérifications et 150 actualisations par cinq minutes. Sessions multiples permises. Changement sécurisé de mot de passe désactivé lors du contrôle.
5. **Courriels.** Utiliser uniquement une boîte de test autorisée. Installer les [cinq modèles](../backend/auth/templates) (confirmation, récupération, invitation, changement d'adresse, code de vérification) avec le `<title>` de chaque fichier comme sujet selon la [documentation Supabase](https://supabase.com/docs/guides/auth/auth-email-templates). Tester la confirmation puis la récupération sur le même appareil. Vérifier le refus avant confirmation, le changement du mot de passe, la déconnexion globale puis le refus de l'ancien mot de passe. Aucun envoi ou service SMTP ajouté pendant cette étape.
6. **Google et Apple.** Les deux sont désactivés en staging. Avec des accès déjà autorisés et sans frais supplémentaires, configurer les identifiants dans le tableau de bord selon les guides [Google](https://supabase.com/docs/guides/auth/social-login/auth-google) et [Apple](https://supabase.com/docs/guides/auth/social-login/auth-apple). Le rappel du fournisseur est `https://tfhofsevbgrdeypryuqk.supabase.co/auth/v1/callback`, distinct du retour de l'application. Tester chaque retour, l'annulation et une nouvelle connexion. Ne pas partager de secret dans le dépôt ou la conversation.
7. **Droits.** Avec deux appareils, ajouter puis changer un rôle. Relire le dernier mode sur l'autre appareil. Déconnecter les autres sessions, vérifier le refus sur l'appareil écarté. Vérifier que les métadonnées de connexion seules ne confèrent aucun droit et qu'une association déclarée n'est pas marquée comme vérifiée. Tester les signatures fictives uniquement dans la suite SQL. Le contrat réel doit encore être indisponible.
8. **Administrateur unique.** Aucun compte réel en staging. Après vérification indépendante du propriétaire, de son UUID Auth et de son courriel confirmé, un opérateur de base autorisé peut appeler en privé `bcr_app.assign_owner(uuid, text)` avec ces deux valeurs. Vérifier ensuite `bcr_roles_v1`. Ne jamais désigner automatiquement le premier inscrit. Un index unique refuse un deuxième administrateur. Une future extension nécessitera une migration explicite.
