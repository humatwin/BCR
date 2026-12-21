#!/usr/bin/env python3
"""Construit AnalystDemo.track pour l'extrait de démonstration de l'exemple.

Entrée : dots.json du moteur ([temps, x, y, confiance], coordonnées normalisées).
Sortie : trois Float32 petit-boutistes par point (temps relatif à l'extrait, x, y),
le format de AnalystTrack. Usage :
  python3 ios/Tools/demo_track.py dots.json ios/BCR/Analyst/Demo/AnalystDemo.track --start 240 --length 120
L'extrait vidéo correspondant :
  avconvert --source 16.mp4 --output ios/BCR/Analyst/Demo/AnalystDemo.mp4 \
    --preset Preset960x540 --start 240 --duration 120 --replace
"""
import argparse, json, struct

parser = argparse.ArgumentParser()
parser.add_argument("dots")
parser.add_argument("output")
parser.add_argument("--start", type=float, default=240)
parser.add_argument("--length", type=float, default=120)
args = parser.parse_args()

with open(args.dots) as f:
    dots = json.load(f)
if isinstance(dots, dict):
    dots = dots.get("dots", [])
kept = 0
with open(args.output, "wb") as out:
    for dot in dots:
        t, x, y = (dot["time"], dot["x"], dot["y"]) if isinstance(dot, dict) else dot[:3]
        if args.start <= t <= args.start + args.length and 0 <= x <= 1 and 0 <= y <= 1:
            out.write(struct.pack("<fff", t - args.start, x, y))
            kept += 1
print(f"{kept} points écrits dans {args.output}")
