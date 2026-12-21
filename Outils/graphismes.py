"""Logo et bannière de Track Keeper, dans le style de Forever Auction.

Même recette que les visuels de Forever Auction (tool/icon_art.dart du projet
wow_companion_flutter) : fond brun radial et lueur orangée, cadre octogonal
doré, formes à facettes nettes cernées d'un trait sombre épais, éclats à huit
branches, police Cinzel dorée et accent turquoise.

Motif : la carte pliée aux points de recherche (l'icône de l'addon), avec une
herbe et un minerai à ses pieds, là où Forever Auction a ses piles de pièces.

    python Outils/graphismes.py

Écrit Publication/logo-curseforge.png (512 x 512) et
Publication/banniere-curseforge.png (1500 x 500), sans transparence.
"""
import math
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PUBLICATION = os.path.join(os.path.dirname(HERE), "Publication")
FONT = os.path.join(HERE, "fonts", "Cinzel-VF.ttf")
SS = 4  # suréchantillonnage : dessin en grand, réduit à la fin

# Palette de Forever Auction (icon_art.dart et theme.dart).
INK = (0x1E, 0x14, 0x0A)
GOLD_LIGHT = (0xFF, 0xE7, 0xA3)
GOLD = (0xE0, 0xB6, 0x5C)
GOLD_DARK = (0x8C, 0x6B, 0x36)
GOLD_DEEP = (0x5E, 0x44, 0x20)
IRON_LIGHT = (0x9A, 0xA7, 0xB6)
IRON = (0x4A, 0x55, 0x62)
IRON_DARK = (0x1A, 0x20, 0x27)
WOOD = (0x7A, 0x4A, 0x26)
WOOD_DARK = (0x3E, 0x22, 0x0F)
TEAL = (0x36, 0xD3, 0xBE)
TEAL_LIGHT = (0xB5, 0xFF, 0xF3)
TEAL_DARK = (0x0F, 0x6E, 0x62)
BG_LIGHT = (0x34, 0x23, 0x1A)
BG_DARK = (0x0D, 0x08, 0x06)
GLOW_ORANGE = (0xE0, 0x7B, 0x39)
TITLE = (0xFF, 0xD9, 0x8A)
CREAM = (0xF1, 0xE6, 0xCF)
RULE = (0x8C, 0x6B, 0x36)
# Carte et herbe, propres à Track Keeper.
PARCHMENT = [
    ((0xF3, 0xE4, 0xC0), (0xEC, 0xDB, 0xB4), (0xD9, 0xC4, 0x9C)),  # volet gauche, clair
    ((0xC9, 0xAE, 0x80), (0xB8, 0x99, 0x6A), (0xA0, 0x83, 0x5A)),  # pli, dans l'ombre
    ((0xE2, 0xCF, 0xA6), (0xD9, 0xC4, 0x9C), (0xC6, 0xAE, 0x84)),  # volet droit
]
LEAF_LIGHT = (0x9C, 0xD8, 0x5E)
LEAF = (0x5A, 0xA4, 0x3A)
LEAF_DARK = (0x2C, 0x5E, 0x22)
PETAL = (0xF6, 0xEE, 0xD8)

# Dégradé radial de PIL : 0 au centre, 255 dans les coins (181 px). Recalé
# pour atteindre 255 au bord du cercle (128 px), sinon les lueurs sont carrées.
_RADIAL = Image.radial_gradient("L").point(lambda v: min(255, round(v * 181 / 128)))


# ---------------------------------------------------------------------------
# Outils de dessin


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def rot(points, angle, origin=(0, 0)):
    ca, sa = math.cos(angle), math.sin(angle)
    ox, oy = origin
    return [(ox + x * ca - y * sa, oy + x * sa + y * ca) for x, y in points]


def move(points, dx, dy):
    return [(x + dx, y + dy) for x, y in points]


def fill(img, points, color):
    ImageDraw.Draw(img).polygon(points, fill=color + (255,))


