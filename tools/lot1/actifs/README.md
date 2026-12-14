# BCR | Joueurs actifs au 13 décembre 2026

Un profil est actif dès son premier match observé avec des points joués, entre le 14 décembre 2025 et le 13 décembre 2026 inclus. Cette définition glissante évite de remettre le compteur à zéro le 1er janvier. La vue activite_annuelle donne le détail par année civile. Une absence dans les données veut dire « activité non observée ».

## Utilisation

- actifs.csv contient les 2 740 profils actifs pour la période. 68 n’ont qu’une rencontre observée. 734 apparaissent dans plusieurs tournois. Les numéros proposés sont réservés au rapprochement interne.
- BCR-actifs.sqlite contient les données de départ et le registre. Pour les profils, utiliser joueurs_actifs et liens_actifs. La table participants du lot initial reste inchangée et inclut des horaires futurs.
- a_revoir.csv regroupe les cas à examiner, y compris les candidats ABC et les profils locaux. Les occurrences sans ID sont volontairement exclues des profils. Un cas de collision peut regrouper plusieurs personnes.
- Pour recalculer avec Node.js 24, exécuter `node actualiser.cjs 2026-12-13` dans ce dossier. Le script remplace les deux CSV et reconstruit les liens dans la même base. Il ne télécharge rien. Conserver et sauvegarder registre_bcr, affectations et arbitrages lors de toute migration. Une base vierge générerait de nouveaux UUID. Les éditions de référence ABC sont celles du lot de départ, à mettre à jour pour une collecte ultérieure.

## Règles de rapprochement

Le préfixe BCR suivi d’un UUID aléatoire identifie une fiche. Les noms sont normalisés pour la recherche en retirant accents, ponctuation et mentions de têtes de série. La graphie d’origine reste dans matchs. Le numéro fédéral est conservé comme texte.

1. Si un seul numéro correspond au nom dans les références et dans les résultats classants du tournoi, la fiche est candidate au rapprochement entre tournois. À défaut, la même règle s’applique au circuit ABC avec les trois derniers relevés québécois. Même un nom unique ne prouve pas l’identité.
2. Sans correspondance suffisante, la fiche reste locale au tournoi. Une piste hors tournoi est indicative. Ne pas utiliser membre_propose pour fusionner automatiquement des fiches. Un joueur peut avoir plusieurs profils et deux homonymes encore inconnus peuvent partager une fiche.
3. Si plusieurs numéros correspondent ou si le même nom figure deux fois dans une rencontre, laisser l’ID vide. Les collisions exigent une preuve par participant, par exemple un identifiant officiel de tableau. Un arbitre peut inscrire dans arbitrages une clé locale non conflictuelle, un ID existant et sa justification après vérification. Un changement de clé de rapprochement déjà enregistrée déclenche une révision. Les collisions dans un match restent exclues même après arbitrage.
4. Le registre ne constitue pas un système de connexion. Ne pas y rattacher de données médicales ou de compte à partir du seul nom.

## Contrôles

8 549 rencontres dans 34 compétitions, du 27 décembre 2025 au 1er novembre 2026. Les 8 453 résultats cohérents sont complétés par 15 abandons avec score positif et 81 résultats à une manche à revoir, uniquement pour détecter l’activité. Aucun résultat futur, forfait, exemption, annulation ou abandon sans score. Le calcul ne certifie pas les résultats pour l’Elo.

Sur 25 148 places, 17 392 ont un rapprochement proposé avec un membre, 7 578 sont locales et 178 restent sans ID. Le total des profils est différent du nombre de personnes distinctes. La couverture des compétitions est partielle. Cette version SQLite est indépendante de Supabase.
