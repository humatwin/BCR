"""Recalculer les coefficients de ShuttleAnalysis.servicePreference.

Utilisation avec Python 3 et NumPy : python3 fit_service.py /chemin/ShuttleSet/set
Les fichiers de ShuttleSet restent hors du projet. Voir ios/ANALYSTE.md.
"""
import argparse
import csv
from pathlib import Path

import numpy as np


def read_rows(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        yield from csv.DictReader(stream)


def court_transform(match):
    matrix, target = [], []
    corners = (("upleft", 0, 0), ("upright", 6.1, 0),
               ("downright", 6.1, 13.4), ("downleft", 0, 13.4))
    for key, u, v in corners:
        x, y = (float(match[f"{key}_{axis}"]) for axis in "xy")
        matrix.extend([[x, y, 1, 0, 0, 0, -u*x, -u*y],
                       [0, 0, 0, x, y, 1, -v*x, -v*y]])
        target.extend([u, v])
    return np.append(np.linalg.solve(matrix, target), 1).reshape(3, 3)


def position(transform, row, key):
    px, py = (float(row[f"{key}_location_{axis}"]) for axis in "xy")
    x, y, z = transform @ [px, py, 1]
    return abs(x/z - 3.05), y/z - 6.7


def examples(base):
    for match in read_rows(base / "homography.csv"):
        transform = court_transform(match)
        for path in sorted((base / match["video"]).glob("set*.csv")):
            for row in read_rows(path):
                if row["server"] != "1" or row["type"] not in ("發短球", "發長球"):
                    continue
                try:
                    x, y = position(transform, row, "player")
                    u, v = position(transform, row, "opponent")
                except (TypeError, ValueError):
                    continue
                if (y*v < 0 and max(x, u) < 2 and min(abs(y), abs(v)) > 1.5
                        and max(abs(y), abs(v)) < 5.5):
                    yield int(match["id"]), u-x, abs(v)-abs(y), v*v-y*y


def fit(base):
    # Séparer par match. Le vecteur compare le receveur au serveur.
    # Échanger les joueurs inverse le signe des trois entrées.
    rows = np.array(list(examples(base)))
    test = rows[:, 0].astype(int) % 5 == 0
    x = rows[~test, 1:]
    weights = np.zeros(3)
    for _ in range(40):
        p = 1 / (1 + np.exp(x @ weights))
        hessian = x.T @ (x * (p*(1-p))[:, None]) + np.eye(3)
        weights += np.linalg.solve(hessian, p @ x - weights)
    print(f"Apprentissage sur {len(x)} services de {len(set(rows[~test, 0]))} matchs")
    print("Coefficients", *weights.round(5))
    scores = rows[test, 1:] @ weights
    print(f"Contrôle sur {len(scores)} services de {len(set(rows[test, 0]))} matchs")
    print("Bons choix sur positions annotées", int((scores > 0).sum()))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    fit(parser.parse_args().base)