def facets(img, points, colors, vertical=True, stops=(0.3, 0.68)):
    """Polygone rempli de trois bandes nettes : clair, moyen, sombre."""
    xs = [p[0] for p in points]
    ys = [p[1] for p in points]
    x0, y0 = int(min(xs)) - 2, int(min(ys)) - 2
    x1, y1 = int(max(xs)) + 3, int(max(ys)) + 3
    w, h = x1 - x0, y1 - y0
    bands = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(bands)
    n = h if vertical else w
    cuts = [0, round(n * stops[0]), round(n * stops[1]), n]
    for i in range(3):
        box = [0, cuts[i], w, cuts[i + 1]] if vertical else [cuts[i], 0, cuts[i + 1], h]
        d.rectangle(box, fill=colors[i] + (255,))
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).polygon(move(points, -x0, -y0), fill=255)
    bands.putalpha(mask)
    img.alpha_composite(bands, (x0, y0))


def stroke(img, points, color, width, closed=True):
    pts = list(points) + ([points[0], points[1]] if closed else [])
    ImageDraw.Draw(img).line(pts, fill=color + (255,), width=max(1, round(width)), joint="curve")


def dashed(img, points, color, width, dash, gap):
    d = ImageDraw.Draw(img)
    on, left = True, dash
    for (ax, ay), (bx, by) in zip(points, points[1:]):
        seg = math.hypot(bx - ax, by - ay)
        pos = 0.0
        while pos < seg:
            step = min(left, seg - pos)
            t0, t1 = pos / seg, (pos + step) / seg
            if on:
                d.line([(ax + (bx - ax) * t0, ay + (by - ay) * t0),
                        (ax + (bx - ax) * t1, ay + (by - ay) * t1)],
                       fill=color + (255,), width=max(1, round(width)))
            pos += step
            left -= step
            if left <= 1e-6:
                on = not on
                left = dash if on else gap


def radial_mask(size, center, rx, ry=None, inside=0, outside=255):
    """Masque L : [inside] au centre, [outside] à l'ellipse de rayons rx, ry."""
    ry = ry or rx
    grad = _RADIAL.resize((max(1, round(2 * rx)), max(1, round(2 * ry))), Image.BILINEAR)
    if (inside, outside) != (0, 255):
        grad = grad.point(lambda v: round(inside + (outside - inside) * v / 255))
    mask = Image.new("L", size, outside)
    mask.paste(grad, (round(center[0] - rx), round(center[1] - ry)))
    return mask


def glow(img, center, radius, color, alpha):
    mask = radial_mask(img.size, center, radius, inside=round(255 * alpha), outside=0)
    layer = Image.new("RGBA", img.size, color + (0,))
    layer.putalpha(mask)
    img.alpha_composite(layer)


def shadow(img, shapes, offset, blur, alpha=0.55):
    mask = Image.new("L", img.size, 0)
    d = ImageDraw.Draw(mask)
    for pts in shapes:
        d.polygon(move(pts, *offset), fill=round(255 * alpha))
    mask = mask.filter(ImageFilter.GaussianBlur(blur))
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    layer.putalpha(mask)
    img.alpha_composite(layer)


def background(size):
    """Fond brun radial (centre un peu haut), étiré sur une bannière."""
    w, h = size
    mask = radial_mask(size, (w / 2, h * 0.4), 0.9 * w, 0.9 * h)
    return Image.composite(Image.new("RGBA", size, BG_DARK + (255,)),
                           Image.new("RGBA", size, BG_LIGHT + (255,)), mask)


def octagon(x0, y0, x1, y1, cut):
    return [(x0 + cut, y0), (x1 - cut, y0), (x1, y0 + cut), (x1, y1 - cut),
            (x1 - cut, y1), (x0 + cut, y1), (x0, y1 - cut), (x0, y0 + cut)]


def sparkle(img, p, r, color=GOLD_LIGHT):
    i = r * 0.2
    x, y = p
    star = [(x, y - r), (x + i, y - i), (x + r, y), (x + i, y + i),
            (x, y + r), (x - i, y + i), (x - r, y), (x - i, y - i)]
    glow(img, p, r * 1.5, color, 0.55)
    fill(img, star, lerp(color, (255, 255, 255), 0.55))


