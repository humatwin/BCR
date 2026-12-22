# TPS, TVH et TVQ sur les tarifs de BCR

Décision de JN (2026-12-22) : les taxes s'ajoutent aux tarifs de BCR, la commission sur les photos et Photographe Pro. **Désactivé, non installé en production.** Stripe Tax n'est pas utilisé (0,5 % par transaction).

Le prix payé par l'acheteur d'une photo ne change pas : le photographe est le vendeur et gère ses propres taxes.

## Calcul

Le taux suit la province déclarée par le photographe, client de BCR.

| Province | Taux |
|---|---|
| Québec | TPS 5 % + TVQ 9,975 % |
| Ontario | TVH 13 % |
| Nouvelle-Écosse | TVH 14 % |
| Nouveau-Brunswick, Terre-Neuve-et-Labrador, Île-du-Prince-Édouard | TVH 15 % |
| Autres provinces et territoires | TPS 5 % |

Source : [Agence du revenu du Canada](https://www.canada.ca/en/revenue-agency/services/tax/businesses/topics/gst-hst-businesses/charge-collect-which-rate/calculator.html), taux en vigueur depuis le 2025-04-01. Les taxes provinciales de la Colombie-Britannique, de la Saskatchewan et du Manitoba ne sont pas calculées : à valider avec un comptable.

Exemples au Québec : Pro 9,00 $ → 10,35 $ ; photo à 10 $, commission 1,10 $ + TPS 0,06 $ + TVQ 0,11 $ = 1,27 $. Chaque taxe est arrondie séparément.

## Fonctionnement

- Migration [56](../db/backend/56_platform_taxes.sql), [retrait](../db/rollback/56_platform_taxes.down.sql), [suite](../db/tests/56_platform_taxes.sql). L'interrupteur `bcr_app.photo_sale_settings.tax_enabled` refuse d'être actif sans les deux numéros.
- Commission : taxes figées dans la commande (`fee_gst_cents`, `fee_qst_cents`) et ajoutées à `application_fee_amount`. `fee_cents` reste la commission avant taxes.
- Pro : taux Stripe manuels de `bcr_app.tax_rates` appliqués à l'abonnement (`default_tax_rates`).
- `bcr_photo_tax_province_v1(p_province)` : le photographe déclare sa province. Une fois les taxes actives, sans province, ses photos ne sont pas en vente (`not_for_sale`) et Pro est refusé (`tax_province_required`). La province est bloquée pendant un abonnement payé (`plan_active`).
- `bcr_stripe_account_v1` renvoie `taxes` (numéros et province) et `bcr_photo_sales_v1` le détail TPS et TVQ.
- La suppression du compte efface la province. Les commandes payées gardent leurs taxes.

## Activation, avec l'accord de JN

1. Confirmer avec un comptable la date d'effet de l'inscription, à partir de laquelle les taxes sont dues.
2. Nouvelle version du contrat signée par les photographes, avec le préavis de 30 jours par courriel s'il y en a déjà.
3. Site : champ province, mention « + taxes », détail des taxes dans « Mes ventes ».
4. Installer la migration 56, **puis** déployer `bcr-web` et `bcr-stripe` : le nouveau code appelle `bcr_web_tax_v1`.
5. Créer les taux manuels dans Stripe (exclusifs, un par taux et par taxe) et poser leurs identifiants dans `bcr_app.tax_rates`.
6. Numéros de taxes : enregistrés dans les réglages de facturation du compte Stripe live le 2026-12-22, à y choisir par défaut. Les poser aussi dans `photo_sale_settings`, et passer `tax_enabled` à vrai.
7. Abonnements et sessions de paiement ouverts avant l'activation : ajouter les taux à la main ou les faire expirer.

Reste manuel : rendre la commission après un retrait de photo doit aussi rendre ses taxes. BCR n'envoie pas encore de facture de commission ; le détail est seulement dans « Mes ventes ».

## Clause proposée au contrat (non publiée)

À ajouter à la fin de la clause 5, après l'accord de JN. Elle demande une nouvelle version et une nouvelle signature.

> **Taxes sur les tarifs de BCR.** La commission de BCR et le prix de Photographe Pro s'entendent avant taxes. BCR y ajoute la TPS, la TVH et la TVQ applicables selon la province que je déclare, et me donne le détail. Je déclare ma province réelle et je la mets à jour si je déménage. Ces taxes s'ajoutent à celles que je dois gérer moi-même sur mes ventes.

> **Taxes on BCR's fees.** BCR's commission and the Photographe Pro price are before taxes. BCR adds the applicable GST, HST and QST based on the province I declare, and gives me the breakdown. I declare my actual province and update it if I move. These taxes are separate from those I must handle myself on my sales.

## Tests (2026-12-22)

Base PostgreSQL 16 locale reconstruite avec toutes les migrations du dépôt, 01 à 55 (Auth, Storage, cron et `http` simulés). Les neuf fonctions de vente touchées y ont la même empreinte qu'en staging et en production. Suites 47, 50, 52 et 56 sans échec, avec et sans la migration. La suite 56 échoue bien quand la TVQ est neutralisée. Retrait : fonctions, droits, colonnes et contraintes identiques à l'état d'origine. Fonctions Edge : 19/19 et 5/5.

La suite 47 compare maintenant les totaux du vendeur par inclusion, car deux champs de taxes s'y ajoutent.

Non vérifié : staging, et un abonnement taxé réel dans le bac à sable Stripe.
