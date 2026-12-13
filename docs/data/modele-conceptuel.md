# BCR 2 · Modèle conceptuel des données sportives

13 décembre 2026 · [Inventaire](inventaire.csv) · [Schéma expérimental](modele.sql) · [Contrôles](verifier.mjs) · [Cas Sherbrooke](sherbrooke-2026.json)

Le modèle répond à quatre questions. Qui joue ? Dans quelle épreuve ? Quel résultat a été publié ? Quelle source le confirme ? Chaque fait daté doit pouvoir être restitué dans son contexte. Les statistiques suivent les résultats confirmés. Les simulations restent dans une série indépendante.

**Lecture des figures.** Chaque relation se lit dans les deux sens. Une barre indique une occurrence obligatoire, un cercle rend le lien facultatif et la patte d’oie autorise plusieurs occurrences. Les noms SQL du prototype figurent dans les tableaux. Les extensions marquées « cible » restent à implémenter.

## 1. Identités et sources

```mermaid
erDiagram
    JOUEUR ||--o{ ALIAS : utilise
    JOUEUR ||--o{ RAPPROCHEMENT : concerne
    OBSERVATION ||--o{ RAPPROCHEMENT : justifie
    OBSERVATION ||--o{ ALIAS : documente
    JOUEUR ||--o{ AFFILIATION : declare
    CLUB ||--o{ AFFILIATION : accueille
```

| Entité | Identité, attributs et contraintes |
|---|---|
| Observation · source_record | Source, portée, clé externe, URL, empreinte, instant de collecte et version du parseur. Une observation identique du même parseur est dédupliquée. |
| Joueur · player | ID BCR indépendant du nom, nom d’affichage. Une personne peut avoir plusieurs clubs et numéros au fil du temps. |
| Alias · player_alias | Joueur, orthographe originale, clé normalisée et observation. Plusieurs joueurs peuvent partager une clé. |
| Rapprochement · identity_link | Espace de noms, valeur externe textuelle, joueur, preuve, état et date de décision. Un seul lien confirmé actif par espace et valeur. |
| Club et affiliation · club, affiliation | Club, joueur, début, fin éventuelle et preuve. Si la date de début est inconnue, conserver le club observé sans inventer une période. |

**Décision d’identité.** Distinguer le numéro de membre BQ, le numéro de membre Canada, le paramètre de profil et le numéro local au tournoi. La portée inclut le tournoi ou l’édition si nécessaire. Garder les zéros initiaux. Un numéro concordant avec un nom compatible fournit un candidat. Confirmer après vérification de la portée. Une différence de club seule ne suffit pas pour rejeter le lien. Deux homonymes restent deux résultats. Révoquer la décision erronée et réexaminer les faits concernés avant de republier.

**Cible de traçabilité.** Une source possède plusieurs exécutions. Une exécution observe zéro à plusieurs documents et un document peut réapparaître dans plusieurs exécutions. Conserver les tentatives, erreurs, dates et compteurs séparément du contenu dédupliqué. Une décision de rapprochement doit avoir un historique avec motif et auteur. Prévoir plusieurs preuves par fait et une politique de conservation avant toute publication. Les identifiants utilisés pour le rapprochement restent internes par défaut.

## 2. Compétitions et doubles

```mermaid
erDiagram
    TOURNOI ||--o{ REFERENCE : possede
    TOURNOI ||--o{ EPREUVE : propose
    EPREUVE ||--o{ TABLEAU : organise
    EPREUVE ||--o{ INSCRIPTION : accepte
    COMPOSITION ||--o{ INSCRIPTION : participe
    TABLEAU ||--o{ PLACEMENT : contient
    INSCRIPTION ||--o{ PLACEMENT : progresse
    TABLEAU ||--o{ RENCONTRE : programme
```