def coin_dot(img, p, r):
    """Point de recherche : bouton d'or bombé, lueur dorée."""
    x, y = p
    glow(img, p, r * 2.2, GOLD, 0.45)
    box = [x - r, y - r, x + r, y + r]
    disc = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(disc).ellipse(box, fill=GOLD_DARK + (255,))
    light = radial_mask(img.size, (x - r * 0.35, y - r * 0.45), r * 1.3)
    shine = Image.new("RGBA", img.size, GOLD_LIGHT + (255,))
    mid = Image.new("RGBA", img.size, GOLD + (255,))
    ball = Image.composite(mid, shine, light.point(lambda v: min(255, v * 2)))
    ball = Image.composite(Image.new("RGBA", img.size, GOLD_DARK + (255,)), ball,
                           light.point(lambda v: max(0, v * 2 - 255)))
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).ellipse(box, fill=255)
    ball.putalpha(mask)
    img.alpha_composite(ball)
    ImageDraw.Draw(img).ellipse(box, outline=INK + (255,), width=max(1, round(r * 0.22)))


def gem(img, p, r):
    """Gemme turquoise : là où tu es sur la carte."""
    x, y = p
    glow(img, p, r * 2.4, TEAL, 0.55)
    top, right, bottom, left = (x, y - r), (x + r * 0.8, y), (x, y + r), (x - r * 0.8, y)
    fill(img, [top, right, (x, y)], TEAL)
    fill(img, [top, (x, y), left], TEAL_LIGHT)
    fill(img, [left, (x, y), bottom], TEAL)
    fill(img, [(x, y), right, bottom], TEAL_DARK)
    stroke(img, [top, right, bottom, left], GOLD_LIGHT, r * 0.2)


# ---------------------------------------------------------------------------
# Motifs


def draw_map(img, center, w, angle):
    """Carte pliée en trois volets, sentier, points de recherche et gemme."""
    cx, cy = center
    line = w * 0.026
    xs = [-0.5, -0.17, 0.17, 0.5]
    top = [-0.34, -0.41, -0.34, -0.41]
    bottom = [0.40, 0.33, 0.40, 0.33]

    def P(pts):
        return rot([(x * w, y * w) for x, y in pts], angle, center)

    panels = [P([(xs[i], top[i]), (xs[i + 1], top[i + 1]), (xs[i + 1], bottom[i + 1]), (xs[i], bottom[i])])
              for i in range(3)]
    outline = P([(xs[0], top[0]), (xs[1], top[1]), (xs[2], top[2]), (xs[3], top[3]),
                 (xs[3], bottom[3]), (xs[2], bottom[2]), (xs[1], bottom[1]), (xs[0], bottom[0])])
    shadow(img, [outline], (w * 0.045, w * 0.055), w * 0.025)
    # Les volets : facettes nettes dans le sens de la carte, avant rotation.
    for i, panel in enumerate(panels):
        local = Image.new("RGBA", img.size, (0, 0, 0, 0))
        flat = [(cx + x * w, cy + y * w) for x, y in
                [(xs[i], top[i]), (xs[i + 1], top[i + 1]), (xs[i + 1], bottom[i + 1]), (xs[i], bottom[i])]]
        facets(local, flat, PARCHMENT[i], vertical=False, stops=(0.18, 0.82))
        img.alpha_composite(local.rotate(-math.degrees(angle), resample=Image.BICUBIC, center=center))
    # Lumière sur le haut du volet gauche.
    stroke(img, P([(-0.46, -0.30), (-0.21, -0.35)]), (255, 248, 225), line * 0.5, closed=False)
    # Sentier en pointillés.
    trail = P([(-0.40, 0.27), (-0.28, 0.10), (-0.12, 0.13), (0.02, -0.02), (0.16, -0.06), (0.30, -0.20), (0.42, -0.26)])
    dashed(img, trail, WOOD, line * 0.62, w * 0.045, w * 0.03)
    # Plis et contour.
    for i in (1, 2):
        stroke(img, P([(xs[i], top[i]), (xs[i], bottom[i])]), INK, line * 0.6, closed=False)
    stroke(img, outline, INK, line)
    # Points de recherche et gemme.
    for p in P([(-0.32, -0.17), (0.02, -0.24), (0.31, 0.06), (-0.20, 0.26), (0.25, 0.25)]):
        coin_dot(img, p, w * 0.055)
    gem(img, P([(-0.12, 0.13)])[0], w * 0.07)


