# Le Journal BCR mensuel (v1)

Groupe E de TASKS.md. Demande du propriétaire le 2026-12-20 : « faisons le journal et pouvoir l'éditer sur le site admin ».
Migration [44](../db/backend/44_journal.sql), [retrait](../db/rollback/44_journal.down.sql), [tests](../db/tests/44_journal.sql).
Éditeur : section « Journal BCR » du [site admin](site-admin.md) (`admin-web/src/pages/Journal.tsx`).

## Cycle d'une édition

1. **Générer** (site admin, session 2FA) : choisir le mois, « Générer le brouillon ». Le contenu est calculé sur les données
   validées puis **figé** dans l'édition. Parution par défaut : le 1er du mois suivant à 19 h, heure de Montréal.
2. **Relire et éditer** : titre et introduction (FR, EN facultatif), couverture (joueur et moment fort, légende), heure de
   parution, éléments à masquer (une case par mention, liste de classement et moment fort), légendes des mentions et des
   moments forts. Chaque enregistrement augmente la révision (deux administrateurs ne s'écrasent pas) et est journalisé.
3. **Régénérer** (brouillon seulement) : recalcule le contenu ; titre, couverture, masqués et légendes sont conservés.
4. **Programmer** : l'édition paraît seule à l'heure prévue, sans tâche planifiée. Refusé avant la fin du mois.
   Avant parution : modifiable, ou « Déprogrammer ».
5. **Parue** : figée. En cas de problème, « Retirer » la cache aussitôt ; « Remettre en brouillon » permet de la corriger.

## Contenu généré

- Classements : élite Canada (10 premiers) en simple et double, meneurs par province et par catégorie d'âge (3 premiers),
  copie de `bcr_rankings_v1` au moment de la génération (rang, mouvement, province).
- Mentions : joueur le plus actif, plus longue série de victoires (≥ 3), match le plus serré (3 manches, plus petit écart),
  plus grande progression de cote (cote non provisoire), retour du mois (victoire après ≥ 180 jours sans match), premières
  victoires, premiers titres (finale du tableau principal), le plus de titres (≥ 2).
- Moments forts publiés du mois (12 au plus).
- Génération de novembre 2026 sur staging : 1 903 matchs, 40 mentions de 8 types, 0,6 s.

## Confidentialité

Le Journal ne montre rien qui ne soit déjà public : mentions limitées au répertoire public (`bcr_app.directory`, fiches non
masquées), revérifiées à chaque lecture ; noms des classements identiques à `bcr_rankings_v1` ; moments forts seulement s'ils
sont publiés avec droits attestés (`highlight_visible`), revérifiés à chaque lecture. Aucune photo, aucun numéro de membre.
Une fiche masquée après la parution disparaît des mentions de l'édition.

## Fonctions

| Fonction | Accès | Rôle |
| --- | --- | --- |
| `bcr_admin_journal_v1(p_limit, p_offset)` | admin 2FA | Liste des éditions, `suggested_month` (mois précédent sans édition) |
| `bcr_admin_journal_generate_v1(p_month, p_revision)` | admin 2FA | Crée le brouillon ; régénère avec la révision |
| `bcr_admin_journal_get_v1(p_edition)` | admin 2FA | Édition, contenu brut (avec identifiants) et aperçu lecteur |
| `bcr_admin_journal_save_v1(p_edition, p_revision, p_patch)` | admin 2FA | Correctif partiel : `title_fr`, `title_en`, `intro_fr`, `intro_en`, `cover_player`, `cover_clip`, `cover_caption_fr`, `cover_caption_en`, `publish_at`, `hidden`, `captions` |
| `bcr_admin_journal_state_v1(p_edition, p_revision, p_action)` | admin 2FA | `schedule`, `unschedule`, `withdraw`, `restore` |
| `bcr_admin_journal_log_v1(p_edition)` | admin 2FA | Historique |
| `bcr_journal_home_v1()` | invités, sessions | `next` (compte à rebours « Le Journal de novembre paraît dans 3 jours ») et `latest` (`fresh` pendant 48 h : l'app ouvre la couverture) |
| `bcr_journal_edition_v1(p_month)` | invités, sessions | Édition parue, masqués retirés, légendes appliquées |
| `bcr_journal_archive_v1(p_limit, p_offset)` | invités, sessions | Éditions parues |
| `bcr_journal_player_v1(p_player)` | invités, sessions | Éditions où la fiche paraît, badge « Dans le Journal de novembre 2026 » |
| `bcr_journal_personal_v1(p_month, p_player)` | invités, sessions | « Ton mois en chiffres » : matchs, victoires, tournois, manches, cotes et variation, meilleur moment fort, libellé de classement, `in_journal` |

Erreurs : `{ok:false, code, message:{fr,en}, field?}` avec `not_found`, `conflict`, `invalid_field`, `state_denied`,
`month_open`, `empty_edition`, `player_unavailable`, `clip_unavailable`, plus les codes d'accès habituels.

## Notifications de parution (migration 45)

Accord du propriétaire le 2026-12-20. [Migration](../db/backend/45_journal_notifications.sql),
[retrait](../db/rollback/45_journal_notifications.down.sql), [tests](../db/tests/45_journal_notifications.sql).

- Nouvelle catégorie `journal` (« Journal BCR ») : push actif par défaut, courriel inactif, réglable dans l'app comme les
  autres (`bcr_notification_settings_v1`, désabonnement par courriel compris).
- Tâche pg_cron `bcr-staging-journal` toutes les 5 minutes (staging seulement) : `bcr_app.journal_announce()`.
  1. Dès la parution : « Tu es dans le Journal » aux titulaires des fiches présentes dans la version publique
     (couverture, mention ou classement), « Tu figures dans le Journal BCR de novembre. Découvre-le avant tout le monde ! ».
  2. 15 minutes plus tard : « Le Journal BCR est paru » à tous les autres comptes actifs.
- Une seule notification par compte et par mois, même après retrait et reprogrammation. Rien pour une édition parue depuis
  plus de 3 jours, ni pour une édition retirée. Plage de silence 22 h à 8 h respectée par la file de 21.
- Textes sans nom de tiers. Charge utile : `{month, in_journal}` ; l'app ouvre l'édition du mois.
- Le site admin affiche l'état des envois sous chaque édition (`announced` dans `bcr_admin_journal_v1`).

## Pas encore (à décider ou à faire)

- Écrans de l'app (accueil, édition, archive, badge, « Ton mois en chiffres ») et cartes Story (E4) : fil iPhone.
- Classements par club (pas de club fiable en base) ; rang dans son club (E3).
- Votes du public (E5) et commandites (E7, accord commercial requis).
