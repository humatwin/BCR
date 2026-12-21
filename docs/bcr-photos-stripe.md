# BCR Photos • Vente sans filigrane avec Stripe Connect

Demande du propriétaire le 2026-12-21 : « connectons le Stripe sur BCR Photos… je veux que ce soit les photographes qui paient Stripe ». Choix du 2026-12-21 : prix fixé par le photographe, commission BCR de 10 %.

Staging et mode test Stripe seulement. Production inchangée. Aucun cron. La migration [47](../db/backend/47_photo_sales.sql) est installée sur staging (`bcr_photo_sales_v1`), la fonction Edge [`bcr-stripe`](../supabase/functions/bcr-stripe/handler.ts) y est déployée (version 1, JWT vérifié par la fonction). Elle répond `configuration` (503) tant que les secrets Stripe ne sont pas posés.

## Modèle de paiement

| Point | Choix | Pourquoi |
| --- | --- | --- |
| Comptes des photographes | Stripe Connect, Accounts v2, `dashboard: "full"`, inscription hébergée par Stripe | Stripe vérifie l'identité (KYC). Le photographe gère ses virements, remboursements et litiges dans son propre tableau de bord Stripe. |
| Qui paie les frais Stripe | Le photographe : `defaults.responsibilities.fees_collector = "stripe"` | C'est la demande du propriétaire. Stripe prélève ses frais sur le compte du photographe, jamais sur celui de BCR. |
| Qui porte les pertes | Le photographe et Stripe : `losses_collector = "stripe"` | Un remboursement ou un litige ne crée jamais de solde négatif chez BCR. |
| Type de paiement | Charge directe (`Stripe-Account`), page Checkout hébergée | Le photographe est le marchand officiel. Aucune donnée de carte ne passe par BCR. |
| Commission BCR | `application_fee_amount` = 10 % du prix, arrondi au cent | Avec `fees_collector = "stripe"`, la commission ne contient que la part de BCR. |
| Prix | Fixé par le photographe pour chaque photo, de 3 $ à 100 $ CA | Réglages dans `bcr_app.photo_sale_settings` (modifiables sans migration). |
| Devise | CAD seulement | Photographes et acheteurs au Canada. Les charges directes n'autorisent pas les virements transfrontaliers. |

Exemple pour une photo à 5,00 $ : l'acheteur paie 5,00 $, BCR reçoit 0,50 $, Stripe prélève ses frais (environ 2,9 % + 0,30 $ au Canada) sur le compte du photographe, qui garde le reste.

Le planificateur d'intégration de Stripe (connecteur Stripe, 2026-12-21) confirme ce choix pour l'exigence « le vendeur paie les frais » : charges directes, frais et pertes à Stripe, tableau de bord complet, commission par `application_fee_amount`, et contrôle de `configuration.merchant.capabilities.card_payments.status` avant toute vente.

## Parcours

