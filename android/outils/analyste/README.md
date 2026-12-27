# Essai de l’Analyste sur Android

Scripts de mesure du 27 décembre 2026, hors de l’app. Résultats : [étude](../../docs/ETUDE-ANALYSTE.md). Ni vidéo, ni modèle, ni nom dans le dépôt.

Dans un dossier de travail ignoré par Git : `TrackNet.pt` et `model.py` de [TrackNetV3](https://github.com/qaz812345/TrackNetV3/tree/6eda442ada1740573f200f836d93edc9a541ee86), les paires vidéo et CSV de [raw_data2](https://github.com/alenzenx/TrackNetV3/tree/d1d96f39d275970d3597a45926f4f46e6ee85e2c/raw_data2) dans `validation/`, puis Python 3.12 avec `litert-torch` 0.12.0 et `opencv-python-headless`.

| Fichier | Rôle |
|---|---|
| `Reference.swift` | Volant avec le code iPhone actuel, sur Mac |
| `convert.py`, `run_tflite.py` | Conversion LiteRT, puis volant avec le modèle converti |
| `light.py` | Même réseau à une taille d’image réduite |
| `score.py` | Rappel, précision et F1 à 12 pixels sur 1 280 × 720 |
| `Players.swift`, `tuiles.py`, `joueurs.py` | Chevilles d’Apple Vision, zones agrandies, comparaison |
| `lots.py`, `EssaiAndroid.kt`, `essai.build.gradle.kts` | App d’essai séparée : exactitude et vitesse sur Android |
