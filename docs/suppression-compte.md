# Suppression du compte • 2026-12-22

Exigence Apple 5.1.1(v) : une app qui permet de créer un compte doit permettre de le supprimer dans l'app. [Migration 52](../db/backend/52_account_delete.sql), [retrait protégé](../db/rollback/52_account_delete.down.sql), [tests](../db/tests/52_account_delete.sql), [fonction Edge](../supabase/functions/bcr-account-cleanup/handler.ts).

## Contrat pour l'app

`POST /rest/v1/rpc/bcr_account_delete_v1`, corps `{}`, JWT de l'utilisateur. L'app demande la confirmation avant l'appel : le serveur supprime immédiatement et sans retour possible.

| Réponse | Sens |
| --- | --- |
| `{"ok":true}` | Compte supprimé. Effacer la session locale et revenir en invité. |
| `ok:false`, `session_required` | Session fermée, courriel non confirmé ou compte suspendu. Après un appel dont la réponse s'est perdue, ce code veut dire que le compte n'existe plus. |
| `ok:false`, `last_admin` | Seul administrateur de BCR : en nommer un autre d'abord. |
| Erreur HTTP | Rien n'a été supprimé (transaction annulée). Proposer de réessayer. |

L'abonnement Analyste acheté dans l'App Store ne peut être arrêté que par la personne, dans les réglages Apple. L'app doit le dire avant la confirmation et ouvrir la gestion des abonnements.

## Ce qui est effacé tout de suite

Compte de connexion (courriel, mot de passe, identités, sessions, jetons, 2FA), rôles, réglages, favoris, tournois enregistrés, « À propos », photo de profil, notifications et appareils, signalements de match, mesures d'usage, liens avec une fiche, preuves d'identité, tutelles, lien Stripe. Les photos jamais vendues, leur prix et leurs attributions aussi. Une fiche amateur, créée par la personne, est renommée « Compte supprimé » et masquée.

Les fichiers suivent en une minute environ par `bcr-account-cleanup`, qui arrête aussi l'abonnement mensuel BCR Photos chez Stripe, sans attendre la fin du mois et sans remboursement automatique.

## Ce qui reste

| Élément | Raison |
| --- | --- |
| Fiche sportive publique et résultats | Données de compétition, indépendantes du compte |
| Réservation de la fiche (`released_profiles`) | La fiche n'est jamais rendue au premier venu. Une personne qui revient demande un examen à l'administrateur. Aucune identité gardée |
| Commandes payées | Comptabilité, remboursements et litiges |
| Original d'une photo déjà vendue | Téléchargement par ses acheteurs seulement : ni publique, ni en vente. Effacé si aucune vente n'a finalement abouti après 7 jours |
| Contrat de photographe accepté | Preuve contractuelle en lecture seule (06) |
| Demande de retrait de photo en attente | L'administrateur doit encore la traiter. Le texte libre est effacé |
| Décisions d'administrateur | Historique |

Quand un de ces éléments en dépend, une ligne `bcr_app.users` reste avec `deleted_at` : un identifiant aléatoire, sans courriel, nom ni connexion. Sinon la ligne disparaît aussi. Stripe conserve ses propres registres. Durée de conservation des commandes payées et des contrats de photographe : six ans, approuvée par JN le 2026-12-22. Aucune purge automatique n'existe encore à cette échéance (voir TASKS.md).

Un compte suspendu ne peut pas se supprimer dans l'app : la personne doit écrire à BCR.

## Fonctionnement

- Tout se fait dans une transaction. `bcr_app.users.auth_id`, colonne calculée, garde la protection « restrict » vers `auth.users` : un compte BCR ne peut pas être effacé depuis le tableau de bord Supabase sans passer par la fonction.
- `bcr_app.cleanup_tasks` est la file. `bcr_app.cleanup_wake()` tourne chaque minute (pg_cron) et n'appelle la fonction Edge que si une tâche attend. En cas d'échec : reprise après 5 min, puis 10, 20… un jour au plus, sans abandon.
- Surveiller les échecs : `select kind,bucket,attempts,created_at from bcr_app.cleanup_tasks where attempts>3;`. Une tâche `subscription` bloquée peut vouloir dire que la personne est encore facturée : l'arrêter dans Stripe.
- Suspendre : `update bcr_app.cleanup_settings set enabled=false;`.
- Toute future table qui contient un identifiant de compte doit être traitée dans `bcr_account_delete_v1`. La suite 52 parcourt toutes les tables `bcr_app`, `bcr_photo_web` et `auth` pour y chercher des restes, mais elle ne voit que les tables remplies par ses données fictives : y ajouter une ligne pour chaque nouvelle table.

## Mise en production

Faite le 2026-12-22 (UTC) avec l'accord de JN, qui a choisi de garder les photos vendues pour leurs acheteurs. Migration `bcr_prod_52_suppression_compte`. Étapes suivies :

1. Déployer `bcr-account-cleanup`, `verify_jwt` désactivé (aucun paramètre, aucun droit donné à l'appelant).
2. Installer 52 avec deux remplacements : `https://tfhofsevbgrdeypryuqk.supabase.co` par `https://lzqcugneykyvfzttbjdm.supabase.co`, et `bcr-staging-account-cleanup` par `bcr-account-cleanup`.
3. Vérifier les droits, la tâche pg_cron, puis un compte fictif de bout en bout.
4. Prévenir le fil App Store.
