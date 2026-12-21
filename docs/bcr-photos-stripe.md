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

1. **Clé secrète de test.** Elle ne doit jamais passer par le chat. Stripe ne permet à aucun outil de la lire : elle s'affiche une seule fois dans le tableau de bord. Copier la clé `sk_test_…` du compte de test (Développeurs › Clés API, en mode test) dans Supabase staging › Edge Functions › Secrets, sous le nom `STRIPE_SECRET_KEY`. Une clé restreinte `rk_test_…` avec les droits Connect, Checkout Sessions et Accounts fonctionne aussi.
2. **Activer Connect** sur le compte de test (Connect › Commencer), profil de plateforme « Marketplace », pays Canada.
3. **Webhooks** (Développeurs › Webhooks, en mode test), URL `https://tfhofsevbgrdeypryuqk.supabase.co/functions/v1/bcr-stripe/webhook` :
   - une destination **Comptes connectés** (Connect) avec `checkout.session.completed`, `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed`, `checkout.session.expired`, `charge.refunded`, `charge.dispute.created` ;
   - une destination d'**événements v2** avec `v2.core.account[requirements].updated` et `v2.core.account[configuration.merchant].capability_status_updated`.
   Copier les deux secrets `whsec_…` dans le secret `STRIPE_WEBHOOK_SECRETS`, séparés par une virgule.
4. Facultatif : `BCR_PUBLIC_URL` si les pages de retour ne sont pas sur `https://bcrapp.ca`. Les pages `/photographe/stripe/retour`, `/photographe/stripe/relancer` et `/photos/<id>` restent à créer côté site ou app (liens universels).

Le connecteur Stripe de Claude ne voit aujourd'hui que le compte **live** BCR. La clé publique `pk_test_51UokQ5…` fournie appartient à un autre compte (bac à sable). Aucune action n'a été faite sur le compte live.

## Tests

- Suite SQL [47](../db/tests/47_photo_sales.sql) sur staging, en transaction annulée : **69 contrôles réussis, aucun échec**. Couvre droits, prix, offre, caisse, commission de 10 %, webhook rejoué, compte ou montant faux, double paiement, remboursement, litige, photo masquée, vente fermée, compte suspendu. Retrait [47](../db/rollback/47_photo_sales.down.sql) vérifié sur staging puis annulé.
- Fonction Edge : `node --experimental-strip-types --test supabase/functions/bcr-stripe/handler.test.ts`, **13/13**. Couvre signature HMAC (valide, falsifiée, périmée, rotation), refus des clés live, paramètres Stripe (frais et pertes au photographe, `Stripe-Account`, commission, idempotence) et absence de fuite d'erreurs.
- Service média : `npm test`, **52/52**, dont le rendu sans logo et sans métadonnées et le refus sans achat.

Non vérifié : aucun appel réel à Stripe (clé secrète absente, et le conteneur de travail ne joint pas `api.stripe.com`). Aucun essai de bout en bout, de webhook réel ni de rendu sur une vraie photo. Le service média n'est toujours pas hébergé.

## Avant la production

Validation juridique : clause de vente du contrat photographe, conditions de vente et de remboursement pour les acheteurs, licence accordée à l'acheteur (usage personnel), taxes (TPS/TVQ : chaque photographe est le marchand et gère ses taxes). Activer Radar for Platforms. Passer en mode live sur un projet de production, avec l'accord du propriétaire.
