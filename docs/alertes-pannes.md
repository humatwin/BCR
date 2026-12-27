# Alertes de panne • migration 62

Demande de JN (2026-12-26) : voir les pannes dans le site admin et recevoir un courriel avec toutes les informations. Aucun coût ajouté.

## Fonctionnement

Toutes les 5 minutes, pg_cron appelle `bcr_app.monitor_wake()`, qui réveille la fonction Edge `bcr-monitor` :

1. `bcr_monitor_begin_v1` : contrôles en base. Au plus un passage toutes les 4 minutes, donc un appel extérieur ne déclenche rien de plus.
2. Essais des lectures publiques, comme un invité : classements, recherche, accueil, connexion, et `bcrapp.ca/confirmer` en production. Deux échecs de suite sont exigés.
3. Lecture des journaux Supabase : erreurs 5xx vécues par de vrais utilisateurs et refus 429 de la connexion.
4. `bcr_monitor_report_v1` enregistre et réserve les courriels, Resend les envoie, `bcr_monitor_mail_v1` note le résultat.

Si la fonction Edge ne répond pas, le réveil fait les contrôles en base et ouvre la panne « Les fonctions serveur ne répondent pas ».

| Contrôle en base | Seuil |
| --- | --- |
| Tâches `bcr-*` | dernière exécution en échec, échec depuis 15 min, ou retard sur l'horaire (`cron_grace`) |
| Sources (`monitor_settings.sources`) | aucune lecture acceptée depuis le nombre d'heures réglé |
| Statistiques | matchs reçus depuis plus d'une heure et pas encore comptés |
| Suppressions de compte, photos | 5 essais échoués |
| Taille de la base | 80 % de 500 Mo ; importante à 95 % |
| Courriels du jour | 70 % de 100 ; importante à 90 %. C'est un minimum : un compte ne garde que son dernier envoi |

## Vie d'une panne

- Une panne qui dure garde une seule ligne et un seul courriel de début. Un retour dans les 30 minutes la rouvre.
- Le courriel « réglée » part 30 minutes après la fin. Une erreur de l'app est fermée après une heure sans nouvelle erreur.
- Une erreur isolée de l'app reste dans le site admin sans courriel (migration 65, demande de JN du 2026-12-27) : une seule erreur, sans gravité, aucune autre fonction en erreur dans l'heure. Le courriel part dès qu'elle se répète, qu'une autre fonction échoue aussi, ou qu'il s'agit d'un refus 429. Les contrôles en base et les essais publics envoient toujours le leur.
- 20 courriels par 24 h au plus : ils partagent la limite Resend des inscriptions. Un envoi échoué est repris jusqu'à 8 fois.
- Une erreur de l'app contient l'heure, la fonction, le code, la durée, la version de l'app, le message et l'endroit exact dans la base. Jamais l'adresse IP, la ville ni le compte.

## Installation

1. Migration 62, puis déploiement de `bcr-monitor` (`verify_jwt` désactivé).
2. Secrets des fonctions Edge, posés par JN dans Supabase, jamais dans un message :
   - `BCR_RESEND_KEY` : clé Resend limitée à l'envoi.
   - `BCR_LOGS_TOKEN` : jeton Supabase limité au projet, droit « Logs : Read only ». Il expire ; une panne « Les erreurs de l'app ne sont plus lues » le signale.
3. En base : `update bcr_app.monitor_settings set mail_to='…', service_url='…', sources='…'`. L'adresse n'est pas écrite dans ce dépôt public.
4. `select cron.schedule('bcr-monitor','2-59/5 * * * *','select bcr_app.monitor_wake();')` (`bcr-staging-monitor` sur staging). Le décalage de 2 minutes évite de s'ajouter aux tâches lourdes des minutes 0, 5, 10…
5. Site admin › Pannes › « Envoyer un essai ».

Sans secret, tout le reste fonctionne et la page Pannes dit ce qui manque. Pour tout arrêter : `update bcr_app.monitor_settings set enabled=false`.

## Limites

- Si tout Supabase est arrêté, rien ici ne peut envoyer de courriel : il faudrait une surveillance hébergée ailleurs.
- Une erreur qui n'atteint pas le serveur (plantage de l'app, réseau du téléphone) n'est pas vue.
- Les sauvegardes sur le Mac ne sont pas surveillées ici.

## État au 2026-12-26

Installée sur staging (`bcr_monitoring_v1`, tâche `bcr-staging-monitor`, sans secret ni adresse) et en production avec l'accord de JN (`bcr_prod_62_alertes_de_panne`, tâche `bcr-monitor`, deux secrets posés par JN). Fonction `bcr-monitor` version 1 dans les deux. Empreintes des fonctions SQL identiques. La ligne `insert into bcr_app.monitor_settings` porte en production les valeurs indiquées en commentaire.

Vérifié : [suite 62](../db/tests/62_monitoring.sql) sur staging (annulée) ; retrait dans une transaction annulée, aucun objet restant ; sur staging, une tâche volontairement en échec détectée au passage suivant avec son message exact ; en production, aucune fausse alerte au premier passage, journaux lus avec le jeton, courriel d'essai accepté par Resend ; 12 tests Node ; page Pannes dans Chromium avec des réponses simulées.

## Première panne détectée • 2026-12-26, 11 h 35

La recherche de joueurs a dépassé deux fois les 3 secondes permises aux invités. La base était ralentie environ 25 secondes : `bcr_actif.rapprocher()` a duré 27 s au lieu de 3 s, en même temps que cinq autres tâches, dont la surveillance, et l'ouverture de l'app par une personne. Revenue seule au contrôle de 11 h 40. Hors de ce moment, la recherche prend de 50 à 450 ms. Fait : surveillance décalée de 2 minutes (production et staging). Migration 61 installée en production à 11 h 44 : plus de calcul complet quand rien n'a changé.

**Cause corrigée le 2026-12-26 au soir.** Les tâches simultanées n'étaient pas la vraie cause : voir ci-dessous.

## Deuxième panne • 2026-12-26, 21 h 22

Même alerte, sans aucune autre tâche lourde en cours. Aucune erreur 5xx chez de vrais utilisateurs dans les journaux lus. Terminée au contrôle de 21 h 27.

Cause : la mémoire vive de la petite base (plan gratuit, 224 Mo de tampons), pas le processeur. Mesuré en production : le même calcul prend 59 ms à chaque essai, mais les 2 355 pages de `participations`, déjà en cache, se lisent en 1 233 ms la première fois et en 10 ms ensuite. Une page inutilisée depuis un moment coûte environ 0,5 ms à relire. La recherche « li » en lisait plus de 1 400, d'où 1,5 s à chaque contrôle, et plus de 3 s dans les mauvais moments.

Correction, [migration 63](../db/backend/63_search_light.sql), en production depuis le 2026-12-26, 21 h 59 :

- l'indice de mise en avant est calculé d'avance dans `bcr_app.search_scores` : « li » ne lit plus que 105 pages sur staging ;
- un index évite à `bcr-stats` et à la surveillance de relire tous les matchs reçus ;
- `bcr-menage` vide chaque jour l'historique des tâches planifiées (réussites des tâches fréquentes après 2 jours, tout le reste après 60 jours) ;
- `bcr-monitor` attend 15 secondes au lieu de 4 avant son deuxième essai : un ralentissement passager n'est plus annoncé comme une panne.

Limite : les autres lectures de l'app gardent ce coût après une période calme. Seul un plan Supabase avec plus de mémoire l'enlèverait partout ; aucun coût n'est engagé.