def draw_herb(img, base, h):
    """Brin de pacifique : tige, feuilles à deux facettes, fleur blanche."""
    bx, by = base
    line = h * 0.045

    def leaf(origin, length, width, angle):
        up = [(0, 0), (0.3 * length, -0.5 * width), (0.72 * length, -0.42 * width), (length, 0)]
        down = [(0, 0), (0.3 * length, 0.5 * width), (0.72 * length, 0.42 * width), (length, 0)]
        up, down = rot(up, angle, origin), rot(down, angle, origin)
        fill(img, up, LEAF_LIGHT)
        fill(img, down, LEAF)
        stroke(img, [up[0], up[1], up[2], up[3], down[2], down[1]], INK, line)
        stroke(img, [up[0], up[3]], LEAF_DARK, line * 0.5, closed=False)

    stem = [(bx, by), (bx + h * 0.04, by - h * 0.45), (bx - h * 0.02, by - h * 0.9)]
    stroke(img, stem, INK, line * 2.2, closed=False)
    stroke(img, stem, LEAF_DARK, line * 1.0, closed=False)
    leaf((bx + h * 0.01, by - h * 0.12), h * 0.55, h * 0.28, math.radians(-25))
    leaf((bx + h * 0.02, by - h * 0.30), h * 0.50, h * 0.26, math.radians(-155))
    leaf((bx + h * 0.03, by - h * 0.55), h * 0.40, h * 0.22, math.radians(-35))
    # Fleur.
    fx, fy = bx - h * 0.02, by - h * 0.95
    for k in range(5):
        a = -math.pi / 2 + k * 2 * math.pi / 5
        petal = rot([(0, 0), (h * 0.09, -h * 0.07), (h * 0.2, 0), (h * 0.09, h * 0.07)], a, (fx, fy))
        fill(img, petal, PETAL)
        stroke(img, petal, INK, line * 0.8)
    r = h * 0.06
    ImageDraw.Draw(img).ellipse([fx - r, fy - r, fx + r, fy + r], fill=GOLD + (255,),
                                outline=INK + (255,), width=max(1, round(line * 0.8)))


def draw_ore(img, center, s):
    """Bloc de minerai : fer à facettes, pépites d'or."""
    def P(pts):
        return [(center[0] + x * s, center[1] + y * s) for x, y in pts]

    line = s * 0.045
    rock = P([(-0.5, 0.3), (-0.42, -0.1), (-0.15, -0.38), (0.2, -0.34), (0.48, -0.05), (0.5, 0.3)])
    shadow(img, [rock], (s * 0.05, s * 0.06), s * 0.04)
    fill(img, P([(-0.5, 0.3), (-0.42, -0.1), (0.05, -0.05), (-0.05, 0.3)]), IRON)
    fill(img, P([(-0.42, -0.1), (-0.15, -0.38), (0.2, -0.34), (0.05, -0.05)]), IRON_LIGHT)
    fill(img, P([(0.05, -0.05), (0.2, -0.34), (0.48, -0.05), (0.5, 0.3), (-0.05, 0.3)]), IRON_DARK)
    for edge in ([(-0.42, -0.1), (0.05, -0.05), (0.2, -0.34)], [(0.05, -0.05), (-0.05, 0.3)]):
        stroke(img, P(edge), INK, line * 0.6, closed=False)
    for nugget, face in (([(-0.32, 0.05), (-0.2, -0.02), (-0.14, 0.1), (-0.27, 0.16)], GOLD),
                         ([(-0.05, -0.24), (0.06, -0.28), (0.1, -0.18), (-0.01, -0.14)], GOLD_LIGHT),
                         ([(0.22, 0.04), (0.34, 0.0), (0.38, 0.12), (0.25, 0.15)], GOLD_DARK)):
        pts = P(nugget)
        fill(img, pts, face)
        stroke(img, pts, INK, line * 0.5)
    stroke(img, rock, INK, line)
    stroke(img, P([(-0.36, -0.12), (-0.14, -0.31)]), (220, 230, 240), line * 0.45, closed=False)


def art(img, s, cx, cy):
    """La scène : carte, herbe devant à gauche, minerai devant à droite."""
    draw_map(img, (cx, cy - s * 0.06), s * 0.62, math.radians(-8))
    draw_ore(img, (cx + s * 0.27, cy + s * 0.33), s * 0.20)
    draw_herb(img, (cx - s * 0.27, cy + s * 0.42), s * 0.28)


# ---------------------------------------------------------------------------
# Logo et bannière


