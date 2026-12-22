# Achats Analyste dans l'app iPhone • 2026-12-22

Demande de JN : les abonnements Analyste font partie de la 2.0. Le service local `BCR-analyst-service` (Node et SQLite, jamais mis en ligne) est repris ici sans sa partie Stripe : aucun achat Analyste sur le web pour l'instant.

[Migration 55](../db/backend/55_analyst_billing.sql) · [retrait protégé](../db/rollback/55_analyst_billing.down.sql) · [tests SQL](../db/tests/55_analyst_billing.sql) · [service](../backend/media/analyst.mjs) · [vérification Apple](../backend/media/apple.mjs) · [tests](../backend/media/analyst.test.mjs)

| Produit Apple | Prix | Droit |
| --- | --- | --- |
| `ca.bcrapp.analyst.single` | 9,99 $ | une analyse, sans expiration |
| `ca.bcrapp.premium.monthly` | 10,99 $ par mois | cinq analyses par période, sans report |
| `ca.bcrapp.coach.monthly` | 29,99 $ par mois | illimité |

## Parcours

1. L'app demande les droits. Le compte reçoit un jeton aléatoire, seul identifiant transmis à Apple (`appAccountToken`).
2. Après l'achat, l'app envoie la transaction signée. Le service vérifie la signature avec la bibliothèque officielle d'Apple (chaîne jusqu'à Apple Root CA - G3, révocation en ligne, app et environnement), puis l'inscrit dans la base.
3. Apple prévient aussi le service directement (renouvellement, remboursement, changement de forfait).
4. Un rapport est débité une seule fois. Ordre : illimité, forfait, essai gratuit, unité. Une unité payée n'est dépensée que si l'app l'a annoncé (`source: "credit"`).

## Contrat

Adresse de base (`BCR_ANALYST_URL` dans l'app) :

- production : `https://bcr-media-prod-471983012835.northamerica-northeast1.run.app/analyst`
- staging : `https://bcr-media-471983012835.northamerica-northeast1.run.app/analyst`

| Route (POST, JSON) | Corps | Réponse |
| --- | --- | --- |
| `/v1/access` | `{}` | droits du compte (`AnalystAccess` dans l'app) |
| `/v1/consume` | `{"report":uuid,"source":"included"\|"trial"\|"credit"}` | droits après débit ; 409 si rien n'est disponible |
| `/v1/transaction` | `{"transaction":jws}` | droits après achat ; 422 signature refusée, 403 achat d'un autre compte |
| `/v1/notifications` | `{"signedPayload":jws}` | 200, sans session : la signature d'Apple fait foi |

Les trois premières exigent le jeton de session (401 sinon, 403 si l'inscription n'est pas terminée). 503 : à réessayer.

## Pourquoi le service média

Supabase Edge Functions (moteur 1.79.1, compatible Deno 2.1.4) refuse même une transaction valide : `X509Certificate.verify` y manque. Vérifié sur staging avec une chaîne de certificats d'essai. Plutôt que de réécrire la vérification, elle tourne sur Node dans le service Cloud Run existant : aucun nouveau serveur, secret ni coût fixe. La bibliothèque d'Apple ne se charge qu'au premier achat. La fonction Edge `bcr-analyst` de staging répond 410 et peut être supprimée.

## Sandbox

La revue d'Apple et TestFlight achètent en Sandbox avec l'app de production. La production accepte donc les deux environnements ; staging seulement Sandbox. La colonne `environment` distingue les vrais achats : ne compter que `Production` dans les revenus.

## Exploitation

- Arrêter les ventes sans couper les droits payés : `update bcr_app.analyst_settings set selling=false;`.
- Compte supprimé : jeton, reçus et rapports partent avec lui (cascade). L'abonnement Apple continue jusqu'à ce que la personne l'arrête dans ses réglages Apple, et ne peut pas être rattaché à un nouveau compte BCR.
- `bcr.analyst.orphan_purchase` dans le journal Cloud Run : achat sans compte BCR (compte supprimé ou code promo).

## Mise en production

1. Migration installée en production le 2026-12-22 (`bcr_prod_54_achats_analyste`), avant la fusion dans `dev/backend`, qui met le service en ligne sur les deux projets.
2. Vérifier `/analyst/v1/access` sans session : 401.
3. App Store Connect › BCR › Informations sur l'app › Notifications du serveur App Store, version 2, production **et** Sandbox : `https://bcr-media-prod-471983012835.northamerica-northeast1.run.app/analyst/v1/notifications`. Sans cette adresse, un remboursement n'est connu qu'à la prochaine ouverture de l'Analyste.
4. Joindre les trois produits à la version 2.0. Le contrat « Apps payantes » doit être actif.
5. Acheter chaque produit en Sandbox sur un vrai iPhone avant la soumission.