1. **Photographe** (contrat en vigueur signé, adulte) : « Vendre mes photos » appelle `bcr-stripe/bcr_stripe_onboard_v1`. La fonction crée son compte Stripe au premier appel (clé d'idempotence par compte BCR) puis renvoie un lien d'inscription Stripe à usage unique. L'app l'ouvre dans Safari ou `ASWebAuthenticationSession`, jamais dans une vue web intégrée (Stripe l'interdit).
2. Au retour (`https://bcrapp.ca/photographe/stripe/retour`), l'app appelle `bcr_stripe_status_v1`, qui relit le compte chez Stripe. Le webhook v2 tient aussi l'état à jour. Le lien `…/relancer` doit rappeler `bcr_stripe_onboard_v1`.
3. Le photographe fixe un prix avec la RPC `bcr_photo_price_set_v1`. La photo n'est en vente que si elle est publiée, non suspendue, non masquée et si son compte Stripe accepte les paiements.
4. **Acheteur** (membre connecté) : `bcr_photo_offer_v1` affiche le prix, puis `bcr-stripe/bcr_photo_checkout_v1` renvoie l'URL Checkout. La session expire après 30 minutes.
5. Le **webhook signé** confirme le paiement. Seul le webhook rend une commande payée, jamais le retour du navigateur.
6. L'acheteur télécharge la photo sans logo par le service média : `POST /bcr_photo_download_v1`. Le fichier JPEG pleine définition est rendu à la demande depuis l'original, redressé, en sRGB et sans métadonnées (EXIF, GPS). Aucune copie n'est stockée et l'original n'est jamais signé.

## Fonction Edge `bcr-stripe`

`POST https://<projet>.supabase.co/functions/v1/bcr-stripe/<route>`, avec `Authorization: Bearer <JWT>` sauf pour le webhook.

| Route | Accès | Réponse |
| --- | --- | --- |
| `bcr_stripe_onboard_v1` | photographe | `{"ok":true,"url":"https://connect.stripe.com/…","expires_at":"…"}` |
| `bcr_stripe_status_v1` | photographe | état de `bcr_stripe_account_v1` + `dashboard_url` |
| `bcr_photo_checkout_v1` | membre, corps `{"p_media":"<uuid>"}` | `{"ok":true,"url":"https://checkout.stripe.com/…","order_id":"…"}` |
| `webhook` | Stripe (signature) | `{"ok":true}` |

Erreurs : `configuration` (503), `session_required` (401), refus de la base (`not_for_sale`, `own_photo`, `already_purchased`, `sales_closed`, `photographer_required` : 403 ou 409), `payment_unavailable` (503, sans détail de Stripe). Une clé `sk_live_` ou `rk_live_` est refusée : la fonction ne fonctionne qu'en mode test sur staging.

## RPC (migration 47)

| RPC | Accès | Usage |
| --- | --- | --- |
| `bcr_stripe_account_v1` | photographe | État : `connected`, `charges_ready`, `payouts_ready`, `requirements`, commission, prix min et max |
| `bcr_photo_price_set_v1(p_media, p_price_cents)` | auteur | Fixer un prix en cents, ou `null` pour retirer de la vente |
| `bcr_photo_offer_v1(p_media)` | invité, membre | `for_sale`, `price_cents`, `currency`, `own`, `purchased` |
| `bcr_photo_checkout_v1(p_media)` | membre | Ouvre une commande. Appelée par la fonction Edge, qui crée la session Checkout |
| `bcr_photo_download_v1(p_media)` | acheteur payé ou auteur | Appelée par le service média |
| `bcr_photo_purchases_v1` / `bcr_photo_sales_v1` | membre / photographe | Historiques. Ventes : brut et commission BCR (les frais Stripe sont dans le tableau de bord Stripe du photographe) |
| `bcr_stripe_account_get_v1`, `_save_v1`, `_sync_v1`, `bcr_photo_order_stripe_v1`, `bcr_photo_order_session_v1`, `bcr_stripe_event_v1` | `service_role` | Réservées à la fonction Edge |

Règles de la base :

- **Commande figée** : montant, commission et compte Stripe sont copiés à l'ouverture. Changer un prix ne change pas une caisse en cours.
- **Une caisse ouverte** par acheteur et photo : une nouvelle caisse marque l'ancienne `expired`. Si l'ancienne session est quand même payée, elle est acceptée.
- **Un seul achat payé** par acheteur et photo (index unique). Un second paiement est marqué `failed` avec `refund_needed` dans le journal. **Il faut alors le rembourser à la main** dans le tableau de bord Stripe du photographe.
- **Webhook idempotent** (`bcr_app.stripe_events`). Un compte ou un montant qui ne correspond pas est ignoré et tracé (`bcr.stripe.mismatch`).
- **Remboursement total ou litige** : l'accès au téléchargement est retiré. Un remboursement partiel ne change rien.
- **Photo retirée, suspendue, masquée ou supprimée** : plus de vente ni de téléchargement, même déjà payée. Le remboursement éventuel se décide au cas par cas (à écrire dans les conditions de vente).

## À faire par le propriétaire (aucun coût)

État au 2026-12-21 : le connecteur Stripe voit maintenant le bac à sable « Bac à sable de BCR » (`acct_1UokQ5Do8zf0O6Gk`, celui de la clé `pk_test_51UokQ5…`). Connect y est déjà actif. Rien n'a été fait sur le compte live (`acct_1Uosr4RfzQxA7Xfw`). Fonction `bcr-stripe` déployée sur staging en version 3.

Webhooks créés dans le bac à sable par Claude, vers `https://tfhofsevbgrdeypryuqk.supabase.co/functions/v1/bcr-stripe/webhook` :

- `we_1UouoRDo8zf0O6GkvgQ2exzs`, « BCR Photos staging : paiements des photographes (Connect) » : `checkout.session.completed`, `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed`, `checkout.session.expired`, `charge.refunded`, `charge.dispute.created` ;
- `ed_test_61VyIluVbbFNriJL716Vy8NSSnA8p6wTKQoBynBQW5QO`, « BCR Photos staging - comptes photographes » (événements v2 thin des comptes connectés) : `v2.core.account[requirements].updated`, `v2.core.account[configuration.merchant].capability_status_updated`.

1. **Clé secrète de test.** Elle ne doit jamais passer par le chat. Supabase a suspendu l'enregistrement de secrets par les outils de Claude, donc le propriétaire la pose lui-même : clé `sk_test_…` du bac à sable (Développeurs › Clés API) dans Supabase staging › Edge Functions › Secrets, sous le nom `STRIPE_SECRET_KEY`. Une clé restreinte `rk_test_…` avec les droits Connect, Checkout Sessions et Accounts fonctionne aussi. Un secret `STRIPE_SECRET_KEY` existe déjà sur staging, mais sa valeur n'a pas été vérifiée.
2. **Secrets des webhooks.** Dans Stripe (bac à sable) › Workbench › Webhooks, révéler le secret `whsec_…` de chaque destination ci-dessus. Celui de la destination Connect va dans `STRIPE_WEBHOOK_SECRET`, celui des comptes photographes dans `STRIPE_WEBHOOK_SECRET_V2` (ou les deux, séparés par une virgule, dans `STRIPE_WEBHOOK_SECRETS`).
3. Facultatif : `BCR_PUBLIC_URL` si les pages de retour ne sont pas sur `https://bcrapp.ca`. Les pages `/photographe/stripe/retour`, `/photographe/stripe/relancer` et `/photos/<id>` restent à créer côté site ou app (liens universels).

## Achat par un invité (migration 49, 2026-12-21)

Demande du propriétaire : « il faut que les utilisateurs puissent aller sur le site acheter des photos, même les invités ». Un visiteur sans compte peut acheter une photo sur le site. Le parcours des membres ne change pas.

1. `POST bcr-stripe/bcr_photo_guest_checkout_v1`, corps `{"p_media":"<uuid>"}`, **sans** `Authorization` : la fonction tire une clé aléatoire de 256 bits, envoie à la base seulement son empreinte SHA-256 (`bcr_photo_guest_checkout_v1`, rôle serveur), puis ouvre la caisse Stripe comme pour un membre (même commission, même compte du photographe). Réponse `{"ok":true,"url":"https://checkout.stripe.com/…"}`.
2. Retour de Stripe : `/photos/<id>?achat=ok&cle=<64 caractères hexadécimaux>`. **La clé est le droit de téléchargement** : la page doit la garder (stockage local du navigateur) et proposer de copier le lien.
3. `supabase.rpc('bcr_photo_guest_status_v1', { p_media, p_key })` (anon) : `status` (`pending`, `paid`, `refunded`…), `expires_at`, `downloads_left`. La page relit jusqu'à `paid`.
4. `POST <service média>/bcr_photo_guest_download_v1`, corps `{"p_media":"…","p_key":"…"}`, sans session : JPEG sans logo, comme pour un membre. Valable **30 jours** après le paiement, **20 téléchargements** au plus (402 `purchase_required` après expiration ou remboursement, 429 `rate_limited` après 20).

Garde-fous : BCR ne stocke ni courriel ni nom de l'invité (Stripe envoie son reçu), seulement l'empreinte de la clé. Une commande a soit un membre, soit une clé (contrainte `photo_orders_buyer`). Plafond global de 30 caisses d'invités par minute. Réglages dans `bcr_app.photo_sale_settings` : `guest_enabled`, `guest_days`, `guest_downloads`, `guest_checkouts_per_minute`. Le webhook, les remboursements et litiges fonctionnent comme pour les membres. Les ventes aux invités apparaissent dans `bcr_photo_sales_v1` du photographe.

CORS : `bcr-stripe` accepte maintenant les appels du navigateur depuis l'origine de `BCR_PUBLIC_URL` (`https://bcrapp.ca`), ou depuis la liste `BCR_SITE_ORIGINS`. Pour le service média, ajouter `BCR_MEDIA_ORIGINS=https://bcrapp.ca` dans Cloud Run.

Tests : suite [49](../db/tests/49_photo_guest_sales.sql) réussie sur staging dans la transaction de la migration (aucun échec), annulée. `bcr-stripe` 18/18 (dont caisse invité, clé jamais envoyée à la base, CORS). Service média 57/57. Fonction `bcr-stripe` v11 déployée sur staging : un appel réel depuis l'origine bcrapp.ca sur une photo inexistante répond 409 `not_for_sale`. Non vérifié : achat réel d'un invité de bout en bout avec Stripe.

## Pages de retour sur bcrapp.ca

Adresses envoyées à Stripe par `bcr-stripe` (base `BCR_PUBLIC_URL`, par défaut `https://bcrapp.ca`). Elles ne sont pas dans ce dépôt (site public et app). Tant qu'elles n'existent pas, Stripe renvoie vers une page introuvable, sans effet sur le paiement : seul le webhook rend une commande payée.

| Adresse | Quand | Ce que la page doit faire |
| --- | --- | --- |
| `/photographe/stripe/retour` | Fin de l'inscription Stripe du photographe (`return_url`) | Ouvrir l'app (lien universel) puis appeler `bcr-stripe/bcr_stripe_status_v1`. Le retour ne veut pas dire que tout est fourni : afficher `charges_ready` et, sinon, proposer de reprendre. |
| `/photographe/stripe/relancer` | Lien expiré ou déjà utilisé (`refresh_url`) | Rappeler `bcr-stripe/bcr_stripe_onboard_v1` et rediriger vers le nouveau lien. Sans session, demander la connexion. |
| `/photos/<id>?achat=ok&session_id=cs_…` (membre) ou `?achat=ok&cle=…` (invité) | Paiement terminé (`success_url`) | Afficher « Paiement reçu », puis relire `bcr_photo_offer_v1` jusqu'à `purchased: true` (le webhook peut arriver quelques secondes après). Ne jamais se fier au paramètre `achat=ok` seul. |
| `/photos/<id>?achat=annule` | Caisse abandonnée (`cancel_url`) | Revenir à la photo, sans message d'erreur. |

Sur iPhone, ces adresses doivent être des liens universels (fichier `apple-app-site-association` servi par bcrapp.ca, chemins `/photographe/stripe/*` et `/photos/*`). Pour une autre adresse de site, poser `BCR_PUBLIC_URL` dans les secrets de la fonction `bcr-stripe`.

## Tests

- Suite SQL [47](../db/tests/47_photo_sales.sql) sur staging, en transaction annulée : **69 contrôles réussis, aucun échec**. Couvre droits, prix, offre, caisse, commission de 10 %, webhook rejoué, compte ou montant faux, double paiement, remboursement, litige, photo masquée, vente fermée, compte suspendu. Retrait [47](../db/rollback/47_photo_sales.down.sql) vérifié sur staging puis annulé.
- Fonction Edge : `node --experimental-strip-types --test supabase/functions/bcr-stripe/handler.test.ts`, **13/13**. Couvre signature HMAC (valide, falsifiée, périmée, rotation), refus des clés live, paramètres Stripe (frais et pertes au photographe, `Stripe-Account`, commission, idempotence) et absence de fuite d'erreurs.
- Service média : `npm test`, **52/52**, dont le rendu sans logo et sans métadonnées et le refus sans achat.

Essai réel sur staging et bac à sable Stripe (2026-12-21) : inscription hébergée d'un photographe fictif, compte prêt à encaisser, achat de 15 $ payé avec la carte 4242, webhook signé reçu, commande `paid`, commission de 1,50 $ CA reçue par BCR sans frais Stripe pour BCR, second achat refusé. Les appels réels passent par l'extension `http` de Postgres sur staging, avec un utilisateur fictif connecté par mot de passe aléatoire jamais affiché. Le journal nomme les réglages fautifs (`bcr.stripe.configuration`) et les champs refusés par Stripe (`stripe:<statut>:<code>:<champ>`), jamais les valeurs ni les messages.

Non vérifié : téléchargement réel par le service média (pas encore hébergé), remboursement et litige réels. Aucun essai de bout en bout, de webhook réel ni de rendu sur une vraie photo. Le service média n'est toujours pas hébergé.

## Avant la production

Validation juridique : clause de vente du contrat photographe, conditions de vente et de remboursement pour les acheteurs, licence accordée à l'acheteur (usage personnel), taxes (TPS/TVQ : chaque photographe est le marchand et gère ses taxes). Activer Radar for Platforms. Passer en mode live sur un projet de production, avec l'accord du propriétaire.
