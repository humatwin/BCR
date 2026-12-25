# TPS, TVH et TVQ sur les tarifs de BCR

Décision de JN (2026-12-22, 18 h 11 UTC) : les taxes sont **incluses** dans les tarifs de BCR, la commission sur les photos et Photographe Pro. Elle remplace son choix précédent du même jour, les taxes en plus. Prix, code et contrat inchangés. Stripe Tax n'est pas utilisé (0,5 % par transaction).

Le photographe est le vendeur des photos et gère ses propres taxes sur ses ventes.

## Part à remettre

Part = montant reçu × taux ÷ (1 + taux), selon la province du photographe.

| Province | Taux | Sur 9,00 $ (Pro) | Sur 1,10 $ (commission de 11 %, photo à 10 $) |
|---|---|---|---|
| Québec | TPS 5 % + TVQ 9,975 % | 1,17 $ | 0,14 $ |
| Ontario | TVH 13 % | 1,04 $ | 0,13 $ |
| Nouvelle-Écosse | TVH 14 % | 1,11 $ | 0,14 $ |
| N.-B., T.-N.-L., Î.-P.-É. | TVH 15 % | 1,17 $ | 0,14 $ |
| Autres | TPS 5 % | 0,43 $ | 0,05 $ |

Taux : [Agence du revenu du Canada](https://www.canada.ca/en/revenue-agency/services/tax/businesses/topics/gst-hst-businesses/charge-collect-which-rate/calculator.html), en vigueur depuis le 2025-04-01. À valider avec un comptable : date d'effet de l'inscription et taxes provinciales de la Colombie-Britannique, de la Saskatchewan et du Manitoba.

Les numéros de TPS et de TVQ sont dans les réglages de facturation du compte Stripe live. BCR ne connaît pas la province des photographes : à leur demander avant la première déclaration s'il y en a hors du Québec.

## Si les taxes passent un jour en plus

Le code, testé et jamais installé, est au commit `1628585` : migration 56, fonctions Edge, suite de tests, clause de contrat et étapes d'activation. Revérifier le numéro de migration.
