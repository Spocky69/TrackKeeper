"""Icône du jeu de Track Keeper : une carte pliée avec des points de recherche.

Dessin simple et contrasté, lisible à 17 px dans le bouton de la minicarte
(le logo CurseForge, plus détaillé, vient de graphismes.py).

    python Outils/icone.py

Écrit Source/Icon.tga : 64 x 64, 32 bits, sans compression.
"""
import os

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "Source", "Icon.tga")
S = 512  # dessin en grand, réduit ensuite


def P(x, y):
    return (x * S / 64, y * S / 64)


img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)

# Carte pliée en trois volets, légèrement en zigzag.
top, bottom = 5, 59
xs = [3, 23, 41, 61]
offs = [0, 3, 0, 3]  # décalage vertical des plis
light = (236, 214, 160, 255)
dark = (204, 176, 118, 255)
edge = (92, 58, 24, 255)
for i in range(3):
    poly = [P(xs[i], top + offs[i]), P(xs[i + 1], top + offs[i + 1]),
            P(xs[i + 1], bottom - 3 + offs[i + 1]), P(xs[i], bottom - 3 + offs[i])]
    d.polygon(poly, fill=light if i != 1 else dark)

# Contour et plis.
outline = [P(xs[0], top + offs[0]), P(xs[1], top + offs[1]), P(xs[2], top + offs[2]),
           P(xs[3], top + offs[3]), P(xs[3], bottom - 3 + offs[3]), P(xs[2], bottom - 3 + offs[2]),
           P(xs[1], bottom - 3 + offs[1]), P(xs[0], bottom - 3 + offs[0])]
d.line(outline + [outline[0]], fill=edge, width=int(S / 64 * 2.2), joint="curve")
for i in (1, 2):
    d.line([P(xs[i], top + offs[i]), P(xs[i], bottom - 3 + offs[i])], fill=(150, 112, 60, 255),
           width=int(S / 64 * 1.2))

# Rivière bleue.
river = [P(4, 40), P(12, 37), P(20, 41), P(28, 36), P(36, 39), P(46, 33), P(54, 36), P(60, 31)]
d.line(river, fill=(70, 120, 170, 255), width=int(S / 64 * 2.6), joint="curve")

# Points de recherche : jaunes, cerclés de brun foncé, comme sur la minicarte.
k = S / 64
for x, y in [(17, 21), (45, 18), (31, 30), (20, 50), (48, 47)]:
    cx, cy = P(x, y)
    d.ellipse([cx - 6.4 * k, cy - 6.4 * k, cx + 6.4 * k, cy + 6.4 * k], fill=(40, 22, 6, 255))
    d.ellipse([cx - 4.6 * k, cy - 4.6 * k, cx + 4.6 * k, cy + 4.6 * k], fill=(255, 210, 0, 255))
    d.ellipse([cx - 2.2 * k, cy - 2.6 * k, cx - 0.2 * k, cy - 0.6 * k], fill=(255, 245, 170, 255))

img.resize((64, 64), Image.LANCZOS).save(OUT, format="TGA", compression=None)
print("ok")
