# Décisions BCR Android

[État](ETAT.md) · [Audit de référence](AUDIT.md)

## 26 décembre 2026 · Étape 0

| Sujet | Décision ou consigne retenue | Justification et portée |
|---|---|---|
| Base de comparaison | `dev/frontend` à `5b7cb5a69e3c8e9a4c6b3c951996d3a970d18618`, fusion de la [PR 88](https://github.com/humatwin/BCR/pull/88). | La branche de destination et le commit ont été vérifiés sur GitHub et dans le clone. Le code de référence est celui de cette révision, sans présumer de la version distribuée. |
| Isolation | Clone dédié dans `/Users/jeen.nico/BCR-android`, branche locale `android`. Seul `android/docs/` est livré à cette étape. | Les instructions Android du propriétaire priment sur le flux iPhone de [AGENTS.md](../../AGENTS.md). Ne pas ouvrir l’autre copie du projet, modifier iOS, basculer sur main, pousser vers dev/frontend, publier ou fusionner. Aucun envoi distant réalisé. |
| Autorisations | Staging uniquement. Aucune modification de base ou fonction serveur. Aucun achat, abonnement réel, service payant, déploiement ou publication. | Les questions techniques sont inscrites dans [BESOINS-SERVEUR.md](BESOINS-SERVEUR.md). Les accès et identités restent hors des livrables. |
| Preuve | Quand une ancienne note contredit le code, le parcours Swift à cette révision fait foi pour cet audit. Les observations visuelles, les tests isolés et les métadonnées sont distingués. | Le filtre initial est Principaux, l’onglet Autres est retiré, la fiche s’ouvre sur Photos et les favoris locaux survivent à la déconnexion. Le direct YouTube est distinct de la démo par terrain. |
| Localisation | Android en français et anglais. Les textes iPhone sont indexés dans les deux langues, y compris les clés anciennes. | Le mandarin présent sur iPhone est hors de la demande Android. Douze clés marquées ◇ et le logo de la story concernent la plateforme Apple. Aucune formulation de remplacement n’est arrêtée à ce stade. |
| Identité et sport | Conserver UUID, numéro de membre textuel, rôles, scores bruts, ordre des côtés, dates civiles de Montréal et provenance. Aucune fusion sur le seul nom ni déduction médicale. | Règles de [DECISIONS.md côté iPhone](../../DECISIONS.md) et [AGENTS.md](../../AGENTS.md). Aucune donnée fictive, promesse de direct ou commande factice. |
| Performance | Une requête groupée par liste ou page, aucune par élément. Les demandes de signature et de métadonnées sont comptabilisées indépendamment du transfert des fichiers. | La PR 88 supprime une source de requêtes unitaires. Les autres écarts sont consignés. Le cache seul ne démontre pas la conformité à froid. |
| Portée des preuves | Les images contenant des noms de joueurs sont exclues du dépôt. Les captures restantes montrent l’interface de staging sans compte personnel. | Respecter la confidentialité et éviter un export d’identités. Les raccourcis Debug ne prouvent pas le parcours complet. |
| Point d’arrêt | Étape 0 uniquement. L’étape 1 attend l’accord du propriétaire. | Technologies demandées pour la suite, Kotlin, Jetpack Compose, Material 3 adapté, MVVM, coroutines et Flow. Aucune bibliothèque ajoutée. La proposition de version minimale et de couverture chiffrée relève du plan. Les abonnements et l’Analyste restent une seconde version après accord distinct. |

## Sujets ouverts, sans décision anticipée

- Degré de couverture des résultats en direct au-delà de la seule diffusion BCR, URL publiques de partage et destinations disponibles en staging.
- Périmètre des widgets, du Journal et de l’espace photographe au regard des écrans iPhone. Leur inventaire ne vaut pas autorisation de vente ni de publication.
- Contrats groupés réellement utilisables et confirmation des comportements d’inscription et de suppression sur staging.
- Écarts à soumettre pour les textes propres à Apple, la confidentialité, l’accessibilité et les états inconnus. Une reproduction visuelle ne doit pas transformer une donnée absente en résultat.