| Entité | Identité, attributs et contraintes |
|---|---|
| Tournoi · tournament | ID interne, titre, ville, fuseau, dates locales inclusives. La fin suit ou égale le début. |
| Référence · tournament_ref | Source et identifiant externe, titre brut et normalisé, preuve. Une référence pointe vers un seul tournoi. Normaliser l’UUID TournamentSoftware et conserver ses alias. |
| Épreuve · event | Tournoi et identifiant local, code original, discipline, classe, tranche d’âge et taille du côté. SMA donne MS en A à Sherbrooke. Préserver les codes inconnus en attente de correspondance. |
| Composition · subject | Un individu ou deux joueurs distincts. Pour une paire, le plus petit ID est rangé en premier. La vue membership permet de chercher l’un ou l’autre. L’ordre d’affichage reste dans la source. |
| Inscription · entry | Une composition complète dans une épreuve. La taille doit correspondre à la discipline. Des partenaires différents donnent deux compositions. |
| Tableau · draw | Épreuve et identifiant local, titre, phase, format et capacité. La capacité inclut parfois des places libres. |
| Placement · placement | Une inscription dans un tableau de la même épreuve, avec tête de série et position telles que publiées. La progression crée un autre placement. |
| Rencontre · fixture | Tableau et clé stable, tour. L’heure, le terrain et le score ne font jamais partie de la clé. Une clé ambiguë exige une revue. |

**Exemple.** Si A et B sortent des poules et jouent les éliminatoires, on conserve deux joueurs, une paire, une inscription et deux placements. Si A joue ensuite avec C dans un autre tournoi, l’historique de A avec B ne change pas. Une égalité de cotes individuelles ne crée jamais une équipe.

**Cible organisationnelle.** Une organisation peut gérer plusieurs circuits. Chaque circuit possède des saisons et chaque étape relie une saison à un tournoi. Un tournoi peut compter pour plusieurs circuits. Une organisation peut aussi être hôte ou partenaire du tournoi. Un site possède plusieurs terrains, chacun identifié dans son site. Un tournoi réserve des sites sur des périodes. Une règle d’inscription par tournoi et classe porte les exigences, les fenêtres et les tarifs avec devise. Une demande incomplète ou en réserve existe avant le placement. Conserver ses changements de statut et les remplacements de partenaires séparément. Une place finale relie une inscription à une épreuve avec bornes basse et haute, afin de représenter 3/4 et les ex æquo.

## 3. Calendrier et résultats

```mermaid
erDiagram
    RENCONTRE ||--o{ VERSION : evolue
    OBSERVATION ||--o{ VERSION : documente
    PLACEMENT o|--o{ VERSION : cote_A
    PLACEMENT o|--o{ VERSION : cote_B
    VERSION ||--o{ MANCHE : contient
```

Une version de rencontre (match_version) est identifiée par la rencontre et son numéro de révision. Elle porte ses deux côtés, le terrain, l’heure UTC si connue, l’ordre relatif, l’état, le vainqueur et la preuve. Chaque manche (game) appartient à une seule version et possède un numéro et deux scores entiers positifs ou nuls.

| État | Côtés | Vainqueur | Scores |
|---|---|---|---|
| Prévu | 0 à 2 | Aucun | Aucun |
| En cours | 2 | Aucun | Facultatifs, manche partielle possible |
| Terminé | 2 | Requis | Si présents, manches sans égalité et majorité cohérente avec le gagnant |
| Abandon | 2 | Requis | Le gagnant peut être mené |
| Forfait | 2 | Requis | Aucune manche fictive |
| Annulé | 0 à 2 | Aucun | Conserver les observations antérieures |

Les deux côtés doivent provenir du même tableau et ne partager aucun joueur. Une rencontre dont le gagnant est connu sans détail des manches peut exister. Elle ne doit pas alimenter les statistiques de points. Un passage automatique au tour suivant est une progression de tableau. Ne pas le comptabiliser comme un match joué.