def logo(size=512):
    s = size * SS
    img = background((s, s))
    glow(img, (s * 0.55, s * 0.62), s * 0.46, GLOW_ORANGE, 0.30)
    frame = octagon(s * 0.05, s * 0.05, s * 0.95, s * 0.95, s * 0.16)
    stroke(img, frame, GOLD_DARK, s * 0.03)
    stroke(img, frame, GOLD, s * 0.012)
    art(img, s * 0.92, s * 0.5, s * 0.47)
    sparkle(img, (s * 0.80, s * 0.20), s * 0.045)
    return img.resize((size, size), Image.LANCZOS).convert("RGB")


def font(size, weight):
    f = ImageFont.truetype(FONT, size)
    f.set_variation_by_axes([weight])
    return f


def text(img, xy, words, f, color, blur, offset):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).text(move([xy], *offset)[0], words, font=f, fill=200)
    shade = Image.new("RGBA", img.size, (0, 0, 0, 0))
    shade.putalpha(mask.filter(ImageFilter.GaussianBlur(blur)))
    img.alpha_composite(shade)
    ImageDraw.Draw(img).text(xy, words, font=f, fill=color + (255,))


def banner(width=1500, height=500):
    w, h = width * SS, height * SS
    k = SS
    img = background((w, h))
    art_x, art_y = w * 0.20, h * 0.50
    glow(img, (art_x, art_y + h * 0.05), h * 0.55, GLOW_ORANGE, 0.30)

    # Filets dorés, losange au milieu, comme la bannière de Forever Auction.
    for y in (h * 0.09, h * 0.91):
        ImageDraw.Draw(img).line([(w * 0.07, y), (w * 0.93, y)], fill=RULE + (255,), width=2 * k)
        d = 7 * k
        fill(img, [(w / 2, y - d), (w / 2 + d, y), (w / 2, y + d), (w / 2 - d, y)], GOLD)

    # Sentier turquoise jalonné de points de recherche, de la carte vers la droite.
    trail = [(w * 0.30, h * 0.66), (w * 0.38, h * 0.80), (w * 0.47, h * 0.76), (w * 0.56, h * 0.82),
             (w * 0.66, h * 0.77), (w * 0.75, h * 0.81), (w * 0.84, h * 0.74), (w * 0.91, h * 0.77)]
    glow_layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    dashed(glow_layer, trail, TEAL, 7 * k, 14 * k, 10 * k)
    img.alpha_composite(Image.blend(Image.new("RGBA", img.size, (0, 0, 0, 0)),
                                    glow_layer.filter(ImageFilter.GaussianBlur(6 * k)), 0.8))
    dashed(img, trail, TEAL, 3 * k, 14 * k, 10 * k)
    for p in trail[1:-1:2]:
        coin_dot(img, p, 7 * k)
    gem(img, trail[-1], 13 * k)

    art(img, h * 0.95, art_x, art_y)
    for p, r in (((w * 0.04, h * 0.22), 9), ((w * 0.33, h * 0.20), 12), ((w * 0.965, h * 0.38), 8)):
        sparkle(img, p, r * k)

    # Texte : titre doré, filet, accroche, ligne turquoise.
    x = w * 0.40
    title = font(104 * k, 800)
    tagline = font(34 * k, 700)
    detail = font(25 * k, 600)
    text(img, (x, h * 0.20), "Track Keeper", title, TITLE, 12 * k, (0, 4 * k))
    tb = ImageDraw.Draw(img).textbbox((x, h * 0.20), "Track Keeper", font=title)
    rule_y = tb[3] + 26 * k
    ImageDraw.Draw(img).line([(x, rule_y), (x + 360 * k, rule_y)], fill=RULE + (255,), width=3 * k)
    text(img, (x, rule_y + 22 * k), "Keeps your tracking up, even after death", tagline, CREAM, 8 * k, (0, 2 * k))
    text(img, (x, rule_y + 76 * k), "Herbs · Minerals · Hunter tracking · WoW Forever", detail, TEAL, 6 * k, (0, 2 * k))
    return img.resize((width, height), Image.LANCZOS).convert("RGB")


if __name__ == "__main__":
    os.makedirs(PUBLICATION, exist_ok=True)
    logo().save(os.path.join(PUBLICATION, "logo-curseforge.png"))
    banner().save(os.path.join(PUBLICATION, "banniere-curseforge.png"))
    # L'icône du jeu reste la carte simple, plus lisible à 17 px : Outils/icone.py.
    print("ok")
