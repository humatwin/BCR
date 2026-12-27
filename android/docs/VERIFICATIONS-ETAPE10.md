# Vérifications de l’étape 10 · Sécurité

[État](ETAT.md) · 27 décembre 2026 · Revue du code, de l’APK `stagingRelease` et de l’historique de la branche

**Le plan demandait une revue indépendante. Celle-ci a été faite par l’auteur du code.** Une seconde lecture reste souhaitable avant une publication.

## Constats

| Sujet | Constat |
|---|---|
| Environnements | Une compilation porte une seule adresse et une seule clé, publiable. Un réglage absent, une autre adresse ou une clé secrète empêche l’app de démarrer. La production est désactivée et n’a ni adresse ni clé dans le projet. Son adresse n’est pas dans l’APK de staging. |
| Secrets | Aucun dans l’APK ni dans les commits de la branche. La seule clé présente est la clé publiable de staging, faite pour être embarquée. |
| Session | Chiffrée en AES-GCM par une clé du Keystore qui ne quitte pas l’appareil. Un seul renouvellement à la fois. Une réponse tardive ne rouvre pas un compte quitté. |
| Mots de passe et codes | Jamais gardés sur l’appareil, jamais journalisés. |
| Sauvegardes | Désactivées, pour le nuage comme pour le transfert vers un autre appareil. |
| Transport | HTTPS seulement, un seul hôte, redirections refusées, réponse limitée à 4 Mo, aucune relance silencieuse. |
| Permissions | Internet et état du réseau pour les données et l’économie de données. Notifications, demandées au premier choix. Réveil et redémarrage, ajoutés par WorkManager pour le relevé. Aucun accès aux photos, à la position, aux contacts ou au micro : le sélecteur d’Android remet une seule image. |
| Portes d’entrée | Seul l’écran principal est ouvert aux autres apps. Il n’accepte que des thèmes connus et des identifiants bien formés. Les trois autres composants exportés, amenés par AndroidX, exigent une permission du système. |
| Lecteur YouTube | Page construite par l’app avec un identifiant vérifié. Aucun accès aux fichiers, aucun pont vers l’app, hôtes limités à YouTube. Un autre lien s’ouvre dans le navigateur. |
| Contenu retiré | Une fiche masquée, une photo ou une vidéo retirée n’est plus affichée après relecture. Une image déjà vue peut rester dans le cache jusqu’à l’effacement. |
| Journaux | L’app n’écrit rien dans les journaux d’Android. |
| Bibliothèques | 189 composants comparés à la base publique [OSV](https://osv.dev). Une alerte, corrigée ci-dessous. Second contrôle après correction : aucune. |

## Défauts corrigés

- **Effacement interrompu.** Si l’app s’arrêtait pendant une suppression de compte ou « Supprimer mes données », des fichiers chiffrés pouvaient rester. L’intention est maintenant gardée en premier et le lancement suivant termine le travail, sans toucher au compte ouvert depuis. Deux tests le vérifient.
- **Données du lecteur web.** Les témoins et le stockage de YouTube partent aussi à l’effacement.
- **Guava 33.3.1**, amené par Media3, était visé par [CVE-2026-102554](https://osv.dev/vulnerability/GHSA-xxph-c9ww-hj94), un déni de service par désérialisation Java. BCR n’utilise pas ce mécanisme. Version relevée à 33.7.2.

## Essai d’effacement sur Android 17

Invité avec un favori sur staging, puis « Supprimer mes données ». L’app est coupée de force 0,15 s après la confirmation. Le profil et le favori ne sont plus sur l’appareil. Au lancement suivant, l’app redemande la langue. Il reste des fichiers techniques vides de contenu personnel : file de WorkManager, index des caches et langue des widgets.

La reprise d’un effacement resté à moitié fait est prouvée par les tests unitaires, pas par cet essai : la coupure est arrivée après la fin de l’effacement. L’essai avec un vrai compte de staging n’a pas été refait.

## Limites connues

- Si la réponse à une suppression se perd, l’app le dit et ne répète pas la demande. Les données locales restent alors jusqu’à « Supprimer mes données ».
- Un appareil compromis (accès root) peut lire la mémoire de l’app. Aucune détection n’est faite.
- Aucun épinglage de certificat : une rotation chez l’hébergeur couperait l’app.
- Les règles d’accès aux données sont celles du serveur. Elles n’ont pas été attaquées ici.
