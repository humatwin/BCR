# Vérifications de l’étape 8

[État](ETAT.md) · 27 décembre 2026 · Variante `stagingDebug`

| Contrôle | Résultat |
|---|---|
| Tests unitaires | 157 réussis, 0 échec |
| Tests sur Android 17 (API 37) | Suite complète de 62 tests : 61 réussis, 1 à corriger (le test cherchait une ligne hors de l’écran). Après cette correction et les deux corrections de l’app notées plus bas, les tests des alertes, du partage et des notifications ont été repassés avec succès. |
| Tests sur Android 8 (API 26) | 67 réussis, 0 échec, suite complète, avec les 5 essais de coupure ajoutés pour l’étape 9 |
| Lint | Aucune erreur, 56 avertissements |
| Staging, en invité | Image d’une vraie fiche ouverte dans la feuille de partage d’Android 17, sans envoi. Alerte activée, relevé inscrit auprès d’Android, puis lancé app fermée. Aucun plantage. Aucune capture de cet essai n’est publiée. |

## Contrôles demandés par le plan

| Contrôle | Constat |
|---|---|
| Fiche complète, vide, en anglais, texte à 200 % | Image correcte. Une fiche vide montre des tirets, sans rang inventé. |
| Permission | Demandée au premier choix seulement. Après un refus, l’écran mène aux réglages d’Android. Un nouveau choix peut redemander tant qu’Android le permet. |
| Doublons | Un second relevé n’envoie rien. Quatre relevés lancés ensemble n’en font qu’un. |
| Nuit et changement d’heure | Rien de 22 h à 8 h à Montréal. Vérifié aux deux changements d’heure. |
| Ouverture | App fermée ou déjà ouverte, le bon écran s’affiche. Une rotation ne rejoue pas l’alerte. Une intention étrange est ignorée. |
| Relevé | Un seul travail, toutes les trois heures, avec réseau et batterie suffisante. Retiré quand plus rien n’en a besoin. |
| Widgets | Posés par un vrai hôte de widgets. Petit, large, bas, vide, sans fiche et texte à 200 %. |
| Déconnexion | Alertes, historique et résumé des widgets effacés. |

## Défauts trouvés et corrigés

- « Les notifications sont désactivées » s’affichait sur Android 17 avant même la première demande.
- L’édition du Journal qui s’ouvre d’elle-même pouvait passer devant une vidéo demandée par une alerte.
- Un toucher rapide sur deux interrupteurs pouvait être perdu pendant un relevé.
- « Badminton Canada » était coupé dans le petit widget, et le texte à 200 % débordait.

## Relecture de sécurité

Faite par l’auteur du code, sans second relecteur.

- Permissions finales : Internet, état du réseau, notifications, réveil et reprise après redémarrage.
- Seul l’écran principal est ouvert aux autres apps. Il n’accepte que des thèmes connus et des identifiants bien formés.
- L’image est prêtée en lecture à une seule app. Le résumé des widgets n’a ni nom ni numéro de membre.
- Une notification est privée sur l’écran verrouillé.

## Non vérifié

- Heure réelle des relevés sur un téléphone, où chaque marque économise la batterie à sa façon.
- Envoi dans une vraie app de messagerie ou de réseau social.
- Une vraie alerte provoquée par un changement sur staging. Les nouveautés sont simulées dans les tests.
- TalkBack par une personne qui l’utilise.

[Captures](captures-etape8/) avec des données fictives.