**Contrôle de publication.** Les clés et contraintes SQL rejettent les incohérences locales. La vue invalid_match signale les anomalies entre plusieurs lignes. La vue current_match sélectionne la plus récente révision acceptable. Écrire une révision et ses manches dans une seule transaction, contrôler le lot complet puis publier. Une version signalée reste consultable pour diagnostic. La procédure de publication et l’interdiction des modifications directes restent à implémenter. Les limites de points et le nombre de manches dépendent du règlement applicable.

**Cible diffusion.** Une version de programmation doit pouvoir évoluer sans recopier les scores. Une correction de tableau relie les anciennes et nouvelles rencontres avec un motif. Un flux autorisé peut fournir des échanges ordonnés par rencontre, séquence et révision. Conserver l’instant observé, le serveur si connu et le score après échange. Ne jamais reconstituer les échanges à partir du score final.

## 4. Classements

```mermaid
erDiagram
    EDITION ||--o{ LIGNE_ABC : publie
    EDITION ||--o{ LIGNE_CANADA : publie
    JOUEUR ||--o{ LIGNE_ABC : obtient
    COMPOSITION ||--o{ LIGNE_CANADA : obtient
    OBSERVATION ||--o{ EDITION : justifie
```

| Entité | Clé et mesures |
|---|---|
| Édition · edition | Famille ABC ou CAN, série, période et révision. Conserver date effective et preuve de collecte. Une édition appartient exclusivement à une famille. |
| Ligne Québec · abc_row | Édition, joueur, classe. Club d’origine, NTS/CoteS, NTD/CoteD, NTM/CoteDX, NT23/Cote23/Rg23. Conserver les zéros et les absences séparément. Le numéro et le nom proviennent du rapprochement et de l’observation. |
| Ligne Canada · national_row | Édition, discipline, composition. Rang publié, points et nombre de tournois. Plusieurs sujets peuvent partager un rang. Les valeurs inférieures à 1 000 sont admises. |

**Cible analytique.** Une contribution de tournoi relie une ligne de classement à une compétition et éventuellement une épreuve. Conserver semaine, barème, résultat, points et statut de prise en compte s’il est connu. Le classement BCR possède ses propres versions d’algorithme et des écritures de variation par résultat confirmé. Une correction déclenche un recalcul chronologique. Une prévision ne crée aucune écriture de résultat.

## 5. Justification et vérification

- [Cas témoin](sherbrooke-2026.json) · 15 épreuves, 121 tableaux, 451 inscriptions cumulées par épreuve. Garder 274 entrées générales et 270 joueurs comme mesures séparées. Les tests rejouent les codes et nombres de tableaux deux fois avec des identifiants fictifs. Ils ne valident pas l’extraction du site.
- Recherche · conserver les graphies originales. Pour une égalité normalisée, décomposer les accents, découper la ponctuation et trier les mots. Les résultats sont des candidats, jamais une preuve d’identité. Pour les recherches partielles, tester ensuite des index trigrammes PostgreSQL sur les noms et leurs alias.
- Historique · interroger membership puis entry, les côtés de current_match et les manches de la même révision. Pour les confrontations, chercher les deux orientations. Deux joueurs du même côté ne sont pas adversaires.
- Classement · sélectionner explicitement la série, la période et la dernière révision complète, puis ordonner par rang et identifiant. Ne pas confondre dernier téléchargement et dernière édition effective.

### Reproduire les contrôles

Depuis la racine du dépôt avec Node.js 24, exécuter `node docs/data/verifier.mjs`. Le test utilise une base SQLite en mémoire, sans accès au réseau ni aux données de production. Il vérifie les contraintes, les corrections, la déduplication des épreuves et tableaux, les homonymes, les paires, les classements et le plan d’accès exact après ajout de 10 000 alias synthétiques.

**Avant production.** Valider sur PostgreSQL les types natifs, contraintes, transactions concurrentes et plans de recherche. Vérifier les formats d’identifiants sur plusieurs éditions, tester les imports incomplets, les changements de composition et le rapprochement réversible. Mesurer le 95e percentile sur une charge réaliste. Les tables du prototype ne constituent pas une migration de production.
