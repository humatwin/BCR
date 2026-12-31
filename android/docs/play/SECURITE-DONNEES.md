# Google Play · Sécurité des données

[Guide](GUIDE.md) · Réponses proposées, tirées du code au 27 décembre 2026. Règles lues dans l’[aide de Google](https://support.google.com/googleplay/android-developer/answer/10787469). **Le propriétaire doit les relire : il en répond devant Google.**

| Question | Réponse proposée |
|---|---|
| L’app recueille ou partage des données | Oui |
| Données chiffrées en transit | Oui, HTTPS seulement |
| Création de compte | Courriel et mot de passe |
| Suppression du compte dans l’app | Oui : Plus, Réglages, Supprimer mon compte |
| Lien web de suppression | `https://bcrapp.ca/supprimer-compte` |
| Publicité | Aucune |

## Données recueillies

Tout est facultatif : l’app s’utilise en invité.

| Type chez Google | Dans BCR | But |
|---|---|---|
| Adresse courriel | Compte | Gestion du compte |
| Nom | Association de la fiche | Fonction de l’app |
| Identifiants utilisateur | Identifiant du compte, numéro de membre Badminton Canada | Fonction de l’app, gestion du compte |
| Autres renseignements personnels | Âge et province à l’inscription, rôle, langue, ville | Fonction de l’app, gestion du compte |
| Photos | Photo de profil choisie | Fonction de l’app |
| Autre contenu créé | Réponses « À propos » | Fonction de l’app |
| Autres actions | Tournois marqués « J’y participe » | Fonction de l’app |
| Autres actions | Analyste IA : identifiant du rapport et type de droit utilisé, pour compter les analyses | Fonction de l’app |
| Recherches dans l’app | Nom de joueur ou de tournoi cherché, envoyé pour répondre à la demande | Fonction de l’app, traitement éphémère à confirmer avec le serveur |

## Données transmises à un tiers

Ouvrir un direct charge le lecteur YouTube, depuis son adresse à confidentialité renforcée (`youtube-nocookie.com`). Google peut alors recevoir l’adresse IP, des identifiants d’appareil et des actions dans le lecteur. Proposition : déclarer « Identifiants de l’appareil ou autres » et « Interactions avec l’app » comme partagés, facultatifs, pour la fonction de l’app.

Supabase et Google Cloud traitent les données pour BCR. Google les considère comme des fournisseurs de services, pas comme un partage.

## Données qui restent sur l’appareil

Favoris, choix d’alertes, dernier résumé des widgets, langue et mode. Analyste IA : la vidéo choisie est lue sur place, jamais copiée ni envoyée. Les rapports et les trajectoires restent sur le téléphone, hors des sauvegardes, et disparaissent avec le compte. Elles n’ont pas à être déclarées. L’app n’a ni mesure d’usage, ni rapport de plantage, ni identifiant publicitaire.

## Si les achats ouvrent un jour

L’app actuelle ne vend rien. Avec la boutique, ajouter « Historique des achats » (compte BCR, fonction de l’app) et relire ce que la bibliothèque de Google mesure elle-même. BCR ne reçoit jamais de numéro de carte.
